// Draws the app icon, "Sunrise", in iOS 18's three appearances:
//   swift tools/icon.swift Resources/Assets.xcassets/AppIcon.appiconset
// A honey disc (Ani's colour, her presence) rises over a horizon made of the
// data colours: food, money, body. The whole is centred optically.
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let S: CGFloat = 1024

func rgb(_ h: UInt32) -> CGColor {
    CGColor(red: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1)
}

struct Look {
    let ground, sun, food, money, body: CGColor
}

let light = Look(ground: rgb(0x22263A), sun: rgb(0xE2B35C), food: rgb(0x4FA86B), money: rgb(0x3F93A3), body: rgb(0x6B7FD7))
let dark = Look(ground: rgb(0x0E0F14), sun: rgb(0xEBC06E), food: rgb(0x5CBF7C), money: rgb(0x52AFC0), body: rgb(0x8A9AEB))
// Tinted: grey levels only; the system colours it.
let tinted = Look(ground: rgb(0x000000), sun: rgb(0xFFFFFF), food: rgb(0xBDBDBD), money: rgb(0x8C8C8C), body: rgb(0xBDBDBD))

func draw(_ name: String, _ look: Look) {
    let c = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.translateBy(x: 0, y: S); c.scaleBy(x: 1, y: -1) // top-left origin

    c.setFillColor(look.ground); c.fill(CGRect(x: 0, y: 0, width: S, height: S))

    // The sun: a disc of radius 250 cut at the horizon.
    let horizon: CGFloat = 602, r: CGFloat = 250
    c.saveGState()
    c.clip(to: CGRect(x: 0, y: 0, width: S, height: horizon))
    c.setFillColor(look.sun)
    c.fillEllipse(in: CGRect(x: 512 - r, y: horizon - r, width: 2 * r, height: 2 * r))
    c.restoreGState()

    // The horizon: one capsule, three colours, 34 below the sun.
    let line = CGRect(x: 200, y: horizon + 34, width: 624, height: 36)
    c.saveGState()
    c.addPath(CGPath(roundedRect: line, cornerWidth: 18, cornerHeight: 18, transform: nil))
    c.clip()
    for (from, to, color) in [(0.0, 0.32, look.food), (0.32, 0.6, look.money), (0.6, 1.0, look.body)] as [(CGFloat, CGFloat, CGColor)] {
        c.setFillColor(color)
        c.fill(CGRect(x: line.minX + line.width * from, y: line.minY, width: line.width * (to - from), height: line.height))
    }
    c.restoreGState()

    let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
}

draw("icon-light", light)
draw("icon-dark", dark)
draw("icon-tinted", tinted)
