// Draws the app icon: a lighthouse in front of the light that falls from the notch. `scripts/make-icon.sh` runs it.
// Usage: app-icon <folder>; writes Notchbeacon-Symbol.png and Notchbeacon-Symbol-klein.png, 1024 pixels each.
import AppKit
import SwiftUI

func rgb(_ h: UInt32) -> Color { Color(red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255) }
/// The same "chance" on every run, so that the icon does not change by itself.
func noise(_ a: Int, _ b: Int) -> Double { let x = sin(Double(a) * 12.9898 + Double(b) * 78.233) * 43758.5453; return x - x.rounded(.down) }
func tone(_ c: [Color], _ at: Double) -> Color {
    let x = min(1, max(0, at)) * Double(c.count - 1), k = min(Int(x), c.count - 2)
    let a = NSColor(c[k]).usingColorSpace(.sRGB)!, b = NSColor(c[k + 1]).usingColorSpace(.sRGB)!
    return Color(nsColor: a.blended(withFraction: x - Double(k), of: b)!)
}

/// The colours of the light at the notch: writing, reading, running, web.
let aurora = [rgb(0x2EE07A), rgb(0x3FA0FF), rgb(0x8C66FF), rgb(0xFF5CB3)]
let ink = rgb(0x060919), lamp = rgb(0xFFCB66), hot = rgb(0xFFF4D6)
/// The tile of a macOS icon on its canvas of 1024 points.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = RoundedRectangle(cornerRadius: 185, style: .continuous).path(in: tile)

/// The notch hanging from the upper edge of the tile, as a line one can walk along (like `NotchEdge` in the app).
struct Notch {
    var w: CGFloat, h: CGFloat, r: CGFloat
    var left: CGFloat { 512 - w / 2 }
    var side: CGFloat { h - r }
    var arc: CGFloat { r * .pi / 2 }
    var flat: CGFloat { w - 2 * r }
    var length: CGFloat { 2 * side + 2 * arc + flat }

    /// Point and outward direction at `s`.
    func at(_ s: CGFloat) -> (p: CGPoint, n: CGVector) {
        let right = left + w, bottom = tile.minY + h
        if s <= side { return (CGPoint(x: left, y: tile.minY + s), CGVector(dx: -1, dy: 0)) }
        if s <= side + arc {
            let a = (s - side) / r, n = CGVector(dx: -cos(a), dy: sin(a))
            return (CGPoint(x: left + r + n.dx * r, y: bottom - r + n.dy * r), n)
        }
        if s <= side + arc + flat { return (CGPoint(x: left + r + s - side - arc, y: bottom), CGVector(dx: 0, dy: 1)) }
        if s <= side + 2 * arc + flat {
            let a = (s - side - arc - flat) / r, n = CGVector(dx: sin(a), dy: cos(a))
            return (CGPoint(x: right - r + n.dx * r, y: bottom - r + n.dy * r), n)
        }
        return (CGPoint(x: right, y: bottom - r - (s - side - 2 * arc - flat)), CGVector(dx: 1, dy: 0))
    }
    /// 0 on the sides, 1 at the bottom, soft in the corners.
    func bottom(_ s: CGFloat) -> CGFloat { let x = min(1, max(0, min(s - side, length - side - s) / arc)); return x * x * (3 - 2 * x) }
    /// The place after a part (0…1) of the way, measured `d` further out: the corners get as many rays as their fan needs.
    func place(_ way: CGFloat, _ d: CGFloat) -> CGFloat {
        let open = 1 + d / r, parts = [(side, 1), (arc, open), (flat, 1), (arc, open), (side, 1)]
        var rest = way * parts.reduce(0) { $0 + $1.0 * $1.1 }, s: CGFloat = 0
        for (long, k) in parts {
            if rest <= long * k { return s + rest / k }
            rest -= long * k; s += long
        }
        return length
    }
    /// The outline moved outwards by `d`, open towards the top.
    func path(_ d: CGFloat = 0) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: left - d, y: tile.minY - 60))
        for i in 0...400 { let e = at(length * CGFloat(i) / 400); p.addLine(to: CGPoint(x: e.p.x + e.n.dx * d, y: e.p.y + e.n.dy * d)) }
        p.addLine(to: CGPoint(x: left + w + d, y: tile.minY - 60)); p.closeSubpath()
        return p
    }
}

/// Light standing upright on the notch at every place, as in the app.
func light(_ g: GraphicsContext, _ e: Notch, down: CGFloat, side: CGFloat, power: Double, rays: Double) {
    let n = 64, step = 1 / CGFloat(n), out = down * 0.6
    func reach(_ s: CGFloat, _ way: CGFloat) -> CGFloat {
        (side + (down - side) * e.bottom(s)) * CGFloat(0.9 + 0.06 * cos(Double(way * 2 - 1) * 5) + 0.03 * sin(Double(way) * 23))
    }
    func fading(_ c: Color, _ k: Double) -> Gradient {
        let stops = [(tone([c, .white], 0.45), 1.0, 0.0), (tone([c, .white], 0.08), 0.92, 0.2), (c, 0.66, 0.5), (c, 0.3, 0.78), (c, 0, 1)]
        return Gradient(stops: stops.map { .init(color: $0.0.opacity(min(1, $0.1 * k)), location: $0.2) })
    }
    func veil(_ c: GraphicsContext, _ a: CGFloat, _ b: CGFloat, _ long: CGFloat, _ light: Gradient) {
        let way = (a + b) / 2, s = e.place(way, out), h = reach(s, way) * long
        func point(_ w: CGFloat, _ d: CGFloat) -> CGPoint { let q = e.at(e.place(min(1, max(0, w)), out)); return CGPoint(x: q.p.x + q.n.dx * d, y: q.p.y + q.n.dy * d) }
        var p = Path()
        p.move(to: point(a, -20)); p.addLine(to: point(a, h)); p.addLine(to: point(b, h)); p.addLine(to: point(b, -20)); p.closeSubpath()
        c.fill(p, with: .linearGradient(light, startPoint: e.at(s).p, endPoint: point(way, h)))
    }
    var glow = g, soft = g
    glow.addFilter(.blur(radius: 20)); soft.addFilter(.blur(radius: 7))
    for i in 0..<n { let way = (CGFloat(i) + 0.5) * step; veil(glow, way - step * 0.55, way + step * 0.55, 1, fading(tone(aurora, Double(way)), power)) }
    guard rays > 0 else { return }
    for i in 0..<n {
        let way = (CGFloat(i) + 0.5) * step + CGFloat(noise(i, 21) - 0.5) * step, wide = step * (0.5 + 1.2 * CGFloat(noise(i, 23)))
        veil(soft, way - wide / 2, way + wide / 2, 0.6 + 0.4 * CGFloat(noise(i, 25)), fading(tone([tone(aurora, Double(way)), .white], 0.2), (0.2 + 0.8 * noise(i, 27)) * rays))
    }
}

/// `small`: for up to 64 pixels, with fewer and larger shapes; fine lines would only blur there.
func picture(_ g: GraphicsContext, small: Bool) {
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 0) -> Path { Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r) }
    func up(_ a: CGFloat, _ b: CGFloat) -> (CGPoint, CGPoint) { (CGPoint(x: 512, y: a), CGPoint(x: 512, y: b)) }
    let (above, below) = up(tile.minY, tile.maxY)

    // Night, light and notch.
    let e = small ? Notch(w: 430, h: 176, r: 62) : Notch(w: 380, h: 140, r: 52), line: CGFloat = small ? 14 : 7
    g.fill(Path(tile), with: .linearGradient(Gradient(colors: [rgb(0x0B1030), rgb(0x232A6E)]), startPoint: above, endPoint: below))
    light(g, e, down: small ? 700 : 690, side: 330, power: small ? 1 : 0.85, rays: small ? 0 : 0.5)
    g.fill(e.path(), with: .color(.black))
    g.stroke(e.path(line / 2), with: .linearGradient(Gradient(colors: aurora.map { tone([$0, .white], 0.55) }), startPoint: CGPoint(x: e.left, y: 0), endPoint: CGPoint(x: e.left + e.w, y: 0)), lineWidth: line)

    // The tower is measured from the middle and from the floor of the lamp room.
    let floor: CGFloat = small ? 604 : 548, glass = small ? CGSize(width: 150, height: 130) : CGSize(width: 92, height: 92)
    let middle = CGPoint(x: 512, y: floor - glass.height / 2)
    var glow = g
    glow.addFilter(.blur(radius: small ? 44 : 36))
    glow.fill(Path(ellipseIn: CGRect(x: middle.x - glass.width * 1.25, y: middle.y - glass.height * 1.15, width: glass.width * 2.5, height: glass.height * 2.3)), with: .color(lamp.opacity(0.7)))

    let top: CGFloat = small ? 78 : 56, foot: CGFloat = small ? 124 : 104
    var tower = Path()
    tower.move(to: CGPoint(x: 512 - top, y: floor + 10)); tower.addLine(to: CGPoint(x: 512 + top, y: floor + 10))
    tower.addQuadCurve(to: CGPoint(x: 512 + foot, y: 940), control: CGPoint(x: 512 + top + 8, y: 780)); tower.addLine(to: CGPoint(x: 512 - foot, y: 940))
    tower.addQuadCurve(to: CGPoint(x: 512 - top, y: floor + 10), control: CGPoint(x: 512 - top - 8, y: 780)); tower.closeSubpath()
    g.fill(tower, with: .color(ink))
    if !small {
        // The coloured light grazes both sides of the tower.
        var c = g
        c.clip(to: tower); c.addFilter(.blur(radius: 5))
        let graze = Gradient(stops: [.init(color: rgb(0x58B8FF).opacity(0.85), location: 0), .init(color: .clear, location: 0.3), .init(color: .clear, location: 0.7), .init(color: rgb(0xB08CFF).opacity(0.85), location: 1)])
        c.stroke(tower, with: .linearGradient(graze, startPoint: CGPoint(x: 512 - foot, y: 0), endPoint: CGPoint(x: 512 + foot, y: 0)), lineWidth: 12)
        for y: CGFloat in [642, 730] { g.fill(box(502, y, 20, 36, 10), with: .color(lamp.opacity(0.92))) }
        for i in -3...3 { g.fill(box(512 + CGFloat(i) * 25 - 2.5, floor - 30, 5, 32), with: .color(ink)) }
    }

    // Lamp, roof, railing and gallery.
    g.fill(box(512 - glass.width / 2, floor - glass.height, glass.width, glass.height, small ? 0 : 6),
           with: .radialGradient(Gradient(colors: [.white, hot, lamp]), center: middle, startRadius: 4, endRadius: glass.width * 0.72))
    let eave = glass.width / 2 + (small ? 28 : 18), under = floor - glass.height + 2, high: CGFloat = small ? 92 : 66
    var roof = Path()
    roof.move(to: CGPoint(x: 512 - eave, y: under))
    roof.addCurve(to: CGPoint(x: 512 + eave, y: under), control1: CGPoint(x: 512 - eave * 0.72, y: under - high * 1.3), control2: CGPoint(x: 512 + eave * 0.72, y: under - high * 1.3)); roof.closeSubpath()
    g.fill(roof, with: .color(ink))
    if !small {
        for x: CGFloat in [-23, 23] { g.fill(box(512 + x - 2.5, floor - glass.height, 5, glass.height), with: .color(ink.opacity(0.75))) }
        g.fill(Path(ellipseIn: CGRect(x: 501, y: under - high - 14, width: 22, height: 22)), with: .color(ink))
        g.fill(box(430, floor - 34, 164, 8, 4), with: .color(ink))
    }
    let deck: CGFloat = small ? 128 : 92
    g.fill(box(512 - deck, floor - 2, 2 * deck, small ? 44 : 26, small ? 12 : 9), with: .color(ink))

    // The rock it stands on, and the bright edge of the tile.
    let shore: CGFloat = small ? 860 : 872
    var rock = Path()
    rock.move(to: CGPoint(x: 90, y: shore)); rock.addCurve(to: CGPoint(x: 934, y: shore), control1: CGPoint(x: 360, y: shore - 77), control2: CGPoint(x: 664, y: shore - 77))
    rock.addLine(to: CGPoint(x: 934, y: 940)); rock.addLine(to: CGPoint(x: 90, y: 940)); rock.closeSubpath()
    g.fill(rock, with: .color(ink))
    g.stroke(RoundedRectangle(cornerRadius: 183, style: .continuous).path(in: tile.insetBy(dx: 2, dy: 2)),
             with: .linearGradient(Gradient(colors: [.white.opacity(0.28), .white.opacity(0.06), .white.opacity(0.14)]), startPoint: above, endPoint: below), lineWidth: 4)
}

struct Icon: View {
    var small: Bool
    var body: some View {
        Canvas { g, _ in
            var shadow = g
            shadow.addFilter(.shadow(color: .black.opacity(0.35), radius: 14, y: 10)); shadow.fill(shape, with: .color(.black))
            var c = g
            c.clip(to: shape); picture(c, small: small)
        }
        .frame(width: 1024, height: 1024)
    }
}

@main struct Main {
    @MainActor static func main() throws {
        guard CommandLine.arguments.count == 2 else { print("usage: app-icon <folder>"); exit(2) }
        for (small, name) in [(false, "Notchbeacon-Symbol.png"), (true, "Notchbeacon-Symbol-klein.png")] {
            guard let image = ImageRenderer(content: Icon(small: small)).cgImage,
                  let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { print("no picture: \(name)"); exit(1) }
            try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name))
        }
    }
}
