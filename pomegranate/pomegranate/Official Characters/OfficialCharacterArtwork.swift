import AppKit
import CoreGraphics

enum OfficialCharacterArtwork {
    private static let cache = NSCache<NSString, NSImage>()

    static func image(named name: String?) -> NSImage? {
        guard let name else {
            return nil
        }

        if let cached = cache.object(forKey: name as NSString) {
            return cached
        }

        guard let source = NSImage(named: name) else {
            return nil
        }

        let cleaned = removeConnectedBackground(from: source) ?? source
        cache.setObject(cleaned, forKey: name as NSString)
        return cleaned
    }

    private static func removeConnectedBackground(from image: NSImage) -> NSImage? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }

        let width = cgImage.width
        let height = cgImage.height
        guard width > 2, height > 2 else {
            return image
        }

        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: width * height * bytesPerPixel)
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let keyColor = sampledBackgroundColor(in: pixels, width: width, height: height)
        var visited = [Bool](repeating: false, count: width * height)
        var queue: [Int] = []
        queue.reserveCapacity(width * 2 + height * 2)

        func enqueue(_ x: Int, _ y: Int) {
            guard x >= 0, x < width, y >= 0, y < height else {
                return
            }
            let pixelIndex = y * width + x
            guard !visited[pixelIndex] else {
                return
            }
            let byteIndex = pixelIndex * bytesPerPixel
            guard isBackgroundLike(
                red: pixels[byteIndex],
                green: pixels[byteIndex + 1],
                blue: pixels[byteIndex + 2],
                alpha: pixels[byteIndex + 3],
                keyColor: keyColor
            ) else {
                return
            }
            visited[pixelIndex] = true
            queue.append(pixelIndex)
        }

        for x in 0..<width {
            enqueue(x, 0)
            enqueue(x, height - 1)
        }
        for y in 0..<height {
            enqueue(0, y)
            enqueue(width - 1, y)
        }

        var cursor = 0
        while cursor < queue.count {
            let pixelIndex = queue[cursor]
            cursor += 1
            let x = pixelIndex % width
            let y = pixelIndex / width
            enqueue(x + 1, y)
            enqueue(x - 1, y)
            enqueue(x, y + 1)
            enqueue(x, y - 1)
        }

        for pixelIndex in queue {
            let byteIndex = pixelIndex * bytesPerPixel
            pixels[byteIndex + 3] = 0
        }

        guard let outputContext = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let outputImage = outputContext.makeImage() else {
            return nil
        }

        return NSImage(cgImage: outputImage, size: image.size)
    }

    private static func sampledBackgroundColor(in pixels: [UInt8], width: Int, height: Int) -> (red: Double, green: Double, blue: Double) {
        let points = [
            0,
            width - 1,
            (height - 1) * width,
            height * width - 1
        ]
        var red = 0.0
        var green = 0.0
        var blue = 0.0

        for pixelIndex in points {
            let byteIndex = pixelIndex * 4
            red += Double(pixels[byteIndex])
            green += Double(pixels[byteIndex + 1])
            blue += Double(pixels[byteIndex + 2])
        }

        return (red / 4.0, green / 4.0, blue / 4.0)
    }

    private static func isBackgroundLike(
        red: UInt8,
        green: UInt8,
        blue: UInt8,
        alpha: UInt8,
        keyColor: (red: Double, green: Double, blue: Double)
    ) -> Bool {
        guard alpha > 8 else {
            return true
        }

        let dr = Double(red) - keyColor.red
        let dg = Double(green) - keyColor.green
        let db = Double(blue) - keyColor.blue
        let distance = sqrt(dr * dr + dg * dg + db * db)
        return distance < 78
    }
}
