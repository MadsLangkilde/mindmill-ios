import Foundation
import CoreGraphics

// Converts the 24x24 stroked icon SVGs into SF Symbol templates (Regular in small, medium and large): strokes are
// outlined with CoreGraphics, layers unioned; duotone paths become the hierarchical secondary layer.

let args = CommandLine.arguments
let src = URL(fileURLWithPath: args[1])
let out = URL(fileURLWithPath: args[2])
let scale: CGFloat = CGFloat(Double(args.count > 3 ? args[3] : "6.2")!)
let capMid: CGFloat = -70.459 / 2

struct Item { var d: String; var attrs: [String: String] }

func attrs(_ tag: String) -> [String: String] {
    var out: [String: String] = [:]
    let re = try! NSRegularExpression(pattern: #"([a-z\-]+)="([^"]*)""#)
    for m in re.matches(in: tag, range: NSRange(tag.startIndex..., in: tag)) {
        out[String(tag[Range(m.range(at: 1), in: tag)!])] = String(tag[Range(m.range(at: 2), in: tag)!])
    }
    return out
}

func tokens(_ d: String) -> [String] {
    var out: [String] = []
    var cur = ""
    for ch in d {
        if ch.isLetter && ch != "e" {
            if !cur.isEmpty { out.append(cur); cur = "" }
            out.append(String(ch))
        } else if ch == " " || ch == "," {
            if !cur.isEmpty { out.append(cur); cur = "" }
        } else if ch == "-" && !cur.isEmpty && !cur.hasSuffix("e") {
            out.append(cur); cur = "-"
        } else {
            cur.append(ch)
        }
    }
    if !cur.isEmpty { out.append(cur) }
    return out
}

func arc(_ p: CGMutablePath, from p0: CGPoint, rx rx0: CGFloat, ry ry0: CGFloat, phi deg: CGFloat, large: Bool, sweep: Bool, to p1: CGPoint) {
    var rx = abs(rx0), ry = abs(ry0)
    if rx == 0 || ry == 0 || p0 == p1 { p.addLine(to: p1); return }
    let phi = deg * .pi / 180
    let c = cos(phi), s = sin(phi)
    let dx = (p0.x - p1.x) / 2, dy = (p0.y - p1.y) / 2
    let x1 = c * dx + s * dy, y1 = -s * dx + c * dy
    let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
    if lambda > 1 { rx *= sqrt(lambda); ry *= sqrt(lambda) }
    let num = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
    let den = rx * rx * y1 * y1 + ry * ry * x1 * x1
    var k = sqrt(max(0, num / den))
    if large == sweep { k = -k }
    let cx1 = k * rx * y1 / ry, cy1 = -k * ry * x1 / rx
    let cx = c * cx1 - s * cy1 + (p0.x + p1.x) / 2
    let cy = s * cx1 + c * cy1 + (p0.y + p1.y) / 2
    func ang(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
        let a = atan2(ux * vy - uy * vx, ux * vx + uy * vy)
        return a
    }
    let t1 = ang(1, 0, (x1 - cx1) / rx, (y1 - cy1) / ry)
    var dt = ang((x1 - cx1) / rx, (y1 - cy1) / ry, (-x1 - cx1) / rx, (-y1 - cy1) / ry)
    if !sweep && dt > 0 { dt -= 2 * .pi }
    if sweep && dt < 0 { dt += 2 * .pi }
    let t = CGAffineTransform(translationX: cx, y: cy).rotated(by: phi).scaledBy(x: rx, y: ry)
    p.addRelativeArc(center: .zero, radius: 1, startAngle: t1, delta: dt, transform: t)
}

func path(_ d: String) -> CGPath {
    let t = tokens(d)
    var i = 0
    let p = CGMutablePath()
    var cmd = ""
    var start = CGPoint.zero
    func num() -> CGFloat { defer { i += 1 }; return CGFloat(Double(t[i])!) }
    while i < t.count {
        if t[i].first!.isLetter { cmd = t[i]; i += 1 }
        switch cmd {
        case "M":
            let pt = CGPoint(x: num(), y: num()); p.move(to: pt); start = pt; cmd = "L"
        case "L":
            p.addLine(to: CGPoint(x: num(), y: num()))
        case "C":
            let a = CGPoint(x: num(), y: num()), b = CGPoint(x: num(), y: num()), e = CGPoint(x: num(), y: num())
            p.addCurve(to: e, control1: a, control2: b)
        case "Q":
            let a = CGPoint(x: num(), y: num()), e = CGPoint(x: num(), y: num())
            p.addQuadCurve(to: e, control: a)
        case "A":
            let rx = num(), ry = num(), phi = num(), la = num() != 0, sw = num() != 0
            let e = CGPoint(x: num(), y: num())
            arc(p, from: p.currentPoint, rx: rx, ry: ry, phi: phi, large: la, sweep: sw, to: e)
        case "Z":
            p.closeSubpath(); _ = start
        default:
            fatalError("unknown \(cmd)")
        }
    }
    return p
}

/// Small and large symbol scales against medium, as the system's own symbols draw them.
let scales: [(id: String, k: CGFloat, baseline: Int)] = [("S", 0.783, 696), ("M", 1, 1126), ("L", 1.29, 1556)]

func svgD(_ p: CGPath, _ k: CGFloat) -> String {
    var s = ""
    func f(_ v: CGFloat) -> String { String(format: "%.3f", Double(v)).replacingOccurrences(of: ".000", with: "") }
    func pt(_ q: CGPoint) -> String {
        let x = q.x * scale * k, y = (q.y - 12) * scale * k + capMid
        return "\(f(x)) \(f(y))"
    }
    p.applyWithBlock { e in
        let el = e.pointee
        switch el.type {
        case .moveToPoint: s += "M" + pt(el.points[0])
        case .addLineToPoint: s += "L" + pt(el.points[0])
        case .addQuadCurveToPoint: s += "Q" + pt(el.points[0]) + " " + pt(el.points[1])
        case .addCurveToPoint: s += "C" + pt(el.points[0]) + " " + pt(el.points[1]) + " " + pt(el.points[2])
        case .closeSubpath: s += "Z"
        @unknown default: break
        }
    }
    return s
}

let template = """
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">
<svg version="1.1" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="3300" height="2200">
 <!--glyph: "", point size: 100.0, font version: "", template writer version: "138.0.0"-->
 <style>.SFSymbolsPreviewWireframe {fill:none;opacity:1.0;stroke:black;stroke-width:0.5}
</style>
 <g id="Notes">
  <rect height="2200" id="artboard" style="fill:white;opacity:1" width="3300" x="0" y="0"/>
  <line style="fill:none;stroke:black;opacity:1;stroke-width:0.5;" x1="263" x2="3036" y1="292" y2="292"/>
  <text style="stroke:none;fill:black;font-family:sans-serif;font-size:13;font-weight:bold;" transform="matrix(1 0 0 1 263 322)">Weight/Scale Variations</text>
  <text id="template-version" style="stroke:none;fill:black;font-family:sans-serif;font-size:13;" transform="matrix(1 0 0 1 3036 1933)">Template v.3.0</text>
 </g>
 <g id="Guides">
  <line id="Baseline-S" style="fill:none;stroke:#27AAE1;opacity:1;stroke-width:0.5;" x1="263" x2="3036" y1="696" y2="696"/>
  <line id="Capline-S" style="fill:none;stroke:#27AAE1;opacity:1;stroke-width:0.5;" x1="263" x2="3036" y1="625.541" y2="625.541"/>
  <line id="Baseline-M" style="fill:none;stroke:#27AAE1;opacity:1;stroke-width:0.5;" x1="263" x2="3036" y1="1126" y2="1126"/>
  <line id="Capline-M" style="fill:none;stroke:#27AAE1;opacity:1;stroke-width:0.5;" x1="263" x2="3036" y1="1055.54" y2="1055.54"/>
  <line id="Baseline-L" style="fill:none;stroke:#27AAE1;opacity:1;stroke-width:0.5;" x1="263" x2="3036" y1="1556" y2="1556"/>
  <line id="Capline-L" style="fill:none;stroke:#27AAE1;opacity:1;stroke-width:0.5;" x1="263" x2="3036" y1="1485.54" y2="1485.54"/>
MARGINS </g>
 <g id="Symbols">
GROUPS </g>
</svg>
"""

let fm = FileManager.default
try? fm.createDirectory(at: out, withIntermediateDirectories: true)
try! #"{"info":{"author":"xcode","version":1},"properties":{"provides-namespace":true}}"#.write(to: out.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
let files = try! fm.contentsOfDirectory(atPath: src.path).filter { $0.hasSuffix(".svg") }.sorted()
let pathRe = try! NSRegularExpression(pattern: #"<path[^>]*/>"#)
for file in files {
    let name = String(file.dropLast(4))
    let text = try! String(contentsOf: src.appendingPathComponent(file), encoding: .utf8)
    var primary: CGPath? = nil
    var secondary: CGPath? = nil
    for m in pathRe.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
        let a = attrs(String(text[Range(m.range, in: text)!]))
        var p = path(a["d"]!)
        if a["stroke"] != nil {
            let w = CGFloat(Double(a["stroke-width"] ?? "1.75")!)
            p = p.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 10).normalized(using: .winding)
        } else {
            p = p.normalized(using: a["fill-rule"] == "evenodd" ? .evenOdd : .winding)
        }
        if a["opacity"] != nil {
            secondary = secondary.map { $0.union(p, using: .winding) } ?? p
        } else {
            primary = primary.map { $0.union(p, using: .winding) } ?? p
        }
    }
    var margins = ""
    var groups = ""
    let left: CGFloat = 1300
    for (id, k, baseline) in scales {
        let right = left + 24 * scale * k
        margins += "  <line id=\"left-margin-Regular-\(id)\" style=\"fill:none;stroke:#00AEEF;stroke-width:0.5;opacity:1.0;\" x1=\"\(String(format: "%.2f", Double(left)))\" x2=\"\(String(format: "%.2f", Double(left)))\" y1=\"\(baseline - 96)\" y2=\"\(baseline + 24)\"/>\n"
        margins += "  <line id=\"right-margin-Regular-\(id)\" style=\"fill:none;stroke:#00AEEF;stroke-width:0.5;opacity:1.0;\" x1=\"\(String(format: "%.2f", Double(right)))\" x2=\"\(String(format: "%.2f", Double(right)))\" y1=\"\(baseline - 96)\" y2=\"\(baseline + 24)\"/>\n"
        groups += "  <g id=\"Regular-\(id)\" transform=\"matrix(1 0 0 1 \(String(format: "%.2f", Double(left))) \(baseline))\">\n"
        if let sec = secondary {
            let cut = primary.map { sec.subtracting($0, using: .winding) } ?? sec
            groups += "   <path class=\"hierarchical-0:secondary monochrome-0 multicolor-0:tintColor\" d=\"\(svgD(cut, k))\"/>\n"
        }
        if let p = primary {
            let idx = secondary == nil ? 0 : 1
            groups += "   <path class=\"hierarchical-\(idx):primary monochrome-\(idx) multicolor-\(idx):tintColor\" d=\"\(svgD(p, k))\"/>\n"
        }
        groups += "  </g>\n"
    }
    let svg = template.replacingOccurrences(of: "MARGINS", with: margins).replacingOccurrences(of: "GROUPS", with: groups)
    let dir = out.appendingPathComponent("\(name).symbolset")
    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    try! svg.write(to: dir.appendingPathComponent("\(name).svg"), atomically: true, encoding: .utf8)
    let contents = #"{"info":{"author":"xcode","version":1},"symbols":[{"filename":"\#(name).svg","idiom":"universal"}]}"#
    try! contents.write(to: dir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
}
print("wrote \(files.count) symbols")
