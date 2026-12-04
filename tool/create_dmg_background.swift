import AppKit
import Foundation

private let canvas = CGSize(width: 720, height: 460)

private func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> NSColor {
  NSColor(calibratedRed: red / 255, green: green / 255, blue: blue / 255, alpha: 1)
}

private func drawCenteredText(_ text: String, top: CGFloat, font: NSFont, color: NSColor) {
  let attributes: [NSAttributedString.Key: Any] = [
    .font: font,
    .foregroundColor: color,
  ]
  let size = text.size(withAttributes: attributes)
  text.draw(
    at: NSPoint(x: (canvas.width - size.width) / 2, y: canvas.height - top - size.height),
    withAttributes: attributes
  )
}

guard CommandLine.arguments.count == 2 else {
  fputs("Usage: swift create_dmg_background.swift <output.png>\n", stderr)
  exit(2)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let bitmap = NSBitmapImageRep(
  bitmapDataPlanes: nil,
  pixelsWide: Int(canvas.width),
  pixelsHigh: Int(canvas.height),
  bitsPerSample: 8,
  samplesPerPixel: 4,
  hasAlpha: true,
  isPlanar: false,
  colorSpaceName: .deviceRGB,
  bytesPerRow: 0,
  bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
let context = NSGraphicsContext(bitmapImageRep: bitmap)!
NSGraphicsContext.current = context
context.imageInterpolation = .high

color(250, 251, 253).setFill()
NSBezierPath(rect: NSRect(origin: .zero, size: canvas)).fill()

drawCenteredText(
  "Install RengarMusic",
  top: 58,
  font: .systemFont(ofSize: 23, weight: .semibold),
  color: color(36, 43, 54)
)
drawCenteredText(
  "Drag the app to Applications to install",
  top: 101,
  font: .systemFont(ofSize: 14, weight: .regular),
  color: color(104, 114, 129)
)

let arrow = NSBezierPath()
arrow.lineWidth = 4
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
arrow.move(to: NSPoint(x: 299, y: canvas.height - 260))
arrow.line(to: NSPoint(x: 421, y: canvas.height - 260))
arrow.move(to: NSPoint(x: 410, y: canvas.height - 248))
arrow.line(to: NSPoint(x: 423, y: canvas.height - 260))
arrow.line(to: NSPoint(x: 410, y: canvas.height - 272))
color(91, 133, 220).setStroke()
arrow.stroke()

NSGraphicsContext.restoreGraphicsState()

do {
  try FileManager.default.createDirectory(
    at: outputURL.deletingLastPathComponent(),
    withIntermediateDirectories: true
  )
  guard let data = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Unable to encode Finder background as PNG")
  }
  try data.write(to: outputURL)
} catch {
  fputs("Unable to write Finder background: \(error)\n", stderr)
  exit(1)
}
