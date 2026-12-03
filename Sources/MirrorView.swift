import SwiftUI
import AppKit

enum MirrorMode { case quick, smart }
let iris = Color(red: 0.54, green: 0.39, blue: 0.85)

private struct VideoSurface: NSViewRepresentable {
    let frame: CGImage?
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.contentsGravity = .resizeAspect
        view.layer?.backgroundColor = NSColor.black.cgColor
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        view.layer?.contents = frame
        CATransaction.commit()
    }
}
private struct LiveSurface: View {
    @ObservedObject var frames: PreviewFrames
    var body: some View { VideoSurface(frame: frames.image).accessibilityLabel("Mirrored camera preview") }
}
struct ToolButton: View {
    let symbol: String
    let label: String
    var active = false
    let action: () -> Void
    @State private var hovered = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white).frame(width: 30,height: 30)
                .background(active ? iris.opacity(0.8) : Color.white.opacity(hovered ? 0.19 : 0), in: Circle())
                .contentShape(Circle())
        }.buttonStyle(.plain).help(label).accessibilityLabel(label).onHover { hovered = $0 }
    }
}
private struct FilterStrip: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var frames: PreviewFrames
    var body: some View {
        VStack(spacing: 5) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Look.allCases, id: \.self) { look in
                        Button {
                            prefs.look = look
                        } label: {
                            VStack(spacing: 3) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.08))
                                    if let tile = frames.tiles[look] {
                                        Image(decorative: tile, scale: 1).resizable().scaledToFill()
                                    } else { Image(systemName: "camera.filters").foregroundStyle(.secondary) }
                                }.frame(width: 54,height: 32).clipShape(RoundedRectangle(cornerRadius: 6))
                                    .overlay { RoundedRectangle(cornerRadius: 6).stroke(prefs.look == look ? Color.white : .clear,lineWidth: 2) }
                                Text(look == .mono ? "B & W" : look.rawValue).font(.system(size: 9,weight: .medium)).lineLimit(1)
                            }.padding(2)
                        }.buttonStyle(.plain).accessibilityLabel(look.rawValue)
                            .accessibilityAddTraits(prefs.look == look ? .isSelected : [])
                    }
                }.padding(.horizontal, 3)
            }.scrollIndicators(.hidden)
            if prefs.look != .original {
                HStack {
                    Text("Intensity").font(.caption2)
                    Slider(value: $prefs.options.intensity, in: 0...1).controlSize(.mini).accessibilityLabel("Filter intensity")
                    Button("Original") { prefs.look = .original }.font(.caption2)
                }
            }
        }.padding(8).foregroundStyle(.white).background(.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 12))
    }
}
struct MirrorView: View {
    let app: App
    let mode: MirrorMode
    @ObservedObject private var camera: Camera
    @ObservedObject private var prefs: Preferences
    @ObservedObject private var ui: InterfaceState
    @State private var controls = true
    @State private var filters = false
    @State private var showEffects = false
    @State private var flash = false
    @State private var hideTask: DispatchWorkItem?
    @State private var flashTask: DispatchWorkItem?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    init(app: App, mode: MirrorMode) {
        self.app = app; self.mode = mode; camera = app.camera; prefs = app.prefs; ui = app.ui
    }
    private var shown: Bool { controls || filters || showEffects || camera.phase != .live || (mode == .smart && !prefs.options.autoHide) }
    var body: some View {
        ZStack {
            Color(red: 0.075,green: 0.071,blue: 0.085)
            if camera.phase == .live { LiveSurface(frames: camera.frames) }
            else { status }
            if flash { Color.white.opacity(0.63).allowsHitTesting(false) }
            VStack(spacing: 0) {
                HStack {
                    if mode == .smart {
                        ToolButton(symbol: "xmark", label: "Close Smart Window") { app.smart?.close() }
                            .background(.black.opacity(0.55), in: Circle())
                    }
                    Spacer()
                    if let text = ui.notice {
                        Label(text, systemImage: "checkmark.circle.fill").font(.caption.weight(.medium))
                            .padding(.horizontal,10).padding(.vertical,6).background(.black.opacity(0.72), in: Capsule())
                            .accessibilityLabel(text)
                    }
                    if shown && camera.phase == .live {
                        ToolButton(symbol: "sun.max", label: "Camera effects and lighting", active: showEffects) {
                            filters = false; showEffects.toggle(); reveal()
                        }.background(.black.opacity(0.55), in: Circle())
                    }
                }.padding(9)
                Spacer(minLength: 0)
                if showEffects && camera.phase == .live {
                    effectControls.padding(.horizontal,9).padding(.bottom,5)
                }
                if filters { FilterStrip(prefs: prefs, frames: camera.frames).padding(.horizontal, 9).padding(.bottom,5) }
                if shown { toolbar.padding(.bottom,9).transition(.opacity) }
            }.foregroundStyle(.white)
        }
        .clipShape(RoundedRectangle(cornerRadius: mode == .quick ? 14 : 10,style: .continuous))
        .preferredColorScheme(.dark)
        .onContinuousHover { phase in
            switch phase { case .active: reveal(); case .ended: scheduleHide() }
        }
        .onTapGesture { reveal() }
        .onAppear { reveal() }
        .onDisappear { hideTask?.cancel(); flashTask?.cancel(); app.camera.setThumbnails(false) }
        .onChange(of: filters) { _, value in app.camera.setThumbnails(value); reveal() }
        .onChange(of: camera.phase) { _, phase in if phase == .live { reveal() } }
        .onChange(of: ui.flash) { _, _ in
            flashTask?.cancel(); flash = true
            let item = DispatchWorkItem { withAnimation(.easeOut(duration: reduceMotion ? 0 : 0.12)) { flash = false } }
            flashTask = item; DispatchQueue.main.asyncAfter(deadline: .now()+0.045, execute: item)
        }
        .contextMenu {
            Button("Take Photo") { app.capture() }.disabled(camera.phase != .live)
            Button("Filters") { showEffects = false; filters.toggle() }
            Button("Camera Effects & Lighting") { filters = false; showEffects = true }.disabled(camera.phase != .live)
            if mode == .smart {
                Button(prefs.options.floating ? "Turn Off Always on Top" : "Keep on Top") { prefs.options.floating.toggle() }
                Button("Return to Quick Mirror") { app.openQuick() }
                Button("Minimize") { app.smart?.miniaturize(nil) }
            } else { Button("Open Smart Window") { app.openSmart() } }
            Divider(); Button("Settings…") { app.openSettings() }
        }
    }
    private var effectControls: some View {
        VStack(alignment: .leading,spacing: 6) {
            HStack {
                Toggle("Center Stage",isOn: Binding(get: { camera.effects.centerStageEnabled }, set: camera.setCenterStage))
                    .toggleStyle(.switch).controlSize(.small).disabled(!camera.effects.supportsCenterStage)
                Spacer()
                Button("Video Effects…") { app.openVideoEffects() }
                    .controlSize(.small).help("Adjust lighting and portrait effects in macOS with Smart Window visible")
            }
            Text(camera.effects.status).font(.caption2).foregroundStyle(.secondary)
            if camera.effects.centerStageEnabled && !camera.effects.centerStageActive {
                Text("Center Stage is enabled and waiting for a compatible camera configuration.").font(.caption2)
            }
        }.padding(10).background(.black.opacity(0.78),in: RoundedRectangle(cornerRadius: 11))
    }
    private var toolbar: some View {
        HStack(spacing: 7) {
            ToolButton(symbol: "camera.filters",label: "Choose filter",active: filters) { showEffects = false; filters.toggle() }
            ToolButton(symbol: "folder",label: "Open Snaps Folder") { app.openFolder() }
            Button { app.capture() } label: {
                ZStack {
                    Circle().strokeBorder(.white.opacity(0.92),lineWidth: 1.6).frame(width: 35,height: 35)
                    Circle().fill(.white).frame(width: 27,height: 27)
                }
            }.buttonStyle(.plain).disabled(camera.phase != .live).opacity(camera.phase == .live ? 1 : 0.35)
                .help(prefs.options.victoryShutter ? "Take photo (Space or ✌️)" : "Take photo (Space)").accessibilityLabel("Take photo")
            ToolButton(symbol: mode == .quick ? "macwindow.on.rectangle" : "menubar.arrow.up.rectangle",
                       label: mode == .quick ? "Open Smart Window" : "Return to Quick Mirror") {
                if mode == .quick { app.openSmart() } else { app.openQuick() }
            }
            ToolButton(symbol: "slider.horizontal.3",label: "Settings") { app.openSettings() }
        }.padding(.vertical,4).padding(.horizontal,8)
            .background(.ultraThinMaterial, in: Capsule()).environment(\.colorScheme,.dark)
            .overlay(Capsule().strokeBorder(.white.opacity(0.15),lineWidth: 0.7))
    }
    @ViewBuilder private var status: some View {
        VStack(spacing: 7) {
            switch camera.phase {
            case .denied:
                Image(systemName: "camera.badge.ellipsis").font(.title2)
                Text("Camera access is off").font(.headline)
                Text("Allow Adi Mirror in Privacy & Security → Camera.").font(.caption).foregroundStyle(.secondary)
                Button("Open Camera Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") { NSWorkspace.shared.open(url) }
                }.controlSize(.small)
            case .failed(let message):
                Image(systemName: "camera").font(.title2)
                Text("Camera unavailable").font(.headline)
                Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                Button("Try Again") { camera.retry() }.controlSize(.small)
            default:
                ProgressView().controlSize(.small)
                Text(camera.phase == .requesting ? "Allow camera access to open your mirror" : "Opening camera…")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }.multilineTextAlignment(.center).padding(.horizontal,20).padding(.bottom,32).foregroundStyle(.white)
    }
    private func reveal() { if !controls { controls = true }; scheduleHide() }
    private func scheduleHide() {
        hideTask?.cancel()
        guard !filters, !showEffects, mode == .quick || prefs.options.autoHide else { return }
        let item = DispatchWorkItem { withAnimation(.easeOut(duration: reduceMotion ? 0 : 0.2)) { controls = false } }
        hideTask = item; DispatchQueue.main.asyncAfter(deadline: .now()+2.4, execute: item)
    }
}
