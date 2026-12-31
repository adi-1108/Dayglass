import CoreGraphics
import Foundation
import ImageIO

// Sample the actual SwiftUI render at thumbnail size, before text is added.
// A repeated illustration with only a palette swap has similar edge maps.
@main enum ArtworkCheck {
    static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let url = folder.appendingPathComponent("Artwork.png")
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { fatalError("Missing artwork capture") }
        let width = 96
        let height = 60
        var maps = [[Double]]()
        for i in 0..<4 {
            let slice = image.cropping(
                to: CGRect(
                    x: i % 2 * image.width / 2, y: i / 2 * image.height / 2,
                    width: image.width / 2, height: image.height / 2))!
            var values = [UInt8](repeating: 0, count: width * height)
            values.withUnsafeMutableBytes { bytes in
                let context = CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
                context.draw(slice, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            let pixels = values.map(Double.init)
            let edges = (width..<pixels.count).map { abs(pixels[$0] - pixels[$0 - width]) }
            let norm = sqrt(edges.reduce(0) { $0 + $1 * $1 })
            precondition(norm > 100 && pixels.max()! - pixels.min()! > 90, "Empty or flat scene")
            let unit = edges.map { $0 / norm }
            for previous in maps {
                let correlation = zip(unit, previous).reduce(0.0) { $0 + $1.0 * $1.1 }
                precondition(correlation < 0.75, "Repeated scene composition")
            }
            maps.append(unit)
        }
        print("PASS · Four distinct high-contrast illustrations at thumbnail size")
    }
}
