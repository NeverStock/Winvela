import AppKit

// Use one approved, unlabelled RGBA master for all macOS icon representations.
let input = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let source = NSBitmapImageRep(data: try Data(contentsOf: input))!.cgImage!
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let rgba = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
func bitmap(_ w: Int, _ h: Int) -> CGContext {
    CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
              space: space, bitmapInfo: rgba)!
}

func iconMaster() -> CGImage {
    let w = source.width, h = source.height
    let context = bitmap(w, h)
    context.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
    let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
    var left = w, right = 0, bottom = h, top = 0
    // Ignore near-transparent export noise when aligning the glass tile.
    for y in 0..<h {
        for x in 0..<w {
            let i = 4 * (y * w + x)
            let a = pixels[i + 3]
            if a < 12 {
                for c in 0..<4 {pixels[i + c] = 0}
            } else if a >= 128 {
                // The glass is part of the artwork. macOS needs an opaque tile
                // behind it, otherwise it adds its own opaque background plate.
                if a > 240 {
                    for c in 0..<3 {
                        let channel = (Int(pixels[i + c]) * 255 + Int(a) / 2) / Int(a)
                        pixels[i + c] = UInt8(min(255, channel))
                    }
                    pixels[i + 3] = 255
                }
                left = min(left,x)
                right = max(right,x)
                top = max(top,y)
                bottom = min(bottom,y)
            }
        }
    }
    let width = right - left + 1, height = top - bottom + 1
    precondition(min(width,height) >= 824 && abs(width - height) < 16, "Expected a square app icon")
    // Keep the antialiased contour and the existing aspect ratio.
    let bounds = CGRect(x: left-2, y: bottom-2, width: width+4, height: height+4)
    return context.makeImage()!.cropping(to: bounds)!
}
let master = iconMaster()
// Let Icon Services downsample the 64-pixel image for small Finder rows.
// Supplying tiny rasters makes it add a second background around the tile.
for points in [32, 128, 256, 512] {
    for scale in [1, 2] where points * scale >= 64 {
        let side = points * scale
        let canvas = bitmap(side, side)
        canvas.interpolationQuality = .high
        let unit = CGFloat(side) / 1024
        canvas.scaleBy(x: unit, y: unit)
        let ratio = 828.0 / CGFloat(max(master.width, master.height))
        let w = CGFloat(master.width) * ratio, h = CGFloat(master.height) * ratio
        canvas.setShadow(offset: CGSize(width: 0, height: -9), blur: 18,
                         color: CGColor(gray: 0, alpha: 0.22))
        canvas.draw(master, in: CGRect(x: (1024-w)/2, y: (1024-h)/2, width: w, height: h))
        let rep = NSBitmapImageRep(cgImage: canvas.makeImage()!)
        let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name))
    }
}
