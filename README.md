# MDView

A small, fast Markdown viewer for macOS. Double-click a `.md` file and it opens rendered, GitHub style, in its own window. When you need to fix a typo, Edit Source (Cmd+U) switches to a plain-text editor.

## Features

- GitHub-style rendering in light and dark mode, following your system appearance.
- GitHub Flavored Markdown: tables, task lists, strikethrough and autolinks. YAML front matter is shown as a code block.
- Syntax highlighting for common languages.
- Live reload: edit the file in any other app and the window updates, keeping your place.
- Quick edits: Cmd+U toggles a plain-text editor, Cmd+S saves. No autosave, and you're asked before unsaved edits are lost.
- Relative links to other Markdown files open in MDView; web links open in your browser.
- Check Links (Shift+Cmd+L): marks every link with a green or red dot, with the count of broken ones in the title bar. It checks `#anchors`, files and web links; the toolbar button and Option+Cmd+L jump to the next broken link.
- Find, zoom, print, and Open Recent.
- Everything it needs is bundled. Scripts inside documents never run.

## Requirements

macOS 13 Ventura or later, on Apple silicon or Intel.

## Install

1. Download `MDView-<version>.dmg` from the [Releases](../../releases) page.
2. Open the DMG and drag **MDView** into **Applications**.
3. MDView isn't notarized by Apple yet, so macOS blocks it the first time:
   - **macOS 15 Sequoia and later:** double-click MDView and click **Done** when macOS says it was not opened (don't choose Move to Trash). Open **System Settings > Privacy & Security**, scroll down to the message about MDView and click **Open Anyway**, click **Open Anyway** once more (you may be asked for your password).
   - **macOS 13 and 14:** right-click MDView in Applications, choose **Open**, then click **Open** again.

   You only need to do this once.
4. The first time you open a file from Downloads, Desktop or Documents, macOS asks whether MDView may access that folder. Click **Allow**, or MDView can't show the file. You can change this later in **System Settings > Privacy & Security > Files & Folders**.

### Make MDView your default Markdown app

Choose **MDView > Make MDView the Default Markdown App** and confirm the prompt from macOS. Or, in Finder, select any `.md` file, choose **File > Get Info**, pick **MDView** under **Open with**, then click **Change All…**.

### Uninstall

Quit MDView and drag it from Applications to the Trash. Its settings live in `~/Library/Preferences/com.markduell.MDView.plist`.

## Keyboard shortcuts

| Action | Keys |
| --- | --- |
| Edit Source / back to rendered view | Cmd+U |
| Save | Cmd+S |
| Undo / Redo | Cmd+Z / Shift+Cmd+Z |
| Reload from disk | Cmd+R |
| Find / next / previous | Cmd+F / Cmd+G / Shift+Cmd+G |
| Use selection for Find | Cmd+E |
| Zoom in / out / actual size | Cmd+= / Cmd+- / Cmd+0 |
| Print / Page Setup | Cmd+P / Shift+Cmd+P |
| Show in Finder | Shift+Cmd+R |
| Check Links / next broken link / previous | Shift+Cmd+L / Option+Cmd+L / Shift+Option+Cmd+L |
| Open / Close | Cmd+O / Cmd+W |

Revert to Saved is in the File menu. If the file changes on disk while you have unsaved edits, your edits are kept and macOS warns you when you save.

## Privacy

MDView has no analytics and makes no network requests of its own. If a document links to images or media on the web, they are loaded to display it, as a browser would. The one exception is **Check Links**, which only runs when you turn it on: it asks each web link's server for its headers (no page content is downloaded) to see whether the link still works. Nothing is sent to anyone else.

## Building from source

```bash
git clone https://github.com/darkmule/MDView.git
cd MDView
./build.sh --no-install   # result in build/MDView.app
```

See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) for the build options, code layout, benchmark and CI.

## Feedback

Bug reports and feature requests are welcome: please [open an issue](../../issues/new/choose). Pull requests aren't accepted; see [CONTRIBUTING.md](CONTRIBUTING.md).

## Credits

MDView bundles these open-source projects, whose licenses are in [`Resources/licenses`](Resources/licenses) and inside the app:

- [marked](https://github.com/markedjs/marked) 12.0.2, MIT License
- [highlight.js](https://highlightjs.org) 11.12.0, BSD 3-Clause License
- [github-markdown-css](https://github.com/sindresorhus/github-markdown-css) 5.9.0, MIT License

## License

MDView is released under the [MIT License](LICENSE). Copyright © 2026 Mark Duell.
