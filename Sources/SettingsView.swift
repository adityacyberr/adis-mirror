import SwiftUI
import ServiceManagement

private struct PreferenceCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading,spacing: 0) { content }
            .padding(.horizontal,14).background(.background.opacity(0.78),in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.085), lineWidth: 1))
    }
}
private struct SettingRow<Control: View>: View {
    let title: String
    var detail: String? = nil
    @ViewBuilder var control: Control
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading,spacing: 3) {
                Text(title).font(.system(size: 13,weight: .medium))
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false,vertical: true) }
            }
            Spacer(minLength: 5)
            control
        }.padding(.vertical,10).frame(minHeight: 39)
    }
}
struct SettingsView: View {
    let app: App
    @ObservedObject private var prefs: Preferences
    @ObservedObject private var ui: InterfaceState
    @ObservedObject private var snaps: SnapStore
    @State private var confirmReset = false
    @State private var hovered: SectionName?
    init(app: App) { self.app = app; prefs = app.prefs; ui = app.ui; snaps = app.snaps }
    private var icon: NSImage { NSApp.applicationIconImage ?? NSImage(size: .init(width: 1,height: 1)) }
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading,spacing: 3) {
                HStack(spacing: 8) {
                    Image(nsImage: icon).resizable().frame(width: 37,height: 37)
                    Text("Adi Mirror").font(.system(size: 17,weight: .semibold,design: .rounded))
                }.padding(.horizontal,7).padding(.bottom,20)
                ForEach(SectionName.allCases) { section in
                    Button { ui.section = section } label: {
                        HStack(spacing: 10) {
                            Image(systemName: section.symbol).font(.system(size: 14,weight: .medium))
                                .frame(width: 19).foregroundStyle(ui.section == section ? iris : .secondary)
                            Text(section.rawValue).font(.system(size: 13,weight: ui.section == section ? .semibold : .regular))
                            Spacer()
                            if section == .snaps && snaps.count > 0 { Text(String(snaps.count)).font(.caption) }
                        }.padding(.horizontal,10).frame(height: 34)
                            .background(ui.section == section ? iris.opacity(0.17) : Color.primary.opacity(hovered == section ? 0.05 : 0),
                                        in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
                    }.buttonStyle(.plain).onHover { hovered = $0 ? section : nil }
                        .accessibilityAddTraits(ui.section == section ? .isSelected : [])
                }
                Spacer()
                Button("Quit Adi Mirror") { NSApp.terminate(nil) }.buttonStyle(.link)
                    .font(.caption).foregroundStyle(.secondary).padding(10)
            }.padding(.horizontal,12).padding(.top,46).padding(.bottom,10)
                .frame(width: 185).background(.regularMaterial)
            Divider()
            VStack(alignment: .leading,spacing: 0) {
                Text(ui.section.rawValue).font(.system(size: 27,weight: .semibold,design: .rounded))
                    .padding(.top,39).padding(.bottom,19).padding(.horizontal,26)
                ScrollView {
                    VStack(alignment: .leading,spacing: 14) {
                        switch ui.section {
                        case .general: general
                        case .snaps: snapSettings
                        case .filters: filterSettings
                        case .smart: windowSettings
                        case .about: about
                        }
                    }.padding(.horizontal,26).padding(.bottom,24).frame(maxWidth: .infinity,alignment: .leading)
                }
            }.frame(maxWidth: .infinity,maxHeight: .infinity,alignment: .topLeading)
                .background(Color(nsColor: .windowBackgroundColor))
        }.tint(iris).toggleStyle(.switch).controlSize(.small)
            .frame(width: 750,height: 530)
            .alert("Reset all preferences?",isPresented: $confirmReset) {
                Button("Cancel",role: .cancel) {}
                Button("Reset Preferences",role: .destructive) { app.reset() }
            } message: { Text("Restores the original settings, save folder, shortcut and login preference. Your photos stay in their folders.") }
    }
    private func group(_ text: String) -> some View {
        Text(text).font(.system(size: 12,weight: .semibold)).foregroundStyle(.secondary).padding(.leading,2)
    }
    private func toggle(_ label: String, _ value: Binding<Bool>, detail: String? = nil) -> some View {
        SettingRow(title: label,detail: detail) { Toggle(label,isOn: value).labelsHidden().accessibilityLabel(label) }
    }
    private func picker<T: Hashable & CaseIterable & RawRepresentable>(_ title: String, _ binding: Binding<T>) -> some View where T.RawValue == String {
        SettingRow(title: title) {
            Picker(title,selection: binding) {
                ForEach(Array(T.allCases),id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().fixedSize()
        }
    }
    private func slider(_ title: String, _ binding: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        SettingRow(title: title) {
            Slider(value: binding,in: range).frame(width: 108).accessibilityLabel(title)
            Text(binding.wrappedValue,format: .percent.precision(.fractionLength(0)))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 36,alignment: .trailing)
        }
    }
    @ViewBuilder private var general: some View {
        group("Startup")
        PreferenceCard {
            toggle("Launch at login",Binding(get: { ui.login == .enabled || ui.login == .requiresApproval },set: app.setLogin),
                   detail: loginDescription)
            if ui.login == .requiresApproval {
                Divider(); Button("Open Login Items Settings…") { SMAppService.openSystemSettingsLoginItems() }.padding(.vertical,9)
            }
        }
        group("Quick Mirror")
        PreferenceCard {
            picker("Menu bar icon",$prefs.options.icon); Divider()
            picker("Global shortcut",Binding(get: { prefs.options.shortcut },set: app.setShortcut)); Divider()
            picker("Preview size",$prefs.options.size); Divider()
            picker("Appearance",$prefs.options.appearance)
        }
        if let issue = ui.shortcutIssue { Label(issue,systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.secondary) }
    }
    private var loginDescription: String {
        switch ui.login { case .enabled: "Registered. Adi Mirror opens quietly in the menu bar."
        case .requiresApproval: "Waiting for approval in System Settings."
        case .notFound: "macOS could not locate the app. Move it to Applications."
        default: "Open Adi Mirror in the menu bar when you sign in." }
    }
    @ViewBuilder private var snapSettings: some View {
        group("Destination")
        PreferenceCard {
            HStack(spacing: 10) {
                Image(systemName: "folder.fill").foregroundStyle(iris).font(.title2)
                Text((prefs.options.folderPath ?? Destination.standard.path) as String)
                    .font(.callout).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                Spacer()
            }.padding(.vertical,10)
            Divider()
            HStack {
                Button("Change Folder…") { app.chooseFolder() }
                Button("Open Folder") { app.openFolder() }
                if prefs.options.folderBookmark != nil {
                    Spacer(); Button("Use Default") { prefs.options.folderBookmark = nil; prefs.options.folderPath = nil }.buttonStyle(.link)
                }
            }.padding(.vertical,8)
        }
        if snaps.count > 0 {
            PreferenceCard {
                SettingRow(title: "\(snaps.count) unsaved photo(s)", detail: "Retry in the selected destination.") {
                    Button("Retry Save") { snaps.retry(Destination(bookmark: prefs.options.folderBookmark)) }.disabled(snaps.writing > 0)
                }
            }
        }
        group("Capture")
        PreferenceCard {
            slider("JPEG quality",$prefs.options.quality,0.50...1); Divider()
            toggle("Mirror saved photos",$prefs.options.mirrorPhoto); Divider()
            toggle("Date and time watermark",$prefs.options.watermark); Divider()
            toggle("Victory-sign shutter",$prefs.options.victoryShutter,detail: "Hold ✌️ to save a photo. Lower your hand to take another."); Divider()
            toggle("Shutter sound",$prefs.options.sound); Divider()
            toggle("Save confirmation",$prefs.options.confirmation)
        }
    }
    @ViewBuilder private var filterSettings: some View {
        group("Camera look")
        PreferenceCard {
            picker("Default filter",Binding(get: { prefs.options.defaultLook },set: {
                prefs.options.defaultLook = $0
                if !prefs.options.remembersLook { prefs.look = $0 }
            })); Divider()
            toggle("Remember last selected filter",Binding(get: { prefs.options.remembersLook },set: {
                prefs.options.remembersLook = $0
                if $0 { prefs.options.lastLook = prefs.look } else { prefs.look = prefs.options.defaultLook }
            }),detail: "Use your most recent look when Adi Mirror launches."); Divider()
            slider("Filter intensity",$prefs.options.intensity,0...1)
        }
        Button("Reset Filter Preferences") { prefs.resetFilters() }
    }
    @ViewBuilder private var windowSettings: some View {
        group("Floating preview")
        PreferenceCard {
            toggle("Always on top",$prefs.options.floating); Divider()
            slider("Window opacity",$prefs.options.opacity,0.35...1); Divider()
            toggle("Show across Spaces",$prefs.options.spaces); Divider()
            toggle("Hide controls automatically",$prefs.options.autoHide,detail: "Move the pointer over the preview to reveal them.")
        }
        group("Window restoration")
        PreferenceCard {
            toggle("Remember window position",$prefs.options.rememberPosition); Divider()
            toggle("Remember window size",$prefs.options.rememberSize)
        }
    }
    @ViewBuilder private var about: some View {
        HStack(spacing: 14) {
            Image(nsImage: icon).resizable().frame(width: 80,height: 80)
            VStack(alignment: .leading,spacing: 4) {
                Text("Adi Mirror").font(.system(size: 24,weight: .semibold,design: .rounded))
                Text("Your reflection, one click away.").font(.callout).foregroundStyle(.secondary)
            }
        }
        PreferenceCard {
            SettingRow(title: "Version") { Text("1.0.0") }; Divider()
            SettingRow(title: "Developed by") { Text("Aditya Cyber") }
        }
        group("Privacy")
        Text("Your mirror runs on this Mac. The camera starts when you open a preview and stops when the previews are hidden. The shutter, Space, or a held victory sign saves a local photo. Hand detection runs on this Mac while the preview is visible. Adi Mirror uses no microphone, network connection or analytics.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false,vertical: true)
        Button("Reset All Preferences…") { confirmReset = true }
    }
}
