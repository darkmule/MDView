import Foundation

/// Watches one file path with a kqueue DispatchSource. Survives atomic saves
/// (write to temp + rename over the original) by re-opening the path.
final class FileWatcher {
    private let url: URL
    private let onChange: () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?

    init(url: URL, onChange: @escaping () -> Void) {
        self.url = url
        self.onChange = onChange
        arm(attemptsLeft: 0, notify: false)
    }

    deinit {
        pending?.cancel()
        source?.cancel()
    }

    private func arm(attemptsLeft: Int, notify: Bool) {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else {
            if attemptsLeft > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    self?.arm(attemptsLeft: attemptsLeft - 1, notify: notify)
                }
            }
            return
        }
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend, .attrib, .delete, .rename, .revoke],
            queue: .main)
        src.setEventHandler { [weak self] in
            guard let self, let current = self.source else { return }
            let events = current.data
            if !events.isDisjoint(with: [.delete, .rename, .revoke]) {
                // The file was replaced or moved: drop this descriptor and re-open the path.
                current.cancel()
                self.source = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    self?.arm(attemptsLeft: 30, notify: true)
                }
            } else {
                self.scheduleChange()
            }
        }
        src.setCancelHandler { close(fd) }
        source = src
        src.resume()
        if notify { scheduleChange() }
    }

    private func scheduleChange() {
        pending?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.onChange() }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: item)
    }
}
