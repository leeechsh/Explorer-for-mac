import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
    // run() never returns, but hold the delegate explicitly to make its lifetime clear.
    withExtendedLifetime(delegate) {}
}
