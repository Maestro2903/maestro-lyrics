import AppKit

// The executable entry runs on the main thread, i.e. the main actor's executor.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
