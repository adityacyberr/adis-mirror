import AppKit
import Darwin

struct Destination {
    let bookmark: Data?
    static var standard: URL {
        let path = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent("Pictures/Adi Mirror/Snaps", isDirectory: true)
    }
    func access<T>(_ action: (URL) throws -> T) throws -> T {
        var stale = false
        let url = try bookmark.map { try URL(resolvingBookmarkData: $0, options: [.withSecurityScope, .withoutUI],
                                              relativeTo: nil, bookmarkDataIsStale: &stale) } ?? Self.standard
        let scoped = bookmark != nil && url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        if bookmark == nil { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        return try action(url)
    }
}
enum SnapFiles {
    // Publish a finished file with an exclusive rename. Concurrent writers cannot replace an existing snap.
    static func save(_ data: Data, stem: String, in folder: URL) throws -> URL {
        let stage = folder.appendingPathComponent(".adi-mirror-" + UUID().uuidString)
        try data.write(to: stage, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: stage) }
        var index = 1
        while true {
            let name = index == 1 ? stem : String(format: "%@_%03ld", stem, index)
            let url = folder.appendingPathComponent(name).appendingPathExtension("jpg")
            if renamex_np(stage.path, url.path, UInt32(RENAME_EXCL)) == 0 { return url }
            let code = errno
            guard code == EEXIST else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(code),
                userInfo: [NSFilePathErrorKey: folder.path]) }
            index += 1
        }
    }
}
struct PendingSnap {
    let id: UUID
    let stem: String
    let bytes: Data?
    let file: URL?
}
final class SnapStore: ObservableObject {
    private let queue = DispatchQueue(label: "com.adityacyber.adimirror.snaps", qos: .userInitiated)
    private var pending: [PendingSnap] = [] // Owned by queue.
    private let recovery: URL
    @Published private(set) var count = 0
    @Published private(set) var writing = 0
    @Published private(set) var volatileCount = 0
    var onSaved: ((URL) -> Void)?
    var onFailure: ((String) -> Void)?
    init(recoveryDirectory: URL? = nil) {
        recovery = recoveryDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Adi Mirror/Unsaved", isDirectory: true)
        queue.async {
            let files = (try? FileManager.default.contentsOfDirectory(at: self.recovery, includingPropertiesForKeys: nil)) ?? []
            for url in files where url.pathExtension == "jpg" {
                let name = url.deletingPathExtension().lastPathComponent
                guard name.count == 56, let id = UUID(uuidString: String(name.suffix(36))) else { continue }
                self.pending.append(PendingSnap(id: id, stem: String(name.prefix(19)), bytes: nil, file: url))
            }
            self.publishCounts()
        }
    }
    // Called on main. Retain the original camera JPEG for recovery if rendering fails.
    func accept(_ original: Data, recipe: Recipe, destination: Destination) {
        writing += 1
        queue.async {
            autoreleasepool {
                let stem = Imaging.stamp(recipe.date, "yyyy-MM-dd_HH-mm-ss", zone: recipe.zone)
                var bytes = original
                do {
                    guard let image = CIImage(data: original, options: [.applyOrientationProperty: true]) else {
                        throw MirrorError("The camera image could not be decoded.")
                    }
                    bytes = try Imaging.jpeg(image, recipe: recipe)
                } catch {
                    self.retainForRecovery(bytes, stem: stem, message: "The original camera JPEG was retained. " + error.localizedDescription)
                    self.finished(); return
                }
                do {
                    let url = try destination.access { try SnapFiles.save(bytes, stem: stem, in: $0) }
                    DispatchQueue.main.async { self.onSaved?(url) }
                } catch {
                    self.retainForRecovery(bytes, stem: stem, message: error.localizedDescription)
                }
                self.finished()
            }
        }
    }
    private func retainForRecovery(_ data: Data, stem: String, message: String) {
        let id = UUID()
        let file = recovery.appendingPathComponent(stem + "_" + id.uuidString + ".jpg")
        let item: PendingSnap
        do {
            try FileManager.default.createDirectory(at: recovery, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            item = PendingSnap(id: id, stem: stem, bytes: nil, file: file)
        } catch {
            item = PendingSnap(id: id, stem: stem, bytes: data, file: nil)
        }
        pending.append(item)
        publishCounts()
        DispatchQueue.main.async {
            self.onFailure?(message + (item.file == nil
                ? " Your photo is held in memory. Keep Adi Mirror open and choose a writable folder in Snaps."
                : " Your photo is held in local recovery. Open Snaps settings to retry."))
        }
    }
    func retry(_ destination: Destination) {
        writing += 1
        queue.async {
            var failure: Error?
            for item in self.pending {
                do {
                    let data: Data
                    if let bytes = item.bytes { data = bytes }
                    else if let file = item.file { data = try Data(contentsOf: file) }
                    else { throw MirrorError("The recovery copy is unavailable.") }
                    let url = try destination.access { try SnapFiles.save(data, stem: item.stem, in: $0) }
                    if let file = item.file { try FileManager.default.removeItem(at: file) }
                    self.pending.removeAll { $0.id == item.id }
                    DispatchQueue.main.async { self.onSaved?(url) }
                } catch { failure = error; break }
            }
            self.publishCounts()
            if let error = failure { DispatchQueue.main.async { self.onFailure?(error.localizedDescription) } }
            self.finished()
        }
    }
    private func publishCounts() {
        let total = pending.count, volatile = pending.filter { $0.file == nil }.count
        DispatchQueue.main.async { self.count = total; self.volatileCount = volatile }
    }
    private func finished() { DispatchQueue.main.async { self.writing -= 1 } }
}
