import AVFoundation

struct CameraEffects: Equatable {
    var supportsCenterStage = false
    var centerStageEnabled = false
    var centerStageActive = false
    var supportsStudioLight = false
    var studioLightActive = false
    var supportsPortrait = false
    var portraitActive = false
    var supportsEdgeLight = false
    var edgeLightActive = false

    init() {}
    init(device: AVCaptureDevice) {
        let format = device.activeFormat
        supportsCenterStage = format.isCenterStageSupported
        centerStageEnabled = AVCaptureDevice.isCenterStageEnabled
        centerStageActive = device.isCenterStageActive
        supportsStudioLight = format.isStudioLightSupported
        studioLightActive = device.isStudioLightActive
        supportsPortrait = format.isPortraitEffectSupported
        portraitActive = device.isPortraitEffectActive
        if #available(macOS 26.2, *) {
            supportsEdgeLight = format.isEdgeLightSupported
            edgeLightActive = AVCaptureDevice.isEdgeLightActive
        }
    }
    var status: String {
        var items: [String] = []
        if supportsStudioLight { items.append("Studio Light" + (studioLightActive ? " on" : "")) }
        if supportsEdgeLight { items.append("Edge Light" + (edgeLightActive ? " on" : "")) }
        if supportsPortrait { items.append("Portrait" + (portraitActive ? " on" : "")) }
        return items.isEmpty ? "Available effects depend on your camera." : items.joined(separator: " · ")
    }

    // Preserve the photo preset when it already covers the available effects. Otherwise choose
    // a smooth video format, preferring Center Stage, then lighting support and still resolution.
    static func prepare(_ device: AVCaptureDevice) {
        AVCaptureDevice.centerStageControlMode = .cooperative
        func rank(_ f: AVCaptureDevice.Format) -> Int {
            var score = f.isCenterStageSupported ? 8 : 0
            if f.isStudioLightSupported { score += 3 }
            if f.isPortraitEffectSupported { score += 1 }
            if #available(macOS 26.2, *), f.isEdgeLightSupported { score += 2 }
            return score
        }
        func pixels(_ dim: CMVideoDimensions) -> Int64 { Int64(dim.width)*Int64(dim.height) }
        func score(_ f: AVCaptureDevice.Format) -> (Int,Int64,Int64) {
            (rank(f), f.supportedMaxPhotoDimensions.map(pixels).max() ?? 0, pixels(f.formatDescription.dimensions))
        }
        let current = device.activeFormat
        let candidates = device.formats.filter {
            $0.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 30 && $0.maxFrameRate >= 24 }
        }
        guard let best = candidates.max(by: { score($0) < score($1) }), rank(best) > rank(current) else { return }
        do { try device.lockForConfiguration() } catch { return }
        defer { device.unlockForConfiguration() }
        device.activeFormat = best
    }
    static func needsVideoFrame(_ device: AVCaptureDevice) -> Bool {
        if device.isCenterStageActive || device.isStudioLightActive || device.isPortraitEffectActive { return true }
        if #available(macOS 15, *) { return device.isBackgroundReplacementActive }
        return false
    }
}

// Instance observations reflect what the current format actually applies. Class observations
// also catch changes made by the user in the system Video menu when an effect is inactive.
final class EffectsObservation: NSObject {
    private var tokens: [NSKeyValueObservation] = []
    private var classKeys = ["centerStageEnabled"]
    private let changed: () -> Void
    init(device: AVCaptureDevice, changed: @escaping () -> Void) {
        self.changed = changed
        super.init()
        if #available(macOS 26.2, *) { classKeys.append("edgeLightActive") }
        for key in classKeys { AVCaptureDevice.addObserver(self, forKeyPath: key, options: [.new], context: nil) }
        tokens = [
            device.observe(\.activeFormat,options: [.new]) { _,_ in changed() },
            device.observe(\.isCenterStageActive,options: [.new]) { _,_ in changed() },
            device.observe(\.isStudioLightActive,options: [.new]) { _,_ in changed() },
            device.observe(\.isPortraitEffectActive,options: [.new]) { _,_ in changed() }
        ]
    }
    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey:Any]?,
                               context: UnsafeMutableRawPointer?) { changed() }
    deinit { for key in classKeys { AVCaptureDevice.removeObserver(self, forKeyPath: key) } }
}
