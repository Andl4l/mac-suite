import Cocoa

let args = CommandLine.arguments
guard args.count >= 3 else {
    fputs("Usage: swift make_icon.swift <style:dropshelf|snapocr> <out_png>\n", stderr)
    exit(1)
}
let style = args[1]
let outPath = args[2]
let size = 1024

let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
guard let ctx = NSGraphicsContext.current?.cgContext else { exit(1) }

let rect = CGRect(x: 48, y: 48, width: size - 96, height: size - 96)
let bgPath = CGPath(roundedRect: rect, cornerWidth: 210, cornerHeight: 210, transform: nil)
ctx.addPath(bgPath)
ctx.clip()

let colors: [CGColor]
if style == "dropshelf" {
    colors = [
        NSColor(srgbRed: 0.08, green: 0.12, blue: 0.22, alpha: 1).cgColor,
        NSColor(srgbRed: 0.06, green: 0.07, blue: 0.12, alpha: 1).cgColor,
    ]
} else {
    colors = [
        NSColor(srgbRed: 0.13, green: 0.10, blue: 0.22, alpha: 1).cgColor,
        NSColor(srgbRed: 0.07, green: 0.07, blue: 0.11, alpha: 1).cgColor,
    ]
}
let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: size), end: CGPoint(x: size, y: 0), options: [])

// Subtle inner border
ctx.resetClip()
ctx.addPath(bgPath)
ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.14).cgColor)
ctx.setLineWidth(14)
ctx.strokePath()

if style == "dropshelf" {
    // Blue-cyan tray shelf + downward arrow
    ctx.setStrokeColor(NSColor(srgbRed: 0.22, green: 0.74, blue: 0.97, alpha: 1).cgColor)
    ctx.setLineWidth(68)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    // Tray U-shape
    ctx.move(to: CGPoint(x: 240, y: 420))
    ctx.addLine(to: CGPoint(x: 240, y: 310))
    ctx.addArc(tangent1End: CGPoint(x: 240, y: 260), tangent2End: CGPoint(x: 300, y: 260), radius: 50)
    ctx.addLine(to: CGPoint(x: 724, y: 260))
    ctx.addArc(tangent1End: CGPoint(x: 784, y: 260), tangent2End: CGPoint(x: 784, y: 320), radius: 50)
    ctx.addLine(to: CGPoint(x: 784, y: 420))
    ctx.strokePath()

    // White arrow pointing into tray
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setLineWidth(64)
    ctx.move(to: CGPoint(x: 512, y: 740))
    ctx.addLine(to: CGPoint(x: 512, y: 430))
    ctx.strokePath()
    ctx.move(to: CGPoint(x: 365, y: 560))
    ctx.addLine(to: CGPoint(x: 512, y: 412))
    ctx.addLine(to: CGPoint(x: 659, y: 560))
    ctx.strokePath()
} else {
    // Violet viewfinder corners + scan text lines
    ctx.setStrokeColor(NSColor(srgbRed: 0.65, green: 0.55, blue: 0.98, alpha: 1).cgColor)
    ctx.setLineWidth(58)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    let corners: [[CGPoint]] = [
        [CGPoint(x: 260, y: 650), CGPoint(x: 260, y: 764), CGPoint(x: 374, y: 764)],
        [CGPoint(x: 650, y: 764), CGPoint(x: 764, y: 764), CGPoint(x: 764, y: 650)],
        [CGPoint(x: 764, y: 374), CGPoint(x: 764, y: 260), CGPoint(x: 650, y: 260)],
        [CGPoint(x: 374, y: 260), CGPoint(x: 260, y: 260), CGPoint(x: 260, y: 374)],
    ]
    for pts in corners {
        ctx.move(to: pts[0])
        ctx.addLine(to: pts[1])
        ctx.addLine(to: pts[2])
        ctx.strokePath()
    }

    // Crisp white OCR text lines
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setLineWidth(52)
    ctx.move(to: CGPoint(x: 360, y: 585))
    ctx.addLine(to: CGPoint(x: 664, y: 585))
    ctx.strokePath()
    ctx.move(to: CGPoint(x: 360, y: 495))
    ctx.addLine(to: CGPoint(x: 610, y: 495))
    ctx.strokePath()
    ctx.setStrokeColor(NSColor(srgbRed: 0.65, green: 0.55, blue: 0.98, alpha: 1).cgColor)
    ctx.move(to: CGPoint(x: 360, y: 405))
    ctx.addLine(to: CGPoint(x: 520, y: 405))
    ctx.strokePath()
}

img.unlockFocus()
guard let tiff = img.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: outPath))
print("ICON_OK:", outPath)
