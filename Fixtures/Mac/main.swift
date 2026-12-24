import AppKit

let application = NSApplication.shared
application.setActivationPolicy(.regular)
let launch = Launch()
application.delegate = launch
application.run()
