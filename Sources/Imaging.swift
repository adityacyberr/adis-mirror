import AppKit
import CoreImage
import CoreText
import ImageIO
import UniformTypeIdentifiers

enum Look: String, Codable, CaseIterable {
    case original = "Original", mono = "Black and White", warm = "Warm", cool = "Cool", vintage = "Vintage"
    case cinematic = "Cinematic", soft = "Soft", contrast = "High Contrast", sepia = "Sepia", noir = "Noir"

    func apply(_ image: CIImage, amount: Double) -> CIImage {
        guard self != .original, amount > 0 else { return image }
        let result: CIImage
        switch self {
        case .original: return image
        case .mono: result = image.applyingFilter("CIPhotoEffectMono")
        case .warm, .cool:
            result = image.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6500, y: 0),
                "inputTargetNeutral": CIVector(x: self == .warm ? 5050 : 7950, y: 0)])
        case .vintage: result = image.applyingFilter("CIPhotoEffectInstant")
        case .cinematic:
            result = image.applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 0.80, kCIInputContrastKey: 1.11])
                .applyingFilter("CIToneCurve", parameters: [
                    "inputPoint0": CIVector(x: 0, y: 0.035), "inputPoint1": CIVector(x: 0.25, y: 0.235),
                    "inputPoint2": CIVector(x: 0.5, y: 0.52), "inputPoint3": CIVector(x: 0.75, y: 0.78),
                    "inputPoint4": CIVector(x: 1, y: 0.97)])
        case .soft:
            result = image.clampedToExtent().applyingFilter("CIBloom", parameters: [
                kCIInputRadiusKey: max(1, image.extent.width / 320), kCIInputIntensityKey: 0.25])
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 0.94])
        case .contrast: result = image.applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.28])
        case .sepia: result = image.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 0.78])
        case .noir: result = image.applyingFilter("CIPhotoEffectNoir")
        }
        let blended = image.applyingFilter("CIDissolveTransition", parameters: [
            kCIInputTargetImageKey: result, kCIInputTimeKey: min(1, amount)])
        return blended.cropped(to: image.extent)
    }
}

struct Recipe {
    let look: Look
    let amount: Double
    let mirrored: Bool
    let watermark: Bool
    let quality: Double
    let date: Date
    let zone: TimeZone
    init(_ options: Options, look: Look, date: Date = Date(), zone: TimeZone = .current) {
        self.look = look; amount = options.intensity; mirrored = options.mirrorPhoto
        watermark = options.watermark; quality = options.quality; self.date = date; self.zone = zone
    }
}
enum Imaging {
    static let color = CGColorSpace(name: CGColorSpace.sRGB)!
    static let context = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: color])
    static func stamp(_ date: Date, _ format: String, zone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = zone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
    static func prepared(_ input: CIImage, look: Look, amount: Double, mirrored: Bool) -> CIImage {
        let image = mirrored ? input.oriented(.upMirrored) : input
        return look.apply(image, amount: amount)
    }
    static func jpeg(_ image: CIImage, recipe: Recipe) throws -> Data {
        let filtered = prepared(image, look: recipe.look, amount: recipe.amount, mirrored: recipe.mirrored)
        guard var pixels = context.createCGImage(filtered, from: filtered.extent, format: .RGBA8, colorSpace: color) else {
            throw MirrorError("The photo could not be rendered.")
        }
        if recipe.watermark { pixels = try watermarked(pixels, recipe: recipe) }
        let data = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw MirrorError("The JPEG encoder is unavailable.")
        }
        let time = stamp(recipe.date, "yyyy:MM:dd HH:mm:ss", zone: recipe.zone)
        let properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: recipe.quality, kCGImagePropertyOrientation: 1,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: time,
                kCGImagePropertyExifDateTimeDigitized: time,
                kCGImagePropertyExifOffsetTimeOriginal: stamp(recipe.date, "xxx", zone: recipe.zone)],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFDateTime: time, kCGImagePropertyTIFFSoftware: "Adi Mirror"]]
        CGImageDestinationAddImage(writer, pixels, properties as CFDictionary)
        guard CGImageDestinationFinalize(writer) else { throw MirrorError("The photo could not be encoded.") }
        return data as Data
    }
    private static func watermarked(_ image: CGImage, recipe: Recipe) throws -> CGImage {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: color, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw MirrorError("There is insufficient memory to add the watermark.")
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let size = max(9, CGFloat(min(w,h)) * 0.025)
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: stamp(recipe.date, "yyyy-MM-dd  HH:mm:ss", zone: recipe.zone),
            attributes: [.font: CTFontCreateWithName("HelveticaNeue-Medium" as CFString, size, nil),
                         .foregroundColor: CGColor(gray: 1, alpha: 0.95)]))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        let pad = size * 0.7
        let rect = CGRect(x: CGFloat(w) - width - 3*pad, y: pad, width: width + 2*pad, height: size + pad)
        ctx.setFillColor(CGColor(gray: 0, alpha: 0.48))
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: pad/2, cornerHeight: pad/2, transform: nil))
        ctx.fillPath()
        ctx.textPosition = CGPoint(x: rect.minX + pad, y: rect.minY + pad * 0.72)
        CTLineDraw(line, ctx)
        guard let final = ctx.makeImage() else { throw MirrorError("The watermark could not be rendered.") }
        return final
    }
}
