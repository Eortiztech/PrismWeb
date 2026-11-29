// SPDX-License-Identifier: MIT

import AppKit
import CoreC
import CoreGraphics
import Foundation
import WebKit

/// Result of an offscreen GPU-flushed website preview thumbnail capture.
public enum PreviewCaptureOutcome: Equatable, Sendable {
    case captured(Data)
    case failed(String)
}

/// `@MainActor` offscreen ephemeral snapshotter hosting a borderless offscreen `NSWindow` (`1280x800`,
/// `alphaValue = 0`, `ignoresMouseEvents = true`, `isReleasedWhenClosed = false`) so WebKit's GPU tile
/// compositor paints page layers cleanly before snapshotting.
/// Enforces fail-closed proxy routing, double-`requestAnimationFrame` paint flush, >4 KB non-uniform
/// pixel validation, and deterministic teardown in `defer`.
@MainActor
public final class PreviewCaptureEngine: NSObject, WKNavigationDelegate {
    public nonisolated static let minimumValidPNGBytes: Int = 4096

    private var activeContinuation: CheckedContinuation<Bool, Never>?
    private var activeToken: UUID?
    private var activeTimeoutTask: Task<Void, Never>?
    private var activeWebView: WKWebView?
    private var activeStore: WKWebsiteDataStore?
    private var activeWindow: NSWindow?

    public override init() {
        super.init()
    }

    public func capturePreviewOutcome(
        homepageURLString: String,
        profile: ProxyProfile? = nil,
        auth: ProxyAuthToken? = nil,
        tunnelStatus: TunnelStatus = .disconnected,
        timeoutDuration: Duration = .seconds(8)
    ) async -> PreviewCaptureOutcome {
        let uBytes = Array(homepageURLString.utf8)
        let verdict = uBytes.withUnsafeBufferPointer { buf in
            pw_inspect_navigation_url(
                buf.baseAddress?.withMemoryRebound(to: CChar.self, capacity: buf.count) { $0 },
                buf.count
            )
        }
        guard verdict == PW_NAV_ALLOW, let url = URL(string: homepageURLString) else {
            return .failed("Blocked preview URL")
        }

        let proxyEnabled = profile?.isEnabled ?? false
        guard ProxyTunnelMonitor.evaluateNavigationPolicy(proxyEnabled: proxyEnabled, tunnelStatus: tunnelStatus).isAllowed else {
            return .failed("Configured network route inactive")
        }

        let store = WKWebsiteDataStore.nonPersistent()
        if proxyEnabled, let profile {
            guard let proxyConfig = ProxyTunnelMonitor.makeProxyConfiguration(profile: profile, auth: auth) else {
                return .failed("Invalid proxy route configuration")
            }
            store.proxyConfigurations = [proxyConfig]
        }

        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = store
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = false
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true

        let viewport = CGRect(x: 0, y: 0, width: 1280, height: 800)
        let webView = WKWebView(frame: viewport, configuration: cfg)
        webView.customUserAgent = UAManifest().resolvedUserAgent(for: .safariMacOS)
        webView.navigationDelegate = self
        activeWebView = webView
        activeStore = store

        let offscreen = NSWindow(
            contentRect: CGRect(x: -16_000, y: -16_000, width: 1280, height: 800),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        offscreen.alphaValue = 0
        offscreen.ignoresMouseEvents = true
        offscreen.isReleasedWhenClosed = false
        offscreen.collectionBehavior = [.ignoresCycle, .stationary, .transient]
        offscreen.contentView = webView
        offscreen.orderBack(nil)
        activeWindow = offscreen

        defer { cleanupTemporaryResources() }

        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.setValue("1", forHTTPHeaderField: "Sec-GPC")

        let loaded = await loadAndAwaitCompletion(webView: webView, request: req, timeout: timeoutDuration)
        guard loaded else { return .failed("Preview timed out") }

        await flushDoubleRequestAnimationFrame(in: webView)

        let snapCfg = WKSnapshotConfiguration()
        snapCfg.snapshotWidth = NSNumber(value: 480)
        snapCfg.afterScreenUpdates = true

        guard let image = try? await webView.takeSnapshot(configuration: snapCfg),
              let pngData = Self.encodePNGData(from: image)
        else {
            return .failed("Snapshot capture failed")
        }

        if let reason = Self.validateCapturedPreviewPNG(pngData) {
            return .failed(reason)
        }
        return .captured(pngData)
    }

    /// Blank-frame guard: verifies the PNG exceeds 4 KB and contains non-uniform non-transparent pixels.
    public nonisolated static func validateCapturedPreviewPNG(_ pngData: Data) -> String? {
        guard pngData.count > minimumValidPNGBytes else {
            return "Preview blank (< 4 KB)"
        }
        guard let provider = CGDataProvider(data: pngData as CFData),
              let cgImage = CGImage(
                  pngDataProviderSource: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              )
        else {
            return "Invalid preview PNG"
        }

        let w = 64, h = 40
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        let ok: Bool = rgba.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: w,
                      height: h,
                      bitsPerComponent: 8,
                      bytesPerRow: w * 4,
                      space: cs,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else { return false }
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return "Preview decode failed" }

        var minR: UInt8 = 255, maxR: UInt8 = 0
        var minG: UInt8 = 255, maxG: UInt8 = 0
        var minB: UInt8 = 255, maxB: UInt8 = 0
        var opaqueCount = 0

        for idx in stride(from: 0, to: rgba.count, by: 4) {
            let r = rgba[idx], g = rgba[idx + 1], b = rgba[idx + 2], a = rgba[idx + 3]
            if a > 0 { opaqueCount += 1 }
            if r < minR { minR = r }
            if r > maxR { maxR = r }
            if g < minG { minG = g }
            if g > maxG { maxG = g }
            if b < minB { minB = b }
            if b > maxB { maxB = b }
        }
        if opaqueCount == 0 { return "Blank transparent frame" }
        let maxDelta = max(Int(maxR) - Int(minR), max(Int(maxG) - Int(minG), Int(maxB) - Int(minB)))
        if maxDelta < 6 { return "Blank solid-color frame" }
        return nil
    }

    // MARK: - Private

    private func flushDoubleRequestAnimationFrame(in webView: WKWebView) async {
        let script = """
        await new Promise((resolve) => {
            const fb = setTimeout(() => resolve(true), 1200);
            requestAnimationFrame(() => {
                requestAnimationFrame(() => {
                    clearTimeout(fb);
                    resolve(true);
                });
            });
        });
        return true;
        """
        _ = try? await webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)
    }

    private func loadAndAwaitCompletion(webView: WKWebView, request: URLRequest, timeout: Duration) async -> Bool {
        let token = UUID()
        activeToken = token
        return await withCheckedContinuation { continuation in
            activeContinuation = continuation
            activeTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: timeout)
                guard !Task.isCancelled else { return }
                self?.finishNavigation(token: token, success: false)
            }
            webView.load(request)
        }
    }

    private func finishNavigation(token: UUID?, success: Bool) {
        if let token, activeToken != token { return }
        activeTimeoutTask?.cancel()
        activeTimeoutTask = nil
        activeToken = nil
        let cont = activeContinuation
        activeContinuation = nil
        cont?.resume(returning: success)
    }

    private func cleanupTemporaryResources() {
        finishNavigation(token: nil, success: false)
        activeWebView?.stopLoading()
        activeWebView?.navigationDelegate = nil
        activeWindow?.contentView = nil
        activeWindow?.orderOut(nil)
        activeWindow?.close()
        activeWindow = nil
        activeWebView = nil
        if let store = activeStore {
            activeStore = nil
            let allTypes = WKWebsiteDataStore.allWebsiteDataTypes()
            Task { @MainActor in
                await store.removeData(ofTypes: allTypes, modifiedSince: .distantPast)
            }
        }
    }

    private nonisolated static func encodePNGData(from image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff)
        else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finishNavigation(token: activeToken, success: true)
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finishNavigation(token: activeToken, success: false)
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finishNavigation(token: activeToken, success: false)
    }
}
