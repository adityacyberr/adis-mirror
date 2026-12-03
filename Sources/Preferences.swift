import AppKit
import Combine
import Carbon.HIToolbox

enum Appearance: String, Codable, CaseIterable { case system = "System", light = "Light", dark = "Dark" }
enum PreviewSize: String, Codable, CaseIterable {
    case compact = "Compact", regular = "Standard", large = "Large"
    var width: CGFloat { switch self { case .compact: 340; case .regular: 440; case .large: 570 } }
}
enum BarIcon: String, Codable, CaseIterable {
    case mirror = "Mirror", camera = "Camera", lens = "Lens"
    var symbol: String { switch self { case .mirror: "menubar"; case .camera: "camera"; case .lens: "camera.aperture" } }
}
enum Shortcut: String, Codable, CaseIterable {
    case standard = "⌥⇧M", alternate = "⌃⌥M", second = "⌥⇧J", disabled = "Off"
    var key: UInt32 { UInt32(self == .second ? kVK_ANSI_J : kVK_ANSI_M) }
    var modifiers: UInt32 { UInt32(optionKey | (self == .alternate ? controlKey : shiftKey)) }
}
struct Options: Codable, Equatable {
    var icon = BarIcon.mirror
    var shortcut = Shortcut.standard
    var appearance = Appearance.system
    var size = PreviewSize.regular
    var quality = 0.95
    var mirrorPhoto = true
    var watermark = false
    // Missing in the initial 1.0 preferences. Existing users receive the same default.
    private var victoryShutterEnabled: Bool?
    var victoryShutter: Bool {
        get { victoryShutterEnabled ?? true }
        set { victoryShutterEnabled = newValue }
    }
    var sound = false
    var confirmation = true
    var folderBookmark: Data?
    var folderPath: String?
    var defaultLook = Look.original
    var lastLook = Look.original
    var remembersLook = true
    var intensity = 0.75
    var floating = true
    var opacity = 1.0
    var rememberPosition = true
    var rememberSize = true
    var autoHide = true
    var spaces = true
    var windowFrame: String?
}
final class Preferences: ObservableObject {
    let defaults: UserDefaults
    static let key = "mirror.options.v1"
    @Published var options: Options {
        didSet {
            if let data = try? PropertyListEncoder().encode(options) { defaults.set(data, forKey: Self.key) }
        }
    }
    @Published var look: Look {
        didSet { if options.remembersLook && options.lastLook != look { options.lastLook = look } }
    }
    init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let value = defaults.data(forKey: Self.key).flatMap { try? PropertyListDecoder().decode(Options.self, from: $0) } ?? Options()
        options = value
        look = value.remembersLook ? value.lastLook : value.defaultLook
    }
    func resetFilters() {
        options.defaultLook = .original
        options.remembersLook = true
        options.intensity = Options().intensity
        look = .original
    }
    func chooseFolder(_ url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        options.folderBookmark = data
        options.folderPath = url.path
    }
}
struct MirrorError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
