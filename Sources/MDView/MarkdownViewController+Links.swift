import AppKit
import WebKit

/// Check Links: marks every link in the page as working or broken (see links.js and LinkChecker.swift).
extension MarkdownViewController {
    @objc func mdToggleLinkCheck(_ sender: Any?) {
        linkCheckOn.toggle()
        if linkCheckOn {
            startLinkCheck()
        } else {
            linkCheckTask?.cancel()
            brokenLinkCount = 0
            webLinkCache.removeAll()
            webView.evaluateJavaScript("window.MDView.clearLinks(); true") { _, _ in }
            view.window?.subtitle = ""
        }
        onLinkCheckChange?(linkCheckOn)
        view.window?.toolbar?.validateVisibleItems()
    }

    @objc func mdNextBrokenLink(_ sender: Any?) { jumpToBrokenLink(backwards: false) }
    @objc func mdPreviousBrokenLink(_ sender: Any?) { jumpToBrokenLink(backwards: true) }

    func jumpToBrokenLink(backwards: Bool) {
        webView.evaluateJavaScript("window.MDView.nextBrokenLink(\(backwards))") { result, _ in
            if !(result is String) { NSSound.beep() } // nothing is broken
        }
    }

    /// Marks anchors at once, then checks file and web links in the background.
    func startLinkCheck() {
        linkCheckTask?.cancel()
        guard pageLoaded else { return }
        webView.evaluateJavaScript("window.MDView.checkLinks()") { [weak self] result, _ in
            guard let self, self.linkCheckOn, let info = result as? [String: Any],
                  let hrefs = info["urls"] as? [String] else { return }
            self.showLinkSummary(info["summary"] as? [String: Any])
            var toCheck: [String] = []
            for href in hrefs {
                if let known = self.webLinkCache[href] { self.applyLinkStatus(href, known) } else { toCheck.append(href) }
            }
            self.linkCheckTask = Task { @MainActor [weak self] in
                await LinkChecker.checkAll(toCheck) { href, status in
                    guard let self, !Task.isCancelled else { return }
                    if !href.hasPrefix("file:"), status != .unknown { self.webLinkCache[href] = status }
                    self.applyLinkStatus(href, status)
                }
            }
        }
    }

    func applyLinkStatus(_ href: String, _ status: LinkChecker.Status) {
        guard linkCheckOn,
              let data = try? JSONSerialization.data(withJSONObject: [href, status.rawValue]),
              let args = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.MDView.setLinkStatus.apply(null, \(args))") { [weak self] result, _ in
            self?.showLinkSummary(result as? [String: Any])
        }
    }

    /// The count lives in the window subtitle: "12 links, 3 broken".
    func showLinkSummary(_ summary: [String: Any]?) {
        guard linkCheckOn, let summary else { return }
        let total = summary["total"] as? Int ?? 0
        let broken = summary["broken"] as? Int ?? 0
        let unknown = summary["unknown"] as? Int ?? 0
        let pending = summary["pending"] as? Int ?? 0
        brokenLinkCount = broken
        var text = total == 0 ? "No links" : "\(total) link\(total == 1 ? "" : "s")"
        if pending > 0 { text += ", checking \(pending)…" }
        if broken > 0 { text += ", \(broken) broken" }
        if unknown > 0 && pending == 0 { text += ", \(unknown) couldn't be checked" }
        if total > 0 && broken == 0 && unknown == 0 && pending == 0 { text += ", all OK" }
        view.window?.subtitle = text
        view.window?.toolbar?.validateVisibleItems()
    }
}
