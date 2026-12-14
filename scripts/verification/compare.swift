// Compare decoded pixels so metadata changes do not trigger visual review.
import AppKit

struct Pixels {
    let width: Int
    let height: Int
    var bytes: [UInt8]

    init(_ url: URL) throws {
        guard let image = NSBitmapImageRep(data: try Data(contentsOf: url))?.cgImage else {
            throw CocoaError(.fileReadCorruptFile)
        }
        width = image.width
        height = image.height
        bytes = [UInt8](repeating: 0, count: width * height * 4)
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        try bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            context.draw(image, in: bounds)
        }
    }

    mutating func compare(to previous: Pixels, output: URL) throws -> String {
        guard width == previous.width, height == previous.height else { return "resized" }
        if bytes == previous.bytes { return "unchanged" }
        var changed = 0
        for offset in stride(from: 0, to: bytes.count, by: 4) {
            if (0..<4).contains(where: { bytes[offset + $0] != previous.bytes[offset + $0] }) {
                changed += 1
                bytes[offset] = 255
                bytes[offset + 1] = 0
                bytes[offset + 2] = 96
                bytes[offset + 3] = 255
            } else {
                for i in 0..<3 { bytes[offset + i] /= 3 }
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: output)
        return "\(changed) changed pixels"
    }
}

let folders = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
for name in try FileManager.default.contentsOfDirectory(atPath: folders[1].path).sorted() where name.hasSuffix(".png") {
    try autoreleasepool {
        let before = folders[0].appendingPathComponent(name)
        var current = try Pixels(folders[1].appendingPathComponent(name))
        let status = FileManager.default.fileExists(atPath: before.path)
            ? try current.compare(to: Pixels(before), output: folders[2].appendingPathComponent(name))
            : "new"
        print("\(name)\t\(status)")
    }
}
