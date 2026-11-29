// SPDX-License-Identifier: MIT

import AppKit
import ComputeMetal
import CoreC
import Foundation

/// Coordinates PrismDevTools: C17 network/console ring buffers, HAR 1.2 export,
/// Metal Box-Model/Grid/Flexbox overlays, Responsive Design Mode, `NSColorSampler`
/// WCAG 2.1/OKLCH eyedropper, and Computed Font Inspector.
@MainActor
@Observable
public final class DevToolsCoordinator {
    public var isPresented: Bool = false
    public var dockMode: DevToolsDockMode = .bottom
    public var selectedTab: DevToolsTabKind = .inspector
    public var isElementPickerActive: Bool = false
    public var isResponsiveModeEnabled: Bool = false
    public var responsivePreset: ResponsivePreset = .iPhone17Pro
    public var responsiveWidth: Int = 402
    public var responsiveHeight: Int = 874
    public var preferredColorFormat: DevToolsColorFormat = .hex

    public private(set) var activeSwatch: DevToolsColorSwatch?
    public private(set) var recentSwatches: [DevToolsColorSwatch] = []
    public private(set) var fontFaces: [DevToolsFontFaceModel] = []
    public private(set) var consoleLines: [String] = []
    public private(set) var domPreviewLines: [String] = []
    public private(set) var networkCount: Int = 0

    @ObservationIgnored private let videoPresenter: VideoPresenter
    @ObservationIgnored private weak var overlayRenderer: DevToolsOverlayRenderer?
    @ObservationIgnored private let tabHandle: CoreArenaHandle
    private var tabPtr: OpaquePointer { tabHandle.pointer }

    public init(videoPresenter: VideoPresenter) {
        self.videoPresenter = videoPresenter
        let sz = core_devtools_tab_size() + pw_arena_header_size() + 256
        self.tabHandle = CoreArenaHandle(
            byteCount: sz,
            emplace: { core_devtools_tab_create($0) },
            onDeinit: { core_devtools_tab_scrub_all($0) }
        )
    }

    public func makeOverlayView() -> NSView {
        let view = DevToolsOverlayRenderer(presenter: videoPresenter)
        overlayRenderer = view
        return view
    }

    public func updateBoxModelOverlay(contentRect: SIMD4<Float>, isGrid: Bool = false, gridCols: UInt32 = 0) {
        var flags: UInt32 = 0x3 // ENABLED | BOX_MODEL
        if isGrid { flags |= 0x4 }
        let uniforms = DevToolsOverlayUniforms(
            contentRect: contentRect,
            paddingRect: contentRect,
            borderRect: contentRect,
            marginRect: contentRect,
            containerRect: contentRect,
            gridCols: gridCols,
            flags: flags,
            backingScale: Float(NSScreen.main?.backingScaleFactor ?? 2.0)
        )
        videoPresenter.updateOverlay(uniforms)
        overlayRenderer?.triggerRedraw()
    }

    public func pickScreenColor() {
        NSColorSampler().show { [weak self] color in
            Task { @MainActor [weak self] in
                guard let self, let color else { return }
                _ = self.recordSampledColor(color)
            }
        }
    }

    @discardableResult
    public func recordSampledColor(_ color: NSColor, bgR: Double = 1.0, bgG: Double = 1.0, bgB: Double = 1.0) -> DevToolsColorSwatch? {
        guard let srgb = color.usingColorSpace(.sRGB) else { return nil }
        return analyzeSRGB(fgR: Double(srgb.redComponent), fgG: Double(srgb.greenComponent), fgB: Double(srgb.blueComponent), bgR: bgR, bgG: bgG, bgB: bgB)
    }

    @discardableResult
    public func analyzeSRGB(fgR: Double, fgG: Double, fgB: Double, fgA: Double = 1.0, bgR: Double = 1.0, bgG: Double = 1.0, bgB: Double = 1.0) -> DevToolsColorSwatch {
        var input = core_devtools_color_input_t(fg_r: fgR, fg_g: fgG, fg_b: fgB, fg_a: fgA, bg_r: bgR, bg_g: bgG, bg_b: bgB)
        var out = core_devtools_color_analysis_t()
        _ = core_devtools_analyze_color(&input, &out)
        func str<T>(_ field: T, _ len: Int) -> String {
            withUnsafeBytes(of: field) { String(decoding: $0.prefix(min(len, $0.count)), as: UTF8.self) }
        }
        let swatch = DevToolsColorSwatch(
            fgR: fgR, fgG: fgG, fgB: fgB,
            hex: str(out.hex, out.hex_len),
            rgbCSS: str(out.rgb_css, out.rgb_len),
            hslCSS: str(out.hsl_css, out.hsl_len),
            oklchCSS: str(out.oklch_css, out.oklch_len),
            contrastRatio: out.contrast_ratio,
            passAANormal: out.pass_aa_normal,
            passAAANormal: out.pass_aaa_normal,
            passAALarge: out.pass_aa_large
        )
        activeSwatch = swatch
        recentSwatches.removeAll { $0.hex == swatch.hex }
        recentSwatches.insert(swatch, at: 0)
        if recentSwatches.count > 12 { recentSwatches.removeLast(recentSwatches.count - 12) }
        return swatch
    }

    public func recordNetworkRequest(method: String, url: String, statusCode: Int32, bytes: UInt64, durationMs: Double, blocked: Bool = false) {
        var e = core_devtools_net_entry_t()
        Self.copy(method, into: &e.method, len: &e.method_len)
        Self.copy(url, into: &e.url, len: &e.url_len)
        e.status_code = statusCode
        e.encoded_bytes = bytes
        e.decoded_bytes = bytes
        e.duration_ms = durationMs
        e.blocked_by_shield = blocked
        _ = core_devtools_record_request(tabPtr, &e, nil)
        networkCount = Int(core_devtools_request_count(tabPtr))
    }

    public func exportHAR(pageTitle: String = "PrismWeb") -> String {
        let cap = max(65_536, networkCount * 512 + 8192)
        var scratch = [UInt8](repeating: 0, count: cap)
        let tBytes = Array(pageTitle.utf8)
        return scratch.withUnsafeMutableBufferPointer { ab in
            guard let arena = pw_arena_create_in_buffer(ab.baseAddress, ab.count) else { return "{}" }
            return tBytes.withUnsafeBufferPointer { tb in
                let tv = pw_str_view_t(data: tb.baseAddress?.withMemoryRebound(to: CChar.self, capacity: tb.count) { $0 }, len: tb.count)
                var out = pw_str_view_t()
                guard core_devtools_export_har(tabPtr, arena, tv, &out) == PW_OK, let ptr = out.data else { return "{}" }
                return String(decoding: UnsafeRawBufferPointer(start: ptr, count: out.len), as: UTF8.self)
            }
        }
    }

    public func appendConsoleOutput(_ line: String) {
        consoleLines.append(line)
        if consoleLines.count > 200 { consoleLines.removeFirst(consoleLines.count - 200) }
    }

    public func updateDOMPreview(_ lines: [String]) {
        domPreviewLines = lines
    }

    public func updateFontFaces(_ faces: [(family: String, weight: String, style: String, status: String, format: String)]) {
        fontFaces = faces.map { f in
            var norm = core_devtools_font_face_t()
            let famB = Array(f.family.utf8)
            let wtB = Array(f.weight.utf8)
            let stB = Array(f.style.utf8)
            let staB = Array(f.status.utf8)
            let fmtB = Array(f.format.utf8)
            famB.withUnsafeBufferPointer { fb in
                wtB.withUnsafeBufferPointer { wb in
                    stB.withUnsafeBufferPointer { sb in
                        staB.withUnsafeBufferPointer { stb in
                            fmtB.withUnsafeBufferPointer { ftb in
                                func v(_ b: UnsafeBufferPointer<UInt8>) -> pw_str_view_t {
                                    pw_str_view_t(data: b.baseAddress?.withMemoryRebound(to: CChar.self, capacity: b.count) { $0 }, len: b.count)
                                }
                                _ = core_devtools_normalize_font_face(v(fb), v(wb), v(sb), v(stb), v(ftb), &norm)
                            }
                        }
                    }
                }
            }
            func str<T>(_ field: T, _ len: Int) -> String {
                withUnsafeBytes(of: field) { String(decoding: $0.prefix(min(len, $0.count)), as: UTF8.self) }
            }
            let formatName: String
            switch norm.source_type {
            case 1:  formatName = "WOFF2"
            case 2:  formatName = "WOFF"
            case 3:  formatName = "TTF"
            default: formatName = "System"
            }
            let famStr = str(norm.family, norm.family_len)
            let wtStr = str(norm.weight_label, norm.weight_label_len)
            let stStr = str(norm.style, norm.style_len)
            return DevToolsFontFaceModel(
                id: "\(famStr)-\(wtStr)-\(stStr)-\(formatName)",
                family: famStr,
                weightLabel: wtStr,
                style: stStr,
                isLoaded: norm.is_loaded,
                formatLabel: formatName
            )
        }
    }

    public func scrubForRelayOrClose() {
        core_devtools_tab_scrub_all(tabPtr)
        networkCount = 0
        consoleLines = []
        domPreviewLines = []
        fontFaces = []
        activeSwatch = nil
        recentSwatches = []
        isPresented = false
        isElementPickerActive = false
        videoPresenter.updateOverlay(DevToolsOverlayUniforms(flags: 0))
        overlayRenderer?.triggerRedraw()
    }

    private static func copy<T>(_ s: String, into field: inout T, len: inout Int) {
        let b = Array(s.utf8)
        withUnsafeMutableBytes(of: &field) { dst in
            let n = min(b.count, max(0, dst.count - 1))
            if n > 0, let db = dst.baseAddress { b.withUnsafeBytes { sb in if let p = sb.baseAddress { memcpy(db, p, n) } } }
            len = n
        }
    }
}
