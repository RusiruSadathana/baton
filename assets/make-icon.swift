#!/usr/bin/env swift
//
//  make-icon.swift
//  Draws Baton's app icon and writes Baton/Resources/AppIcon.icns.
//
//  The icon is generated rather than drawn by hand so it is reproducible from
//  the repository with nothing but the Command Line Tools:
//
//      swift assets/make-icon.swift
//
//  The mark is a conductor's baton on a diagonal, with three motion streaks
//  trailing it — the baton for the name, three streaks for the three fingers
//  and the swipe they make.
//

import AppKit
import CoreGraphics

let root = FileManager.default.currentDirectoryPath
let iconsetDir = "\(root)/build/Baton.iconset"
let outputICNS = "\(root)/Baton/Resources/AppIcon.icns"
let previewPNG = "\(root)/assets/icon-512.png"

// MARK: - Palette

struct RGB { let r, g, b: CGFloat }
let backgroundTop    = RGB(r: 0.482, g: 0.361, b: 0.976)   // indigo
let backgroundBottom = RGB(r: 0.208, g: 0.129, b: 0.502)   // deep violet
let batonLight       = RGB(r: 1.000, g: 0.988, b: 0.949)   // warm white
let batonShadow      = RGB(r: 0.882, g: 0.827, b: 0.706)   // aged wood highlight

func color(_ c: RGB, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: c.r, green: c.g, blue: c.b, alpha: a)
}

// MARK: - Drawing

func drawIcon(size: CGFloat, into ctx: CGContext) {
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // Apple's icon grid: the rounded square occupies ~824/1024 of the canvas.
    let inset = size * (100.0 / 1024.0)
    let box = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let radius = box.width * (185.0 / 824.0)
    let w = box.width

    // Background.
    let squircle = CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius,
                          transform: nil)
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()
    let space = CGColorSpaceCreateDeviceRGB()
    if let gradient = CGGradient(colorsSpace: space,
                                 colors: [color(backgroundTop), color(backgroundBottom)] as CFArray,
                                 locations: [0, 1]) {
        ctx.drawLinearGradient(gradient,
                               start: CGPoint(x: box.minX, y: box.maxY),
                               end: CGPoint(x: box.maxX, y: box.minY),
                               options: [])
    }

    // A soft highlight in the upper left, so the face is not flat.
    if let glow = CGGradient(colorsSpace: space,
                             colors: [color(RGB(r: 1, g: 1, b: 1), 0.20),
                                      color(RGB(r: 1, g: 1, b: 1), 0.0)] as CFArray,
                             locations: [0, 1]) {
        ctx.drawRadialGradient(glow,
                               startCenter: CGPoint(x: box.minX + w * 0.30, y: box.maxY - w * 0.22),
                               startRadius: 0,
                               endCenter: CGPoint(x: box.minX + w * 0.30, y: box.maxY - w * 0.22),
                               endRadius: w * 0.62,
                               options: [])
    }

    // The baton runs lower-left to upper-right: handle bulb at the grip end,
    // tapering to a point at the tip.
    let handle = CGPoint(x: box.minX + w * 0.30, y: box.minY + w * 0.28)
    let tip    = CGPoint(x: box.minX + w * 0.78, y: box.minY + w * 0.76)
    let dx = tip.x - handle.x, dy = tip.y - handle.y
    let length = (dx * dx + dy * dy).squareRoot()
    let dir = CGPoint(x: dx / length, y: dy / length)
    let perp = CGPoint(x: -dir.y, y: dir.x)
    let halfAtHandle = w * 0.037
    let halfAtTip    = w * 0.013

    // Motion streaks: three of them, for three fingers, trailing the baton on
    // its lower-right side and shortening as they fall behind.
    for index in 0..<3 {
        let offset = w * (0.105 + 0.072 * CGFloat(index))
        let start  = w * (0.10 + 0.075 * CGFloat(index))
        let run    = w * (0.42 - 0.085 * CGFloat(index))
        let from = CGPoint(x: handle.x + dir.x * start - perp.x * offset,
                           y: handle.y + dir.y * start - perp.y * offset)
        let to = CGPoint(x: from.x + dir.x * run, y: from.y + dir.y * run)
        ctx.setStrokeColor(color(RGB(r: 1, g: 1, b: 1), 0.44 - 0.095 * CGFloat(index)))
        ctx.setLineWidth(w * 0.036)
        ctx.setLineCap(.round)
        ctx.move(to: from)
        ctx.addLine(to: to)
        ctx.strokePath()
    }

    // Drop shadow under the baton so it lifts off the background.
    ctx.setShadow(offset: CGSize(width: 0, height: -w * 0.012),
                  blur: w * 0.035,
                  color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.35))

    let shaft = CGMutablePath()
    shaft.move(to: CGPoint(x: handle.x + perp.x * halfAtHandle, y: handle.y + perp.y * halfAtHandle))
    shaft.addLine(to: CGPoint(x: tip.x + perp.x * halfAtTip, y: tip.y + perp.y * halfAtTip))
    shaft.addArc(tangent1End: tip, tangent2End: CGPoint(x: tip.x - perp.x * halfAtTip,
                                                        y: tip.y - perp.y * halfAtTip),
                 radius: halfAtTip)
    shaft.addLine(to: CGPoint(x: handle.x - perp.x * halfAtHandle, y: handle.y - perp.y * halfAtHandle))
    shaft.closeSubpath()

    ctx.addPath(shaft)
    ctx.setFillColor(color(batonLight))
    ctx.fillPath()

    // Grip bulb.
    let bulbRadius = w * 0.066
    let bulbCenter = CGPoint(x: handle.x - dir.x * bulbRadius * 0.45,
                             y: handle.y - dir.y * bulbRadius * 0.45)
    ctx.addEllipse(in: CGRect(x: bulbCenter.x - bulbRadius, y: bulbCenter.y - bulbRadius,
                              width: bulbRadius * 2, height: bulbRadius * 2))
    ctx.setFillColor(color(batonLight))
    ctx.fillPath()

    ctx.setShadow(offset: .zero, blur: 0, color: nil)

    // A thin warm edge along the underside of the shaft gives it volume.
    ctx.setStrokeColor(color(batonShadow, 0.85))
    ctx.setLineWidth(max(size * 0.004, w * 0.006))
    ctx.setLineCap(.round)
    ctx.move(to: CGPoint(x: handle.x - perp.x * halfAtHandle * 0.55,
                         y: handle.y - perp.y * halfAtHandle * 0.55))
    ctx.addLine(to: CGPoint(x: tip.x - perp.x * halfAtTip * 0.55,
                            y: tip.y - perp.y * halfAtTip * 0.55))
    ctx.strokePath()

    ctx.restoreGState()
}

func renderPNG(size: Int, to path: String) {
    let space = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: nil, width: size, height: size,
                              bitsPerComponent: 8, bytesPerRow: 0, space: space,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        fatalError("could not create a bitmap context")
    }
    drawIcon(size: CGFloat(size), into: ctx)
    guard let image = ctx.makeImage() else { fatalError("could not render") }
    let rep = NSBitmapImageRep(cgImage: image)
    rep.size = NSSize(width: size, height: size)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        fatalError("could not encode PNG")
    }
    try! data.write(to: URL(fileURLWithPath: path))
}

// MARK: - Emit

let fm = FileManager.default
try? fm.removeItem(atPath: iconsetDir)
try! fm.createDirectory(atPath: iconsetDir, withIntermediateDirectories: true)
try! fm.createDirectory(atPath: "\(root)/Baton/Resources", withIntermediateDirectories: true)

let variants: [(name: String, pixels: Int)] = [
    ("icon_16x16",       16), ("icon_16x16@2x",     32),
    ("icon_32x32",       32), ("icon_32x32@2x",     64),
    ("icon_128x128",    128), ("icon_128x128@2x",  256),
    ("icon_256x256",    256), ("icon_256x256@2x",  512),
    ("icon_512x512",    512), ("icon_512x512@2x", 1024),
]
for variant in variants {
    renderPNG(size: variant.pixels, to: "\(iconsetDir)/\(variant.name).png")
}
renderPNG(size: 512, to: previewPNG)

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconsetDir, "-o", outputICNS]
try! iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { exit(iconutil.terminationStatus) }

try? fm.removeItem(atPath: iconsetDir)
print("wrote \(outputICNS) and \(previewPNG)")
