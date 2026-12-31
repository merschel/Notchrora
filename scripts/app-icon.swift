// Draws the app icon: northern lights behind a gap in the mountains (a "notch"). `scripts/make-icon.sh` runs it.
// Usage: app-icon <folder>; writes Notchbeacon-Symbol.png and Notchbeacon-Symbol-klein.png, 1024 pixels each.
import AppKit
import SwiftUI

let side = 1024
/// The tile of a macOS icon on its canvas of 1024 points.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)

typealias Light = SIMD3<Double>
func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
/// The same "chance" on every run, so that the icon does not change by itself.
func chance(_ i: Int) -> Double { let x = sin(Double(i) * 127.1 + 11.7) * 43758.5453; return x - x.rounded(.down) }
func noise(_ x: Double) -> Double { let i = Int(x.rounded(.down)), f = x - Double(i), t = f * f * (3 - 2 * f); return chance(i) * (1 - t) + chance(i + 1) * t }
func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }

/// Colours of the light from its lower edge upwards.
let tones: [(at: Double, c: Light)] = [(0, [0.75, 1, 0.82]), (0.07, [0.20, 1.0, 0.52]), (0.28, [0.10, 0.80, 0.68]), (0.5, [0.18, 0.45, 1.0]), (0.75, [0.55, 0.28, 1.0]), (1, [1.0, 0.30, 0.68])]
func tone(_ u: Double) -> Light {
    for i in 1..<tones.count where u <= tones[i].at { let f = (u - tones[i - 1].at) / (tones[i].at - tones[i - 1].at); return tones[i - 1].c * (1 - f) + tones[i].c * f }
    return tones[tones.count - 1].c
}

/// A curtain of light: it stands on a lower edge given as a curve and fades upwards. Where the curve folds the light adds up, as in the sky.
struct Edge { var x, y, high, power, wide: Double }
func curtain(seed: Double, rays: Double, _ edge: (Double) -> Edge) -> CGImage {
    var sum = [Light](repeating: .zero, count: side * side)
    let count = 9000
    for i in 0..<count {
        let t = Double(i) / Double(count - 1), e = edge(t)
        let ray = 1 - rays + rays * 2 * pow(noise(t * 90 + seed), 1.6), long = e.high * (0.7 + 0.5 * noise(t * 60 + seed + 40))
        for y in max(0, Int(e.y - long))...min(side - 1, Int(e.y + 26)) {
            let up = e.y - Double(y), u = max(0, up / long)
            let a = up < 0 ? exp(-up * up / 140) : exp(-2.6 * u) * (1 - smooth(0.6, 1, u)), c = tone(u) * (a * ray * e.power)
            for x in max(0, Int(e.x - e.wide * 2))...min(side - 1, Int(e.x + e.wide * 2)) { let d = (Double(x) - e.x) / e.wide; sum[y * side + x] += c * exp(-d * d) }
        }
    }
    var bytes = [UInt8](repeating: 0, count: side * side * 4)
    for (i, v) in sum.enumerated() {
        let m = Light(1 - exp(-v.x), 1 - exp(-v.y), 1 - exp(-v.z))
        for c in 0..<3 { bytes[i * 4 + c] = UInt8(m[c] * 255) }
        bytes[i * 4 + 3] = UInt8(m.max() * 255)
    }
    return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: CGDataProvider(data: Data(bytes) as CFData)!,
                   decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
}

func shape(_ inset: CGFloat = 0) -> CGPath { RoundedRectangle(cornerRadius: 185 - inset, style: .continuous).path(in: tile.insetBy(dx: inset, dy: inset)).cgPath }
/// Straight lines through points, going on from where the path stands.
func line(_ p: CGMutablePath, _ points: [(CGFloat, CGFloat)]) { for q in points { p.isEmpty ? p.move(to: CGPoint(x: q.0, y: q.1)) : p.addLine(to: CGPoint(x: q.0, y: q.1)) } }

/// `small`: for up to 64 pixels, without stars, with two plain peaks, a wider gap and broader folds; fine lines would only blur there.
func picture(small: Bool) -> CGImage {
    let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: CGFloat(side)); c.scaleBy(x: 1, y: -1)
    c.addPath(shape()); c.clip()
    let night = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [rgb(small ? 0x070C2A : 0x050920), rgb(small ? 0x20468C : 0x1B3C78)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(night, start: CGPoint(x: 0, y: tile.minY), end: CGPoint(x: 0, y: tile.maxY), options: [])
    if !small {
        for i in 0..<40 {
            let r = 1.6 + 2.6 * chance(i * 3 + 3)
            c.setFillColor(rgb(0xFFFFFF, 0.25 + 0.5 * chance(i + 900)))
            c.fillEllipse(in: CGRect(x: 110 + 800 * chance(i * 3 + 1), y: 110 + 370 * chance(i * 3 + 2), width: 2 * r, height: 2 * r))
        }
    }
    let light = small ? curtain(seed: 8, rays: 0.3) { t in
        let x = 60 + 904 * t, mid = exp(-pow((x - 512) / 230, 2))
        return Edge(x: x + 60 * sin(t * 12 + 0.6), y: 560 + 190 * mid, high: 330 + 330 * mid, power: 0.012 + 0.03 * mid, wide: 16)
    } : curtain(seed: 21, rays: 0.55) { t in
        let x = 60 + 904 * t, mid = exp(-pow((x - 512) / 250, 2))
        return Edge(x: x + 46 * sin(t * 17), y: 560 + 150 * mid + 26 * sin(t * 9 + 1), high: 270 + 300 * mid, power: 0.012 + 0.042 * mid, wide: 7)
    }
    c.saveGState(); c.setBlendMode(.screen); c.translateBy(x: 0, y: CGFloat(side)); c.scaleBy(x: 1, y: -1)
    c.draw(light, in: CGRect(x: 0, y: 0, width: side, height: side)); c.restoreGState()

    // The range behind, then the one in front with the gap.
    let near = CGMutablePath()
    if small {
        line(near, [(60, 800), (268, 500), (372, 690)])
        near.addCurve(to: CGPoint(x: 512, y: 812), control1: CGPoint(x: 412, y: 770), control2: CGPoint(x: 448, y: 812))
        near.addCurve(to: CGPoint(x: 646, y: 672), control1: CGPoint(x: 576, y: 812), control2: CGPoint(x: 612, y: 760))
        line(near, [(762, 460), (980, 800), (980, 960), (60, 960)])
    } else {
        let far = CGMutablePath()
        line(far, [(80, 690), (150, 640), (215, 668), (290, 610), (360, 676), (430, 742), (505, 772), (585, 744), (650, 690), (735, 622), (800, 664), (880, 618), (950, 668), (950, 940), (80, 940)])
        far.closeSubpath(); c.setFillColor(rgb(0x0D1A48)); c.addPath(far); c.fillPath()
        line(near, [(80, 742), (138, 668), (172, 690), (246, 566), (278, 604), (300, 592), (352, 688), (372, 696)])
        near.addCurve(to: CGPoint(x: 512, y: 842), control1: CGPoint(x: 408, y: 790), control2: CGPoint(x: 448, y: 842))
        near.addCurve(to: CGPoint(x: 650, y: 672), control1: CGPoint(x: 578, y: 842), control2: CGPoint(x: 618, y: 780))
        line(near, [(676, 654), (742, 530), (766, 556), (790, 540), (858, 660), (884, 648), (950, 736), (950, 940), (80, 940)])
    }
    near.closeSubpath(); c.setFillColor(rgb(0x03061A)); c.addPath(near); c.fillPath()

    let edge: CGFloat = small ? 8 : 3
    c.addPath(shape(edge / 2)); c.setStrokeColor(rgb(0xFFFFFF, small ? 0.2 : 0.16)); c.setLineWidth(edge); c.strokePath()
    return c.makeImage()!
}

@main enum Icon {
    static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
        for (name, small) in [("Notchbeacon-Symbol", false), ("Notchbeacon-Symbol-klein", true)] {
            try NSBitmapImageRep(cgImage: picture(small: small)).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + ".png"))
        }
    }
}
