import AVFoundation
import AppKit
import SwiftUI
import Combine
import ServiceManagement

enum SectionName: String, CaseIterable, Identifiable {
    case general = "General", snaps = "Snaps", filters = "Filters", smart = "Smart Window", about = "About"
    var id: Self { self }
    var symbol: String {
        switch self { case .general: "gearshape"; case .snaps: "photo.on.rectangle"; case .filters: "camera.filters"
        case .smart: "macwindow.on.rectangle"; case .about: "info.circle" }
    }
}
final class InterfaceState: ObservableObject {
    @Published var section = SectionName.general
    @Published var notice: String?
    @Published var flash = 0
    @Published var login = SMAppService.mainApp.status
    @Published var shortcutIssue: String?
}
final class MirrorWindow: NSWindow { override var canBecomeKey: Bool { true } }
final class App: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    let prefs: Preferences
    let camera: Camera
    let snaps: SnapStore
    init(prefs: Preferences = Preferences(), camera: Camera = Camera(), snaps: SnapStore = SnapStore()) {
        self.prefs = prefs; self.camera = camera; self.snaps = snaps
        super.init()
    }
    let ui = InterfaceState()
    private(set) var status: NSStatusItem!
    let popover = NSPopover()
    private(set) var smart: MirrorWindow?
    private(set) var settings: NSWindow?
    private var keys: Any?
    private var observations: [NSObjectProtocol] = []
    private var subscriptions = Set<AnyCancellable>()
    private var asleep = Set<String>()
    private var terminating = false
    private var quickOpen = false
    private var lastDismissal = -Double.infinity
    private var lastOptions: Options?
    private var noteTimer: DispatchWorkItem?
    lazy var hotkey = HotKey { [weak self] in self?.toggleQuick() }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = status.button {
            button.action = #selector(barClick); button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "Adi Mirror"; button.setAccessibilityLabel("Adi Mirror")
        }
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        installMainMenu()
        prefs.$options.sink { [weak self] in self?.apply($0) }.store(in: &subscriptions)
        prefs.$look.sink { [weak self] look in
            guard let self else { return }; self.camera.setFilter(look, self.prefs.options.intensity)
        }.store(in: &subscriptions)
        camera.$aspect.removeDuplicates().sink { [weak self] ratio in self?.sizeQuick(ratio) }.store(in: &subscriptions)
        camera.onVictory = { [weak self] in
            guard let self, self.prefs.options.victoryShutter else { return }
            self.visibility()
            self.capture()
        }
        camera.onGestureError = { [weak self] in self?.toast("Hand detection unavailable. Use Space or the shutter.") }
        camera.report = { [weak self] in self?.error($0) }
        snaps.onSaved = { [weak self] url in
            guard let self, self.prefs.options.confirmation else { return }
            self.toast("Saved " + url.lastPathComponent)
        }
        snaps.onFailure = { [weak self] in self?.error($0) }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in self?.key(event) }
        let ws = NSWorkspace.shared.notificationCenter
        for (name, reason, sleeping) in [(NSWorkspace.willSleepNotification,"system",true),
                                         (NSWorkspace.didWakeNotification,"system",false),
                                         (NSWorkspace.screensDidSleepNotification,"display",true),
                                         (NSWorkspace.screensDidWakeNotification,"display",false),
                                         (NSWorkspace.sessionDidResignActiveNotification,"session",true),
                                         (NSWorkspace.sessionDidBecomeActiveNotification,"session",false)] {
            observations.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                if sleeping { self.asleep.insert(reason) } else { self.asleep.remove(reason) }
                self.visibility()
            })
        }
        observations.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                object: nil, queue: .main) { [weak self] _ in self?.fitToScreens(); self?.visibility() })
        observations.append(NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                object: nil, queue: .main) { [weak self] _ in self?.visibility() })
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        ui.login = SMAppService.mainApp.status
        if camera.phase == .denied && AVCaptureDevice.authorizationStatus(for: .video) == .authorized { camera.retry() }
    }
    func applicationDidHide(_ notification: Notification) { visibility() }
    func applicationDidUnhide(_ notification: Notification) { visibility() }
    private func apply(_ value: Options) {
        let old = lastOptions; lastOptions = value
        if old?.icon != value.icon {
            let image = value.icon == .mirror ? Bundle.main.image(forResource: "MenuMirrorTemplate")
                : NSImage(systemSymbolName: value.icon.symbol, accessibilityDescription: "Adi Mirror")
            image?.isTemplate = true; image?.size = .init(width: 19, height: 19)
            status.button?.image = image
        }
        if old?.appearance != value.appearance {
            NSApp.appearance = value.appearance == .system ? nil : NSAppearance(named: value.appearance == .light ? .aqua : .darkAqua)
        }
        if old?.shortcut != value.shortcut {
            do { try hotkey.install(value.shortcut); ui.shortcutIssue = nil }
            catch { ui.shortcutIssue = error.localizedDescription }
        }
        if old?.victoryShutter != value.victoryShutter { camera.setVictoryShutter(value.victoryShutter) }
        if old?.intensity != value.intensity { camera.setFilter(prefs.look, value.intensity) }
        if old?.size != value.size { sizeQuick(camera.aspect, width: value.size.width) }
        if old?.floating != value.floating { smart?.level = value.floating ? .floating : .normal }
        if old?.opacity != value.opacity { smart?.alphaValue = value.opacity }
        if old?.spaces != value.spaces { smart?.collectionBehavior = value.spaces ? [.canJoinAllSpaces,.fullScreenAuxiliary] : [.moveToActiveSpace,.fullScreenAuxiliary] }
    }
    func setShortcut(_ choice: Shortcut) {
        do { try hotkey.install(choice); prefs.options.shortcut = choice; ui.shortcutIssue = nil }
        catch { ui.shortcutIssue = error.localizedDescription }
    }
    private func sizeQuick(_ ratio: CGFloat, width: CGFloat? = nil) {
        let visible = status?.button?.window?.screen?.visibleFrame.size ?? CGSize(width: 1000,height: 800)
        let w = min(width ?? prefs.options.size.width, visible.width - 24)
        popover.contentSize = NSSize(width: w, height: min(max(228,w/ratio), visible.height - 35))
    }
    @objc func barClick() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            let menu = NSMenu()
            for (name, action) in [("Quick Mirror",#selector(toggleQuick)),("Smart Window",#selector(openSmart)),
                                    ("Settings…",#selector(openSettings)),("Open Snaps Folder",#selector(openFolder))] {
                let item = menu.addItem(withTitle: name, action: action, keyEquivalent: ""); item.target = self
            }
            menu.addItem(.separator()); menu.addItem(withTitle: "Quit Adi Mirror", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            if let button = status.button { menu.popUp(positioning: nil, at: .init(x: 0,y: button.bounds.minY-4), in: button) }
        } else if ProcessInfo.processInfo.systemUptime - lastDismissal > 0.18 { toggleQuick() }
    }
    @objc func toggleQuick() { if popover.isShown { popover.performClose(nil) } else { openQuick() } }
    func openQuick() {
        guard let button = status.button else { return }
        NSApp.activate()
        if popover.contentViewController == nil {
            let host = NSHostingController(rootView: MirrorView(app: self, mode: .quick))
            host.sizingOptions = []
            popover.contentViewController = host
        }
        sizeQuick(camera.aspect)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        if popover.isShown { smart?.close() }
    }
    func popoverDidShow(_ notification: Notification) { quickOpen = true; visibility() }
    func popoverWillClose(_ notification: Notification) {
        quickOpen = false; lastDismissal = ProcessInfo.processInfo.systemUptime; visibility()
    }
    func popoverDidClose(_ notification: Notification) {
        if !popover.isShown { popover.contentViewController = nil }
    }
    @objc func openSmart() {
        if smart == nil {
            let win = MirrorWindow(contentRect: NSRect(x: 0,y: 0,width: 500,height: 302),
                                   styleMask: [.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],
                                   backing: .buffered, defer: false)
            win.title = "Smart Window"; win.titleVisibility = .hidden; win.titlebarAppearsTransparent = true
            win.isMovableByWindowBackground = true; win.isReleasedWhenClosed = false
            win.standardWindowButton(.closeButton)?.isHidden = true
            win.standardWindowButton(.miniaturizeButton)?.isHidden = true
            win.standardWindowButton(.zoomButton)?.isHidden = true
            win.minSize = NSSize(width: 330,height: 220)
            win.contentView = NSHostingView(rootView: MirrorView(app: self, mode: .smart).ignoresSafeArea())
            win.level = prefs.options.floating ? .floating : .normal
            win.alphaValue = prefs.options.opacity
            win.collectionBehavior = prefs.options.spaces ? [.canJoinAllSpaces,.fullScreenAuxiliary] : [.moveToActiveSpace,.fullScreenAuxiliary]
            win.center()
            if let saved = prefs.options.windowFrame {
                let frame = NSRectFromString(saved)
                var next = win.frame
                if prefs.options.rememberSize { next.size = frame.size }
                if prefs.options.rememberPosition { next.origin = frame.origin }
                win.setFrame(next, display: false)
            }
            smart = win; fitToScreens(); win.delegate = self
        }
        NSApp.activate(); smart?.deminiaturize(nil); smart?.makeKeyAndOrderFront(nil)
        if popover.isShown { popover.performClose(nil) }
        visibility()
    }
    func openVideoEffects() {
        guard camera.phase == .live else { return }
        // A transient popover dismisses when Control Center takes focus. Keep a visible
        // preview in Smart Window so the camera and the system controls remain available.
        if popover.isShown { openSmart() }
        AVCaptureDevice.showSystemUserInterface(.videoEffects)
    }
    func fitToScreens() {
        guard let win = smart, let screen = NSScreen.screens.max(by: {
            area($0.visibleFrame.intersection(win.frame)) < area($1.visibleFrame.intersection(win.frame))
        }) else { return }
        let rect = screen.visibleFrame
        var frame = win.frame
        frame.size.width = min(frame.width,rect.width); frame.size.height = min(frame.height,rect.height)
        frame.origin.x = min(max(rect.minX,frame.minX),rect.maxX-frame.width)
        frame.origin.y = min(max(rect.minY,frame.minY),rect.maxY-frame.height)
        if win.frame != frame { win.setFrame(frame, display: true) }
    }
    private func area(_ rect: NSRect) -> CGFloat { rect.isNull ? 0 : rect.width * rect.height }
    func visibility() {
        let windowVisible = smart.map { $0.isVisible && !$0.isMiniaturized && $0.occlusionState.contains(.visible) } ?? false
        let quickVisible = quickOpen && popover.isShown && (popover.contentViewController?.view.window?.occlusionState.contains(.visible) == true)
        camera.setNeeded(!terminating && !NSApp.isHidden && asleep.isEmpty && (quickVisible || windowVisible))
    }
    func windowDidMiniaturize(_ notification: Notification) { visibility() }
    func windowDidDeminiaturize(_ notification: Notification) { visibility() }
    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === smart {
            remember(window); smart = nil; visibility()
        }
    }
    private func remember(_ win: NSWindow) {
        var rect = prefs.options.windowFrame.map(NSRectFromString) ?? win.frame
        if prefs.options.rememberPosition { rect.origin = win.frame.origin }
        if prefs.options.rememberSize { rect.size = win.frame.size }
        let text = NSStringFromRect(rect)
        if prefs.options.windowFrame != text { prefs.options.windowFrame = text }
    }
    func windowDidMove(_ notification: Notification) { if let smart { remember(smart) } }
    func windowDidEndLiveResize(_ notification: Notification) { if let smart { remember(smart) } }
    private func key(_ event: NSEvent) -> NSEvent? {
        let mods = event.modifierFlags.intersection([.command,.option,.control,.shift])
        if mods == [.command], event.charactersIgnoringModifiers == "," { openSettings(); return nil }
        if mods == [.command,.shift], event.charactersIgnoringModifiers?.lowercased() == "m" { openSmart(); return nil }
        guard let window = event.window, window === smart || (quickOpen && window === popover.contentViewController?.view.window) else { return event }
        if mods.isEmpty && event.keyCode == 49 { if !event.isARepeat { capture() }; return nil }
        if mods.isEmpty && event.keyCode == 53 { if window === smart { smart?.close() } else { popover.performClose(nil) }; return nil }
        return event
    }
    func capture() {
        guard camera.phase == .live else { return }
        let value = prefs.options, recipe = Recipe(value, look: prefs.look)
        camera.shoot { [weak self] data in self?.snaps.accept(data, recipe: recipe, destination: Destination(bookmark: value.folderBookmark)) }
        ui.flash += 1
        if value.sound { NSSound(named: "Tink")?.play() }
    }
    func toast(_ message: String) {
        noteTimer?.cancel(); ui.notice = message
        let item = DispatchWorkItem { [weak self] in self?.ui.notice = nil }
        noteTimer = item; DispatchQueue.main.asyncAfter(deadline: .now()+2, execute: item)
    }
    @objc func openSettings() {
        if popover.isShown { popover.performClose(nil) }
        if settings == nil {
            let win = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 750,height: 530),
                               styleMask: [.titled,.closable,.miniaturizable,.fullSizeContentView], backing: .buffered, defer: false)
            win.isReleasedWhenClosed = false; win.title = "Adi Mirror Settings"; win.titleVisibility = .hidden
            win.titlebarAppearsTransparent = true; win.isMovableByWindowBackground = true
            win.contentView = NSHostingView(rootView: SettingsView(app: self).ignoresSafeArea())
            win.center(); settings = win
        }
        ui.login = SMAppService.mainApp.status
        NSApp.activate(); settings?.deminiaturize(nil); settings?.makeKeyAndOrderFront(nil)
    }
    func chooseFolder() {
        let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false; panel.canCreateDirectories = true; panel.prompt = "Use Folder"
        panel.message = "Choose where Adi Mirror saves your photos."
        guard let settings else { return }
        panel.beginSheetModal(for: settings) { response in
            guard response == .OK, let url = panel.url else { return }
            do { try self.prefs.chooseFolder(url) } catch { self.error(error.localizedDescription) }
        }
    }
    @objc func openFolder() {
        do {
            try Destination(bookmark: prefs.options.folderBookmark).access { url in
                guard NSWorkspace.shared.open(url) else { throw MirrorError("Finder could not open this folder. Choose a folder in Snaps settings.") }
            }
        } catch { self.error(error.localizedDescription) }
    }
    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { self.error(error.localizedDescription) }
        ui.login = SMAppService.mainApp.status
    }
    func reset() {
        if [.enabled,.requiresApproval].contains(SMAppService.mainApp.status) { setLogin(false) }
        prefs.options = Options(); prefs.look = .original
    }
    func error(_ message: String) {
        let alert = NSAlert(); alert.messageText = "Adi Mirror"; alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if snaps.count > 0 { alert.addButton(withTitle: "Snaps Settings…") }
        NSApp.activate()
        let completion: (NSApplication.ModalResponse) -> Void = { response in
            if response == .alertSecondButtonReturn { self.ui.section = .snaps; self.openSettings() }
        }
        if let win = NSApp.keyWindow, win !== popover.contentViewController?.view.window, win.attachedSheet == nil {
            alert.beginSheetModal(for: win, completionHandler: completion)
        } else { completion(alert.runModal()) }
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if snaps.writing > 0 || camera.capturing > 0 || snaps.volatileCount > 0 {
            error("A photo is still being saved or is held in memory. Finish saving it in Snaps settings before quitting.")
            return .terminateCancel
        }
        terminating = true; visibility()
        return .terminateNow
    }
    func applicationWillTerminate(_ notification: Notification) {
        if let keys { NSEvent.removeMonitor(keys) }
        if let smart { remember(smart) }
    }
    private func installMainMenu() {
        let menu = NSMenu(), item = NSMenuItem(), appMenu = NSMenu()
        let settingsItem = appMenu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Adi Mirror", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.submenu = appMenu; menu.addItem(item); NSApp.mainMenu = menu
    }
}
