import Vision
import CoreVideo

struct Finger {
    let base: CGPoint
    let middle: CGPoint
    let tip: CGPoint
    func extended(from wrist: CGPoint, palm: CGFloat) -> Bool {
        let first = CGVector(dx: middle.x-base.x,dy: middle.y-base.y)
        let next = CGVector(dx: tip.x-middle.x,dy: tip.y-middle.y)
        let length = hypot(first.dx,first.dy)
        let product = length*hypot(next.dx,next.dy)
        guard length > palm*0.09, product > 0 else { return false }
        let alignment = (first.dx*next.dx + first.dy*next.dy)/product
        return alignment > 0.35 && distance(base,tip) > 1.52*length &&
            distance(wrist,tip) > distance(wrist,middle) + palm*0.13
    }
}
private func distance(_ a: CGPoint,_ b: CGPoint) -> CGFloat { hypot(a.x-b.x,a.y-b.y) }
struct HandShape {
    let wrist: CGPoint
    let index, middle, ring, little: Finger
    var isVictory: Bool {
        let palm = max(distance(wrist,middle.base),distance(index.base,little.base))
        guard palm > 0, index.extended(from: wrist,palm: palm), middle.extended(from: wrist,palm: palm),
              !ring.extended(from: wrist,palm: palm), !little.extended(from: wrist,palm: palm) else { return false }
        return distance(index.tip,middle.tip) > max(0.37*palm,1.25*distance(index.base,middle.base))
    }
    static func read(_ observation: VNHumanHandPoseObservation, size: CGSize) -> HandShape? {
        guard let points = try? observation.recognizedPoints(.all) else { return nil }
        typealias Joint = VNHumanHandPoseObservation.JointName
        func point(_ joint: Joint) -> CGPoint? {
            guard let p = points[joint], p.confidence >= 0.20 else { return nil }
            return CGPoint(x: p.x*size.width,y: p.y*size.height)
        }
        func finger(_ mcp: Joint,_ pip: Joint,_ tip: Joint) -> Finger? {
            guard let a = point(mcp),let b = point(pip),let c = point(tip) else { return nil }
            return Finger(base: a,middle: b,tip: c)
        }
        guard let wrist = point(.wrist),let i = finger(.indexMCP,.indexPIP,.indexTip),
              let m = finger(.middleMCP,.middlePIP,.middleTip),let r = finger(.ringMCP,.ringPIP,.ringTip),
              let l = finger(.littleMCP,.littlePIP,.littleTip) else { return nil }
        return HandShape(wrist: wrist,index: i,middle: m,ring: r,little: l)
    }
}
struct VictoryLatch {
    private var since: Double?
    private var lastSeen: Double?
    private var latched = false
    mutating func update(matched: Bool, at time: Double) -> Bool {
        if !matched {
            if let lastSeen, time-lastSeen >= 0.60 { self = Self() }
            else if !latched { since = nil }
            return false
        }
        if let lastSeen, time-lastSeen > 0.65 && !latched { since = nil }
        lastSeen = time
        if since == nil { since = time }
        guard !latched, let since, time-since >= 0.40 else { return false }
        latched = true
        return true
    }
}
// Frame submission runs on the capture output queue. Drop busy samples instead of queuing
// images. Vision and its short-lived hand landmarks stay on this Mac.
final class VictoryShutter {
    private let worker = DispatchQueue(label: "com.adityacyber.adimirror.handpose",qos: .userInitiated)
    private let available = DispatchSemaphore(value: 1)
    private var lastSubmission = -Double.infinity
    private lazy var request: VNDetectHumanHandPoseRequest = {
        let request = VNDetectHumanHandPoseRequest(); request.maximumHandCount = 2; return request
    }()
    private var latch = VictoryLatch()
    private var epoch = 0
    var fire: ((Int) -> Void)?
    var failed: ((Int) -> Void)?
    private var reportedError = false
    func reset() {
        lastSubmission = -.infinity
        worker.async { self.epoch = 0; self.latch = VictoryLatch(); self.reportedError = false }
    }
    func sample(_ buffer: CVPixelBuffer, token: Int, now: Double) {
        guard now-lastSubmission >= 0.125, available.wait(timeout: .now()) == .success else { return }
        lastSubmission = now
        worker.async {
            defer { self.available.signal() }
            autoreleasepool {
                if self.epoch != token { self.latch = VictoryLatch(); self.epoch = token }
                let handler = VNImageRequestHandler(cvPixelBuffer: buffer,orientation: .up)
                do {
                    try handler.perform([self.request])
                    let size = CGSize(width: CVPixelBufferGetWidth(buffer),height: CVPixelBufferGetHeight(buffer))
                    let matched = self.request.results?.contains { HandShape.read($0,size: size)?.isVictory == true } ?? false
                    if self.latch.update(matched: matched,at: now) { self.fire?(token) }
                } catch {
                    self.latch = VictoryLatch()
                    if !self.reportedError { self.reportedError = true; self.failed?(token) }
                }
            }
        }
    }
}
