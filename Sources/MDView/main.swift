import AppKit

Bench.markProcessStart()

// The first NSDocumentController created becomes NSDocumentController.shared,
// so ours has to be made before AppKit makes the default one.
let app = NSApplication.shared
let documentController = MDDocumentController()
let appDelegate = AppDelegate()
app.delegate = appDelegate
_ = documentController
app.run()
