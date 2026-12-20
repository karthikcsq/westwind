// swift icon.swift Westwind.png
import AppKit

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: swift icon.swift output.png\n", stderr)
    exit(2)
}

let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let canvas = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                       bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
canvas.translateBy(x: 0, y: CGFloat(size))
canvas.scaleBy(x: 1, y: -1)

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    let rgb = [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255 }
    return CGColor(colorSpace: space, components: rgb + [alpha])!
}

func fill(_ outline: CGPath, _ colors: [CGColor], from: CGPoint, to: CGPoint) {
    let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
    canvas.saveGState()
    canvas.addPath(outline)
    canvas.clip()
    canvas.drawLinearGradient(gradient, start: from, end: to,
                              options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    canvas.restoreGState()
}

func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

extension CGMutablePath {
    func curve(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ x: CGFloat, _ y: CGFloat) {
        addCurve(to: point(x, y), control1: point(a, b), control2: point(c, d))
    }
}

// Match the rounded footprint and transparent margins of a macOS app icon.
let tile = CGMutablePath()
tile.move(to: point(370, 100))
tile.addLine(to: point(654, 100))
tile.curve(858, 100, 924, 166, 924, 370)
tile.addLine(to: point(924, 654))
tile.curve(924, 858, 858, 924, 654, 924)
tile.addLine(to: point(370, 924))
tile.curve(166, 924, 100, 858, 100, 654)
tile.addLine(to: point(100, 370))
tile.curve(100, 166, 166, 100, 370, 100)
tile.closeSubpath()
canvas.saveGState()
canvas.setShadow(offset: CGSize(width: 0, height: -12), blur: 22, color: color(0x040520, 0.36))
canvas.setFillColor(color(0x11152C))
canvas.addPath(tile)
canvas.fillPath()
canvas.restoreGState()

fill(tile, [color(0x44478E), color(0x1A2150), color(0x0B112A)],
     from: point(332, 95), to: point(623, 916))
canvas.addPath(tile)
canvas.clip()
let glow = CGGradient(colorsSpace: space,
                      colors: [color(0x0DBED4, 0.25), color(0x0DBED4, 0)] as CFArray, locations: nil)!
canvas.drawRadialGradient(glow, startCenter: point(875, 249), startRadius: 0,
                          endCenter: point(875, 249), endRadius: 507, options: [])
canvas.setStrokeColor(color(0xEDF1FF, 0.24))
canvas.setLineWidth(7)
canvas.addPath(tile)
canvas.strokePath()

// Folded ribbons. The darker downhill segments run behind the windward faces.
let left = CGMutablePath()
left.move(to: point(175, 370))
left.curve(272, 331, 316, 379, 349, 477)
left.curve(378, 562, 399, 616, 450, 597)
left.curve(413, 683, 353, 696, 310, 668)
left.curve(296, 649, 286, 625, 278, 595)
left.curve(244, 468, 232, 398, 175, 370)
fill(left, [color(0x7BFFF1), color(0x27CACF), color(0x11679C)],
     from: point(222, 345), to: point(367, 681))

let right = CGMutablePath()
right.move(to: point(473, 444))
right.curve(512, 350, 575, 352, 604, 445)
right.curve(641, 560, 644, 601, 700, 568)
right.curve(651, 668, 601, 686, 552, 674)
right.curve(540, 660, 530, 640, 524, 621)
right.curve(502, 552, 504, 482, 473, 444)
fill(right, [color(0x1789AE), color(0x22CCD3), color(0x086A9A)],
     from: point(511, 382), to: point(598, 685))

let crest = CGMutablePath()
crest.move(to: point(310, 668))
crest.curve(372, 714, 403, 594, 442, 475)
crest.curve(474, 379, 534, 331, 584, 402)
crest.curve(546, 387, 523, 481, 493, 571)
crest.curve(451, 697, 369, 747, 310, 668)
fill(crest, [color(0xD5FFF5), color(0x47F5E3), color(0x19D1ED)],
     from: point(540, 374), to: point(376, 709))

let gust = CGMutablePath()
gust.move(to: point(552, 674))
gust.curve(613, 700, 644, 580, 680, 469)
gust.curve(723, 335, 770, 303, 863, 293)
gust.curve(805, 335, 788, 423, 757, 514)
gust.curve(708, 661, 619, 755, 552, 674)
fill(gust, [color(0xE0FFF7), color(0x65FFDF), color(0x18C8EA)],
     from: point(822, 296), to: point(610, 722))

let image = NSBitmapImageRep(cgImage: canvas.makeImage()!)
let png = image.representation(using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)
