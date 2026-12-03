import AppKit
import CoreImage
import ImageIO
import Vision

@main enum CoreTests {
    static var passed = 0
    static func check(_ value: Bool,_ name: String) throws {
        guard value else { throw MirrorError("FAIL " + name) }
        passed += 1; print("PASS " + name)
    }
    static func bitmap(_ image: CIImage) -> [UInt8] {
        let rect = image.extent.integral
        var result = [UInt8](repeating: 0,count: Int(rect.width*rect.height)*4)
        Imaging.context.render(image,toBitmap: &result,rowBytes: Int(rect.width)*4,bounds: rect,format: .RGBA8,colorSpace: Imaging.color)
        return result
    }
    static func waitFor(_ predicate: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(8)
        while !predicate() && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        return predicate()
    }
    static func main() throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("AdiMirrorTest-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: temp,withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let suite = "test.AdiMirror." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = Preferences(defaults)
        try check(prefs.options.quality == 0.95 && !prefs.options.watermark && prefs.options.mirrorPhoto, "capture defaults")
        prefs.options.opacity = 0.62; prefs.look = .noir
        prefs.options.windowFrame = "{{14, 21}, {499, 310}}"; prefs.options.appearance = .dark
        let read = Preferences(defaults)
        try check(read.options == prefs.options && read.look == .noir, "settings, frame and last filter reload from preferences")
        prefs.options.remembersLook = false; prefs.options.defaultLook = .soft
        try check(Preferences(defaults).look == .soft,"default filter takes effect when remembering is off")
        prefs.resetFilters()
        try check(prefs.look == .original && prefs.options.remembersLook && prefs.options.intensity == 0.75,"filter reset")
        try check(Destination.standard.path.hasSuffix("/Pictures/Adi Mirror/Snaps"),"default Pictures destination")
        let date = Date(timeIntervalSince1970: 0), zone = TimeZone(secondsFromGMT: 19800)!
        let stem = Imaging.stamp(date,"yyyy-MM-dd_HH-mm-ss",zone: zone)
        try check(stem == "1970-01-01_05-30-00","local date and 24-hour filename")
        let constant = Data([1,2,3]), untouched = try SnapFiles.save(constant,stem: stem,in: temp)
        let lock = NSLock()
        var files: [URL] = [], errors: [String] = []
        DispatchQueue.concurrentPerform(iterations: 30) { n in
            do {
                let u = try SnapFiles.save(Data([UInt8(n)]),stem: stem,in: temp)
                lock.lock(); files.append(u); lock.unlock()
            } catch { lock.lock(); errors.append(error.localizedDescription); lock.unlock() }
        }
        try check(errors.isEmpty && Set(files).count == 30 && (try Data(contentsOf: untouched)) == constant,
                  "30 simultaneous same-second saves preserve all photos and the original")
        try check(files.map(\.lastPathComponent).contains(stem + "_031.jpg"),"collision suffixes")
        do { _ = try SnapFiles.save(constant,stem: stem,in: untouched); throw MirrorError("FAIL non-directory write succeeded") }
        catch let e as MirrorError { throw e } catch { try check(true,"file write errors propagate") }

        let rect = CGRect(x: 0,y: 0,width: 320,height: 180)
        let left = CIImage(color: CIColor(red: 0.8,green: 0.43,blue: 0.25)).cropped(to: rect)
        let band = CIImage(color: CIColor(red: 0.22,green: 0.44,blue: 0.74)).cropped(to: CGRect(x: 160,y: 0,width: 160,height: 180))
        let source = band.composited(over: left)
        let base = bitmap(source)
        let mirror = bitmap(Imaging.prepared(source,look: .original,amount: 1,mirrored: true))
        try check(Array(mirror[0...3]) == Array(base[(319*4)...(319*4+3)]),"horizontal reflection exchanges left and right")
        var options = Options(); options.mirrorPhoto = false; options.intensity = 1
        for look in Look.allCases {
            let preview = Imaging.prepared(source,look: look,amount: 1,mirrored: false)
            let expected = bitmap(preview)
            try check(preview.extent == rect && (look == .original || expected != base) && bitmap(look.apply(source,amount: 0)) == base,
                      look.rawValue + " extent, effect and zero intensity")
            let data = try Imaging.jpeg(source,recipe: Recipe(options,look: look,date: date,zone: zone))
            let decoded = CIImage(data: data)!
            let actual = bitmap(decoded)
            let difference = zip(expected,actual).map { abs(Int($0)-Int($1)) }.reduce(0,+)
            try check(decoded.extent == rect && Double(difference)/Double(actual.count) < 4,
                      look.rawValue + " live filter matches decoded saved JPEG")
        }
        let neutral = CIImage(color: CIColor(red: 0.5,green: 0.5,blue: 0.5)).cropped(to: CGRect(x: 0,y: 0,width: 1,height: 1))
        let warm = bitmap(Look.warm.apply(neutral,amount: 1)), cool = bitmap(Look.cool.apply(neutral,amount: 1))
        try check(warm[0] > cool[0] && warm[2] < cool[2],"warm and cool shift in the intended directions")
        let plain = try Imaging.jpeg(source,recipe: Recipe(options,look: .original,date: date,zone: zone))
        options.watermark = true
        let marked = try Imaging.jpeg(source,recipe: Recipe(options,look: .original,date: date,zone: zone))
        try check(plain != marked,"optional timestamp changes JPEG pixels")
        let properties = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(marked as CFData,nil)!,0,nil)! as NSDictionary
        let exif = properties[kCGImagePropertyExifDictionary] as? NSDictionary
        try check(exif?[kCGImagePropertyExifDateTimeOriginal] as? String == "1970:01:01 05:30:00"
                  && exif?[kCGImagePropertyExifOffsetTimeOriginal] as? String == "+05:30","EXIF capture time and UTC offset")
        let recovery = temp.appendingPathComponent("Recovery")
        let store = SnapStore(recoveryDirectory: recovery)
        let bad = Destination(bookmark: Data([0,1,2,3]))
        store.accept(plain,recipe: Recipe(options,look: .sepia,date: date,zone: zone),destination: bad)
        try check(waitFor { store.writing == 0 && store.count == 1 && store.volatileCount == 0 },"failed destination retains a durable recovery JPEG")
        let restarted = SnapStore(recoveryDirectory: recovery)
        try check(waitFor { restarted.count == 1 },"unsaved photo is discovered after restart")
        try prefs.chooseFolder(temp)
        let destination = Destination(bookmark: Preferences(defaults).options.folderBookmark)
        let resolved = try destination.access { $0.resolvingSymlinksInPath().path }
        try check(resolved == temp.resolvingSymlinksInPath().path,"chosen folder bookmark resolves after reloading")
        var saved: URL?
        restarted.onSaved = { saved = $0 }
        restarted.retry(destination)
        try check(waitFor { saved != nil && restarted.writing == 0 && restarted.count == 0 },"retry publishes held photo into chosen folder")
        let memoryOnly = SnapStore(recoveryDirectory: untouched)
        memoryOnly.accept(plain,recipe: Recipe(options,look: .warm),destination: bad)
        try check(waitFor { memoryOnly.volatileCount == 1 && memoryOnly.writing == 0 },"unwritable recovery directory retains photo in memory")
        memoryOnly.retry(destination)
        try check(waitFor { memoryOnly.count == 0 && memoryOnly.writing == 0 },"memory-only photo can be saved by retry")
        try check(prefs.options.victoryShutter, "victory shutter enabled for existing preferences")
        prefs.options.victoryShutter = false
        try check(!Preferences(defaults).options.victoryShutter,"victory shutter preference survives restart")
        var latch = VictoryLatch()
        try check(!latch.update(matched: true,at: 0) && !latch.update(matched: true,at: 0.2),
                  "fleeting hand poses do not take photos")
        try check(latch.update(matched: true,at: 0.42) && !latch.update(matched: true,at: 0.9),
                  "holding a victory sign triggers exactly once")
        _ = latch.update(matched: false,at: 1.08)
        try check(!latch.update(matched: true,at: 1.18),"momentary tracking loss cannot duplicate a photo")
        _ = latch.update(matched: false,at: 2.0)
        try check(!latch.update(matched: true,at: 2.1) && latch.update(matched: true,at: 2.6),"release and repeat re-arms the shutter")
        if let dir = CommandLine.arguments.dropFirst().first {
            var buffers: [String:CVPixelBuffer] = [:]
            for name in ["victory","thumbs_down","thumbs_up","pointing_up"] {
                let file = URL(fileURLWithPath: dir).appendingPathComponent("pose-" + name + ".jpg")
                guard let input = CIImage(contentsOf: file,options: [.applyOrientationProperty:true]) else { throw MirrorError("Missing fixture " + name) }
                let image = input.transformed(by: .init(scaleX: 800/input.extent.width,y: 800/input.extent.width))
                let size = image.extent.integral.size
                var buffer: CVPixelBuffer?
                let status = CVPixelBufferCreate(nil,Int(size.width),Int(size.height),kCVPixelFormatType_32BGRA,
                    [kCVPixelBufferIOSurfacePropertiesKey: [:] as [String:Any]] as CFDictionary,&buffer)
                guard status == kCVReturnSuccess,let buffer else { throw MirrorError("Pixel buffer allocation failed") }
                Imaging.context.render(image,to: buffer,bounds: image.extent.integral,colorSpace: Imaging.color)
                buffers[name] = buffer
                let req = VNDetectHumanHandPoseRequest(); req.maximumHandCount = 2
                try VNImageRequestHandler(cvPixelBuffer: buffer,orientation: .up).perform([req])
                let match = req.results?.contains { HandShape.read($0,size: size)?.isVictory == true } ?? false
                try check(match == (name == "victory"),"Apple Vision classification on " + name + " photo")
            }
            let detector = VictoryShutter()
            var fired = 0
            detector.fire = { _ in DispatchQueue.main.async { fired += 1 } }
            for name in ["victory","victory","pointing_up","victory"] {
                for _ in 0..<12 {
                    detector.sample(buffers[name]!,token: 1,now: ProcessInfo.processInfo.systemUptime)
                    RunLoop.current.run(until: Date().addingTimeInterval(0.15))
                }
            }
            try check(fired == 2,"camera-frame detector fires once per held sign and again after release")
        }
        print("\(passed) checks passed.")
    }
}
