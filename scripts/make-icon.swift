// Draws Resources/AppIcon.png: three thick pane outlines, one tall on the left
// with the teal accent and a prompt, two stacked on the right. Colors are the One Dark
// tokens from the Visor design system.
// Run: swift scripts/make-icon.swift Resources/AppIcon.png

import AppKit

let size = 1024.0
let output = CommandLine.arguments.dropFirst().first ?? "Resources/AppIcon.png"

// One Dark tokens.
let bg = 0x1b1f24 as UInt32
let panel = 0x282c34 as UInt32
let panelDark = 0x23272e as UInt32
let border = 0x3a404a as UInt32
let borderStrong = 0x4c515b as UInt32

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
  CGColor(
    srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
    blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(
  data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0, space: space,
  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

// Flip so y grows downward, like the screenshot it's based on.
context.translateBy(x: 0, y: size)
context.scaleBy(x: 1, y: -1)

func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
  CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func fill(_ path: CGPath, _ fill: CGColor) {
  context.addPath(path)
  context.setFillColor(fill)
  context.fillPath()
}

func stroke(_ path: CGPath, _ stroke: CGColor, _ width: CGFloat) {
  context.addPath(path)
  context.setStrokeColor(stroke)
  context.setLineWidth(width)
  context.strokePath()
}

// The macOS icon grid puts the 824 pt body inside a 1024 pt canvas.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = rounded(body, 185)

context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.45))
fill(bodyPath, color(bg))
context.restoreGState()
stroke(rounded(body.insetBy(dx: 2, dy: 2), 183), color(border), 4)

// Panes: one tall on the left, two stacked on the right.
let inset = 92.0
let gap = 40.0
let area = body.insetBy(dx: inset, dy: inset)
let half = (area.width - gap) / 2
let left = CGRect(x: area.minX, y: area.minY, width: half, height: area.height)
let topRight = CGRect(x: left.maxX + gap, y: area.minY, width: half, height: half)
let bottomRight = CGRect(x: left.maxX + gap, y: topRight.maxY + gap, width: half, height: half)
let accent = color(0x4ec9b0)

for pane in [topRight, bottomRight] {
  let path = rounded(pane, 44)
  fill(path, color(panelDark))
  stroke(path, color(borderStrong), 22)
}

let active = rounded(left, 44)
fill(active, color(panel))
stroke(active, accent, 28)

// The prompt chevron in the active pane.
let x = left.minX + 70
let y = left.minY + 150
context.setStrokeColor(accent)
context.setLineWidth(34)
context.setLineCap(.round)
context.setLineJoin(.round)
context.move(to: CGPoint(x: x, y: y - 56))
context.addLine(to: CGPoint(x: x + 56, y: y))
context.addLine(to: CGPoint(x: x, y: y + 56))
context.strokePath()

let image = context.makeImage()!
let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: output))
print("Wrote \(output)")
