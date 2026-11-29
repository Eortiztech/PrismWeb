#!/usr/bin/env swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// =============================================================================
// PrismWeb Deterministic CoreGraphics Icon Generator
// Renders: Smoked-Obsidian Squircle + Triangular Crystal Prism +
//          White Incident Beam -> Cyan-to-Magenta Spectral Dispersion Fan
// Outputs: All 10 macOS .iconset PNGs, compiled AppIcon.icns, & preview PNG
// =============================================================================

struct CLIOptions {
    var outICNS = URL(fileURLWithPath: "build/AppIcon.icns")
    var previewPNG: URL? = URL(fileURLWithPath: "build/prism_icon_preview.png")
}

func parseArgs() -> CLIOptions {
    var opts = CLIOptions()
    let args = CommandLine.arguments
    var i = 1
    while i < args.count {
        switch args[i] {
        case "--out" where i + 1 < args.count:
            opts.outICNS = URL(fileURLWithPath: args[i + 1])
            i += 2
        case "--preview" where i + 1 < args.count:
            opts.previewPNG = URL(fileURLWithPath: args[i + 1])
            i += 2
        case "--no-preview":
            opts.previewPNG = nil
            i += 1
        default:
            i += 1
        }
    }
    return opts
}

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(
        colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
        components: [r, g, b, a]
    )!
}

/// Builds an Apple-style continuous-curvature squircle path inside `rect`.
func makeMacOSSquirclePath(in rect: CGRect) -> CGPath {
    let path = CGMutablePath()
    let cx = rect.midX
    let cy = rect.midY
    let rx = rect.width * 0.5
    let ry = rect.height * 0.5
    let n: CGFloat = 4.6 // Continuous superellipse curvature matching macOS Big Sur–Sequoia icons
    let steps = 360

    for step in 0...steps {
        let theta = (CGFloat(step) / CGFloat(steps)) * 2.0 * .pi
        let cosT = cos(theta)
        let sinT = sin(theta)
        let x = cx + rx * copysign(pow(abs(cosT), 2.0 / n), cosT)
        let y = cy + ry * copysign(pow(abs(sinT), 2.0 / n), sinT)
        if step == 0 {
            path.move(to: CGPoint(x: x, y: y))
        } else {
            path.addLine(to: CGPoint(x: x, y: y))
        }
    }
    path.closeSubpath()
    return path
}

func drawSpectralRay(
    in ctx: CGContext,
    p0: CGPoint,
    p1: CGPoint,
    p2: CGPoint,
    p3: CGPoint,
    startColor: CGColor,
    midColor: CGColor,
    endColor: CGColor
) {
    let ray = CGMutablePath()
    ray.move(to: p0)
    ray.addLine(to: p1)
    ray.addLine(to: p2)
    ray.addLine(to: p3)
    ray.closeSubpath()

    ctx.saveGState()
    ctx.addPath(ray)
    ctx.clip()

    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let gradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [startColor, midColor, endColor] as CFArray,
        locations: [0.0, 0.42, 1.0]
    )!
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: (p0.x + p3.x) * 0.5, y: (p0.y + p3.y) * 0.5),
        end: CGPoint(x: (p1.x + p2.x) * 0.5, y: (p1.y + p2.y) * 0.5),
        options: [.drawsAfterEndLocation]
    )
    ctx.restoreGState()
}

/// Renders the master 1024x1024 icon at any target pixel dimension.
func renderPrismIcon(pixelSize: Int) -> CGImage? {
    let s = CGFloat(pixelSize)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        return nil
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // Normalize coordinate space to 1024x1024 (origin at bottom-left in CoreGraphics)
    let scale = s / 1024.0
    ctx.scaleBy(x: scale, y: scale)
    ctx.clear(CGRect(x: 0, y: 0, width: 1024, height: 1024))

    // Apple HIG active icon canvas: 824x824 centered inside 1024x1024
    let squircleRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squirclePath = makeMacOSSquirclePath(in: squircleRect)

    // 1. Ambient Drop Shadow beneath Squircle
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 34, color: rgba(0, 0, 0, 0.65))
    ctx.addPath(squirclePath)
    ctx.setFillColor(rgba(0.03, 0.035, 0.05, 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Clip to Squircle & Paint Smoked-Obsidian Radial Field
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    let obsidianGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            rgba(0.11, 0.125, 0.165, 1.0), // Upper-center smoked slate obsidian
            rgba(0.055, 0.062, 0.085, 1.0),
            rgba(0.024, 0.027, 0.038, 1.0) // Deep edge obsidian
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawRadialGradient(
        obsidianGradient,
        startCenter: CGPoint(x: 512, y: 620),
        startRadius: 20,
        endCenter: CGPoint(x: 512, y: 512),
        endRadius: 560,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    // Subtle atmospheric cyan/magenta ambient scatter behind the prism
    let ambientCyan = CGGradient(
        colorsSpace: colorSpace,
        colors: [rgba(0.0, 0.96, 1.0, 0.14), rgba(0.0, 0.96, 1.0, 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        ambientCyan,
        startCenter: CGPoint(x: 700, y: 560),
        startRadius: 0,
        endCenter: CGPoint(x: 700, y: 560),
        endRadius: 290,
        options: []
    )

    let ambientMagenta = CGGradient(
        colorsSpace: colorSpace,
        colors: [rgba(1.0, 0.12, 0.54, 0.16), rgba(1.0, 0.12, 0.54, 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        ambientMagenta,
        startCenter: CGPoint(x: 710, y: 395),
        startRadius: 0,
        endCenter: CGPoint(x: 710, y: 395),
        endRadius: 300,
        options: []
    )

    // Key Prism Geometry (Equilateral-style optical triangle centered at x=492)
    let apex = CGPoint(x: 492, y: 748)
    let bottomLeft = CGPoint(x: 274, y: 316)
    let bottomRight = CGPoint(x: 710, y: 316)

    // 3. Incident Pure-White Light Beam (Entering Left Facet)
    // Left facet segment: bottomLeft(274,316) -> apex(492,748)
    // Entry point at t = 0.50: (383, 532)
    let entryCenter = CGPoint(x: 383, y: 532)
    let beamStart = CGPoint(x: 92, y: 432)

    ctx.saveGState()
    ctx.setBlendMode(.plusLighter)
    // Soft outer white beam bloom
    ctx.move(to: beamStart)
    ctx.addLine(to: entryCenter)
    ctx.setStrokeColor(rgba(0.88, 0.95, 1.0, 0.28))
    ctx.setLineWidth(30)
    ctx.setLineCap(.round)
    ctx.strokePath()

    // Crisp laser-sharp white beam core
    ctx.move(to: beamStart)
    ctx.addLine(to: entryCenter)
    ctx.setStrokeColor(rgba(1.0, 1.0, 1.0, 0.96))
    ctx.setLineWidth(11)
    ctx.setLineCap(.butt)
    ctx.strokePath()
    ctx.restoreGState()

    // 4. Vivid Cyan-to-Magenta Spectral Dispersion Fan (Exiting Right Facet)
    // Right facet segment: apex(492,748) -> bottomRight(710,316)
    // Exit dispersion band between t = 0.44 and t = 0.66 along right edge:
    // Top exit: (588, 558), Bottom exit: (636, 463)
    struct SpectralBand {
        let t0: CGFloat
        let t1: CGFloat
        let yFar0: CGFloat
        let yFar1: CGFloat
        let start: CGColor
        let mid: CGColor
        let end: CGColor
    }

    let exitTop = CGPoint(x: 586, y: 562)
    let exitBot = CGPoint(x: 638, y: 459)
    let farX: CGFloat = 936

    func lerp(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    let bands: [SpectralBand] = [
        // Band 1: Electric Cyan (#00F5FF)
        SpectralBand(
            t0: 0.00, t1: 0.24, yFar0: 668, yFar1: 582,
            start: rgba(0.85, 1.0, 1.0, 0.95),
            mid: rgba(0.0, 0.96, 1.0, 0.92),
            end: rgba(0.0, 0.96, 1.0, 0.22)
        ),
        // Band 2: Azure / Cobalt Blue (#2563EB)
        SpectralBand(
            t0: 0.20, t1: 0.46, yFar0: 592, yFar1: 492,
            start: rgba(0.75, 0.92, 1.0, 0.92),
            mid: rgba(0.18, 0.52, 1.0, 0.90),
            end: rgba(0.18, 0.52, 1.0, 0.20)
        ),
        // Band 3: Electric Violet (#8B5CF6)
        SpectralBand(
            t0: 0.42, t1: 0.72, yFar0: 504, yFar1: 394,
            start: rgba(0.88, 0.80, 1.0, 0.92),
            mid: rgba(0.55, 0.36, 0.98, 0.92),
            end: rgba(0.55, 0.36, 0.98, 0.22)
        ),
        // Band 4: Vivid Neon Magenta (#FF1E8A)
        SpectralBand(
            t0: 0.68, t1: 1.00, yFar0: 406, yFar1: 288,
            start: rgba(1.0, 0.78, 0.92, 0.95),
            mid: rgba(1.0, 0.12, 0.54, 0.94),
            end: rgba(1.0, 0.12, 0.54, 0.24)
        )
    ]

    ctx.saveGState()
    ctx.setBlendMode(.plusLighter)
    for band in bands {
        let p0 = lerp(exitTop, exitBot, band.t0)
        let p3 = lerp(exitTop, exitBot, band.t1)
        let p1 = CGPoint(x: farX, y: band.yFar0)
        let p2 = CGPoint(x: farX, y: band.yFar1)
        drawSpectralRay(
            in: ctx,
            p0: p0, p1: p1, p2: p2, p3: p3,
            startColor: band.start,
            midColor: band.mid,
            endColor: band.end
        )
    }
    ctx.restoreGState()

    // 5. Triangular Optical Flint-Glass Prism Body
    let prismPath = CGMutablePath()
    prismPath.move(to: apex)
    prismPath.addLine(to: bottomRight)
    prismPath.addLine(to: bottomLeft)
    prismPath.closeSubpath()

    // Base dark translucent crystal fill
    ctx.saveGState()
    ctx.addPath(prismPath)
    ctx.clip()

    let glassFill = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            rgba(0.24, 0.28, 0.38, 0.72), // Top crystal sheen
            rgba(0.09, 0.11, 0.16, 0.84), // Deep flint interior
            rgba(0.05, 0.06, 0.09, 0.92)  // Base shadow facet
        ] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawLinearGradient(
        glassFill,
        start: CGPoint(x: 440, y: 748),
        end: CGPoint(x: 540, y: 316),
        options: []
    )

    // Internal Facet Bevel Planes (3D Optical Cut)
    let centerPoint = CGPoint(x: 492, y: 468)

    // Left internal facet highlight
    let leftFacet = CGMutablePath()
    leftFacet.move(to: apex)
    leftFacet.addLine(to: centerPoint)
    leftFacet.addLine(to: bottomLeft)
    leftFacet.closeSubpath()
    ctx.addPath(leftFacet)
    ctx.setFillColor(rgba(1.0, 1.0, 1.0, 0.06))
    ctx.fillPath()

    // Bottom internal facet shadow
    let bottomFacet = CGMutablePath()
    bottomFacet.move(to: bottomLeft)
    bottomFacet.addLine(to: centerPoint)
    bottomFacet.addLine(to: bottomRight)
    bottomFacet.closeSubpath()
    ctx.addPath(bottomFacet)
    ctx.setFillColor(rgba(0.0, 0.0, 0.0, 0.28))
    ctx.fillPath()

    // Internal refracted white-to-spectrum dispersion beam inside crystal
    ctx.saveGState()
    ctx.setBlendMode(.plusLighter)
    let internalBeam = CGMutablePath()
    internalBeam.move(to: CGPoint(x: entryCenter.x - 2, y: entryCenter.y + 5))
    internalBeam.addLine(to: exitTop)
    internalBeam.addLine(to: exitBot)
    internalBeam.addLine(to: CGPoint(x: entryCenter.x + 2, y: entryCenter.y - 5))
    internalBeam.closeSubpath()

    ctx.addPath(internalBeam)
    ctx.clip()
    let internalGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            rgba(1.0, 1.0, 1.0, 0.85),
            rgba(0.55, 0.88, 1.0, 0.45),
            rgba(0.95, 0.45, 0.88, 0.55)
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        internalGrad,
        start: entryCenter,
        end: CGPoint(x: (exitTop.x + exitBot.x) * 0.5, y: (exitTop.y + exitBot.y) * 0.5),
        options: []
    )
    ctx.restoreGState()

    // Internal bevel ridge lines
    ctx.setStrokeColor(rgba(1.0, 1.0, 1.0, 0.11))
    ctx.setLineWidth(2.0)
    ctx.move(to: apex)
    ctx.addLine(to: centerPoint)
    ctx.move(to: bottomLeft)
    ctx.addLine(to: centerPoint)
    ctx.move(to: bottomRight)
    ctx.addLine(to: centerPoint)
    ctx.strokePath()

    ctx.restoreGState() // End prism clip

    // 6. Crisp Outer Crystal Edge Highlights
    ctx.saveGState()
    ctx.addPath(prismPath)
    ctx.setStrokeColor(rgba(1.0, 1.0, 1.0, 0.34))
    ctx.setLineWidth(3.5)
    ctx.setLineJoin(.round)
    ctx.strokePath()

    // Bright incident catchlight along the left edge
    ctx.move(to: bottomLeft)
    ctx.addLine(to: apex)
    ctx.setStrokeColor(rgba(1.0, 1.0, 1.0, 0.62))
    ctx.setLineWidth(3.0)
    ctx.setLineCap(.round)
    ctx.strokePath()
    ctx.restoreGState()

    // 7. Subtle Translucent Titanium Squircle Inner Rim
    ctx.addPath(squirclePath)
    ctx.setStrokeColor(rgba(1.0, 1.0, 1.0, 0.14))
    ctx.setLineWidth(3.0)
    ctx.strokePath()

    ctx.restoreGState() // End squircle clip

    return ctx.makeImage()
}

func writePNG(_ image: CGImage, to url: URL) throws {
    try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    guard let dest = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        throw NSError(domain: "PrismIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create PNG destination at \(url.path)"])
    }
    CGImageDestinationAddImage(dest, image, nil)
    if !CGImageDestinationFinalize(dest) {
        throw NSError(domain: "PrismIcon", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to write PNG to \(url.path)"])
    }
}

func run() throws {
    let opts = parseArgs()
    let fm = FileManager.default
    let iconsetDir = opts.outICNS.deletingLastPathComponent().appendingPathComponent("AppIcon.iconset")

    if fm.fileExists(atPath: iconsetDir.path) {
        try fm.removeItem(at: iconsetDir)
    }
    try fm.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

    let specs: [(name: String, px: Int)] = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024)
    ]

    for spec in specs {
        guard let img = renderPrismIcon(pixelSize: spec.px) else {
            throw NSError(domain: "PrismIcon", code: 3, userInfo: [NSLocalizedDescriptionKey: "Render failed for \(spec.name)"])
        }
        try writePNG(img, to: iconsetDir.appendingPathComponent(spec.name))
        if spec.px == 1024, let previewURL = opts.previewPNG {
            try writePNG(img, to: previewURL)
        }
    }

    try fm.createDirectory(at: opts.outICNS.deletingLastPathComponent(), withIntermediateDirectories: true)
    if fm.fileExists(atPath: opts.outICNS.path) {
        try fm.removeItem(at: opts.outICNS)
    }

    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    proc.arguments = ["-c", "icns", iconsetDir.path, "-o", opts.outICNS.path]
    try proc.run()
    proc.waitUntilExit()

    guard proc.terminationStatus == 0 else {
        throw NSError(domain: "PrismIcon", code: Int(proc.terminationStatus), userInfo: [NSLocalizedDescriptionKey: "iconutil failed with exit code \(proc.terminationStatus)"])
    }

    try? fm.removeItem(at: iconsetDir)
    print("  [ok] Generated \(opts.outICNS.path)")
    if let previewURL = opts.previewPNG {
        print("  [ok] Preview PNG: \(previewURL.path)")
    }
}

do {
    try run()
} catch {
    fputs("❌ \(error.localizedDescription)\n", stderr)
    exit(1)
}
