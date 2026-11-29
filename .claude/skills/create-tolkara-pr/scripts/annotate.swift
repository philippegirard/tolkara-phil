// Screenshot preparation for pull requests: black out personal details and
// draw red boxes around the feature. Writes a PNG.
//
//   annotate IN OUT [--black X Y W H]... [--box X Y W H]...
//
// Coordinates are pixels from the top-left of IN. --black fills a rectangle
// with opaque black (names, emails, chat); --box draws a red outline around
// a rectangle (the feature). Black-outs are drawn first, boxes on top.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let args = Array(CommandLine.arguments.dropFirst())
guard args.count >= 2 else {
    FileHandle.standardError.write("usage: annotate IN OUT [--black X Y W H]... [--box X Y W H]...\n".data(using: .utf8)!)
    exit(2)
}
var blacks: [CGRect] = [], boxes: [CGRect] = []
var i = 2
while i < args.count {
    guard i + 4 < args.count, let x = Double(args[i + 1]), let y = Double(args[i + 2]), let w = Double(args[i + 3]), let h = Double(args[i + 4]),
          args[i] == "--black" || args[i] == "--box" else {
        FileHandle.standardError.write("bad argument near \(args[i])\n".data(using: .utf8)!); exit(2)
    }
    (args[i] == "--black" ? { blacks.append(CGRect(x: x, y: y, width: w, height: h)) } : { boxes.append(CGRect(x: x, y: y, width: w, height: h)) })()
    i += 5
}
guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[0]) as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    FileHandle.standardError.write("cannot read \(args[0])\n".data(using: .utf8)!); exit(1)
}
let width = image.width, height = image.height
let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
// Top-left coordinates to Core Graphics' bottom-left ones.
func flipped(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: Double(height) - r.minY - r.height, width: r.width, height: r.height) }
context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
for rect in blacks { context.fill(flipped(rect)) }
let line = max(4.0, Double(min(width, height)) / 200)
context.setStrokeColor(CGColor(red: 0.92, green: 0.1, blue: 0.1, alpha: 1))
context.setLineWidth(line)
for rect in boxes { context.stroke(flipped(rect).insetBy(dx: line / 2, dy: line / 2)) }
guard let output = CGImageDestinationCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(1) }
CGImageDestinationAddImage(output, context.makeImage()!, nil)
guard CGImageDestinationFinalize(output) else { exit(1) }
