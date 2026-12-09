# Developing MDView

MDView is a Swift package (no Xcode project) for macOS 13 or later. You need the Xcode command line tools.

## Build and install

From the repository root:

```bash
./build.sh                      # build, ad-hoc sign, copy to /Applications, set as default for .md
./build.sh --dmg                # same, and also make build/MDView-<version>.dmg
./build.sh --no-install --dmg   # just the DMG, without touching this Mac
```

Setting the default app uses [`duti`](https://github.com/moretension/duti) if it is installed (`brew install duti`); check with `duti -x md`.

Open `samples/test.md` and work through it as a manual acceptance test: tables, task lists, code highlighting, a relative image, relative and in-page links, and live reload.

## Layout

- `Sources/MDView/` is an AppKit NSDocument app:
  - `MarkdownDocument`: reads and saves the file, reloads it when it changes on disk unless there are unsaved edits.
  - `FileWatcher`: a kqueue watcher that survives atomic saves.
  - `DocumentWindowController`: toolbar, remembers the window frame.
  - `MarkdownViewController`: the WKWebView, the plain-text source editor, links, zoom, find and print.
  - `WebViewPool`: keeps one web view with the page template loaded, ready for the next window.
  - `FindBar`, `MainMenu`, and `Bench` (an optional timing log, off by default).
- `Resources/` holds `viewer.html/css/js` and the vendored libraries: [marked](https://github.com/markedjs/marked) 12.0.2, [github-markdown-css](https://github.com/sindresorhus/github-markdown-css) 5.9.0 (light and dark) and [highlight.js](https://highlightjs.org) 11.12.0 (common languages) with GitHub themes. Their licenses are in `Resources/licenses/` and ship inside the app.
- `Info.plist` declares `net.daringfireball.markdown` (imported) as Editor/Owner, and `public.plain-text` as Editor/Alternate, so MDView is offered for `.txt` files without taking them over.

## Links and safety

Relative `.md` links open in MDView, `http(s)` links open in the browser, and other local files open in their default app. Apps, scripts and folders are only revealed in Finder, never launched. A Content-Security-Policy in `viewer.html` blocks scripts inside documents; images and media a document links to may load from the network.

## Benchmark

`scripts/bench.sh [runs]` times cold and warm opens (from `open file.md` to the rendered page painted), live-reload latency, and the Edit Source toggle, on a tiny file, `samples/test.md` and a generated ~1 MB file. It prints the median and p90. `scripts/bench.sh ab pool [runs]` compares runs with the pre-warmed web view on and off, alternating so both see the same machine load.

It uses the installed app and turns the timing log on only for the run (the `MDViewBenchmark` defaults key, see `Sources/MDView/Bench.swift`).

## CI

GitHub Actions (`.github/workflows/ci.yml`) runs on every push to `main` and on pull requests: SwiftLint (`.swiftlint.yml`, vendored `Resources/` excluded), ShellCheck on `build.sh` and `scripts/`, a gitleaks secret scan over the full history, then `./build.sh --no-install` on a macOS runner to check the app builds and signs. The Linux checks run first so a lint failure doesn't spend macOS minutes. Dependabot keeps the Actions versions current weekly.

To run the linters locally: `brew install swiftlint shellcheck gitleaks`, then `swiftlint`, `shellcheck build.sh scripts/*.sh` and `gitleaks git .`.
