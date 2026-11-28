import AppKit

// Underlid: a menu bar switch for `pmset disablesleep`. On, the Mac keeps running with the lid
// closed, also on battery. Off, it sleeps as usual.

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
