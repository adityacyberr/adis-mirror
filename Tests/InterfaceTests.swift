import AppKit
import AVFoundation
import ServiceManagement

@main enum InterfaceTests {
    static func runLoop(_ seconds: Double) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if let event = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.015),inMode: .default,dequeue: true) {
                NSApp.sendEvent(event)
            }
            NSApp.updateWindows()
            RunLoop.main.run(until: Date().addingTimeInterval(0.003))
        }
    }
    static func until(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(4)
        while !condition() && Date() < deadline { runLoop(0.05) }
    }
    static var passes = 0
    static func check(_ result: Bool, _ name: String) throws {
        guard result else { throw MirrorError("FAIL " + name) }
        passes += 1; print("PASS " + name)
    }
    static func image(_ window: NSWindow?, _ file: String) throws {
        guard let view = window?.contentView else { throw MirrorError("Missing view: " + file) }
        view.layoutSubtreeIfNeeded(); view.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw MirrorError("Could not snapshot " + file) }
        view.cacheDisplay(in: view.bounds,to: rep)
        let url = URL(fileURLWithPath: CommandLine.arguments[1],isDirectory: true).appendingPathComponent(file + ".png")
        try rep.representation(using: .png,properties: [:])!.write(to: url)
    }
    static func main() {
        do { try run() } catch { fputs(error.localizedDescription + "\n", stderr); exit(1) }
    }
    static func run() throws {
        let application = NSApplication.shared
        let name = "test.AdiMirror.Windows." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let prefs = Preferences(defaults)
        prefs.options.shortcut = .disabled
        var permissionChecks = 0
        var response: ((Bool) -> Void)?
        let camera = Camera(permissionStatus: { permissionChecks += 1; return .notDetermined },
                            requestPermission: { response = $0 })
        let app = App(prefs: prefs,camera: camera)
        application.delegate = app
        application.finishLaunching()
        runLoop(0.3)
        try check(app.status?.button?.window != nil && app.status?.button?.image?.isTemplate == true,"attached status item with monochrome template")
        try check(camera.phase == .idle && permissionChecks == 0 && app.settings == nil && app.smart == nil && !app.popover.isShown,"quiet menu-bar launch, camera untouched")
        app.popover.animates = false // Isolate lifecycle assertions from WindowServer animation timing.
        app.openSettings(); until { app.settings?.isKeyWindow == true }
        try check(app.settings?.isKeyWindow == true && permissionChecks == 0,"settings opens without requesting camera")
        for appearance in [Appearance.light,.dark] {
            prefs.options.appearance = appearance
            for section in SectionName.allCases {
                app.ui.section = section; runLoop(0.12)
                try image(app.settings,appearance.rawValue + "-" + section.rawValue)
            }
            try check((NSApp.appearance?.name == (appearance == .light ? .aqua : .darkAqua)),"all five settings sections rendered in " + appearance.rawValue)
        }
        app.settings?.close()
        app.toggleQuick(); until { app.popover.isShown && camera.phase == .requesting }
        print("Quick Mirror shown=\(app.popover.isShown), phase=\(camera.phase), permission checks=\(permissionChecks)")
        try check(app.popover.isShown && camera.phase == .requesting && permissionChecks >= 1,"Quick Mirror shows and requests camera only after opening")
        response?(false); runLoop(0.15)
        try check(camera.phase == .denied,"permission denial reaches visible preview")
        try image(app.popover.contentViewController?.view.window,"Quick-Mirror-Denied")
        app.toggleQuick(); until { !app.popover.isShown && camera.phase == .idle }
        try check(camera.phase == .idle && !app.popover.isShown && camera.frames.image == nil,"closing Quick Mirror releases preview demand")
        app.openSmart(); until { camera.phase == .requesting }; response?(false); until { camera.phase == .denied }
        guard let win = app.smart else { throw MirrorError("Smart Window missing") }
        try check(win.isVisible && win.styleMask.contains(.resizable) && camera.phase == .denied,"Smart Window opens and can resize")
        prefs.options.floating = false
        try check(win.level == .normal,"turning off always-on-top updates the window")
        prefs.options.floating = true; prefs.options.opacity = 0.77
        try check(win.level == .floating && abs(win.alphaValue-0.77)<0.001,"floating level and opacity update live")
        prefs.options.spaces = false
        try check(!win.collectionBehavior.contains(.canJoinAllSpaces),"Spaces option updates collection behavior")
        win.setFrame(NSRect(x: win.frame.minX+10,y: win.frame.minY+10,width: 471,height: 290),display: true)
        runLoop(0.15)
        let frame = win.frame
        win.close(); runLoop(0.2)
        try check(app.smart == nil && camera.phase == .idle,"closing Smart Window releases preview demand")
        app.openSmart(); runLoop(0.25)
        try check(app.smart?.frame == frame,"Smart Window restores size and position")
        app.smart?.miniaturize(nil); until { camera.phase == .idle }
        try check(camera.phase == .idle,"minimizing Smart Window releases preview demand")
        app.smart?.deminiaturize(nil); until { camera.phase == .requesting }
        try check(camera.phase == .requesting,"restoring Smart Window renews preview demand")
        app.openQuick(); until { app.popover.isShown && app.smart == nil }
        try check(app.popover.isShown && app.smart == nil,"Smart Window returns to Quick Mirror")
        app.openSmart(); until { !app.popover.isShown && app.smart?.isVisible == true }
        try check(!app.popover.isShown && app.smart?.isVisible == true,"Quick Mirror detaches into Smart Window")
        app.smart?.close(); runLoop(0.2)
        // Late permission completion after close must never start the camera.
        response?(true); runLoop(0.2)
        try check(camera.phase == .idle && camera.frames.image == nil,"late authorization after dismissal is ignored")
        try check(app.ui.login == SMAppService.mainApp.status,"settings reports system login item status")
        // Register two competing shortcuts within this QA process. Leave the user's bindings intact.
        let first = HotKey {}, second = HotKey {}
        try first.install(.second)
        var conflicted = false
        do { try second.install(.second) } catch { conflicted = true }
        try check(conflicted,"exclusive shortcut reports a conflict")
        try first.install(.disabled)
        try second.install(.second); try second.install(.disabled)
        try check(true,"released global shortcut can be registered again")
        print("\(passes) interface checks passed.")
    }
}
