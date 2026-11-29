import AppEngine
import AppKit
import ComputeMetal
import CoreC
import Foundation
import Network
import Testing
import WebKit

private func withView<R>(_ s: String, _ body: (pw_str_view_t) -> R) -> R {
    let b = Array(s.utf8)
    return b.withUnsafeBufferPointer { buf in
        let ptr = buf.baseAddress?.withMemoryRebound(to: CChar.self, capacity: buf.count) { $0 }
        return body(pw_str_view_t(data: ptr, len: buf.count))
    }
}

private func strFromView(_ v: pw_str_view_t) -> String {
    guard let p = v.data, v.len > 0 else { return "" }
    return String(decoding: UnsafeRawBufferPointer(start: p, count: v.len), as: UTF8.self)
}

@Test func coreCVerticalSliceAllEightModules() throws {
    #expect(pw_core_abi_version() == 1)

    // 1. Arena, core_secure_zero, atomic counters & fuzzy score
    var arenaBuf = [UInt8](repeating: 0, count: 65_536)
    arenaBuf.withUnsafeMutableBufferPointer { buf in
        let arena = pw_arena_create_in_buffer(buf.baseAddress, buf.count)!
        let counters = core_shield_counters_create(arena)!
        core_shield_counters_add(counters, 3, 2, 5, 1)
        var snap = core_shield_snapshot_t()
        core_shield_counters_read(counters, &snap)
        #expect(snap.ads_blocked == 3 && snap.social_blocked == 2 && snap.params_stripped == 5 && snap.cname_blocked == 1)

        // 2. De-AMP, HTTPS upgrade, CNAME binary search & registrable domain
        var deamp = core_url_sanitize_result_t()
        let st1 = withView("https://www.google.com/amp/s/news.example.co.uk/story/launch/amp/?utm_source=x&fbclid=y&id=7") { v in
            core_deamp_url(arena, v, &deamp)
        }
        #expect(st1 == PW_OK)
        #expect(deamp.was_deamped == true)
        #expect(strFromView(deamp.clean_url) == "https://news.example.co.uk/story/launch?id=7")

        var upg = core_https_upgrade_result_t()
        #expect(withView("http://example.com/a") { core_upgrade_to_https(arena, $0, nil, 0, &upg) } == PW_OK)
        #expect(upg.upgraded == true && strFromView(upg.result_url) == "https://example.com/a")

        var loc = core_https_upgrade_result_t()
        #expect(withView("http://192.168.1.1/panel") { core_upgrade_to_https(arena, $0, nil, 0, &loc) } == PW_OK)
        #expect(loc.upgraded == false && loc.bypassed_local == true)

        let cnameBytes = Array("smetrics.shop.omtrdc.net.".utf8)
        let cnameBlocked = cnameBytes.withUnsafeBufferPointer { b in
            core_cname_is_blocked(b.baseAddress?.withMemoryRebound(to: CChar.self, capacity: b.count) { $0 }, b.count)
        }
        #expect(cnameBlocked == true)

        var domBuf = [CChar](repeating: 0, count: 64)
        var domLen: Int = 0
        #expect(withView("https://news.bbc.co.uk/world") { core_extract_registrable_domain($0, &domBuf, domBuf.count, &domLen) } == PW_OK)
        #expect(domBuf.withUnsafeBytes { String(decoding: $0.prefix(domLen), as: UTF8.self) } == "bbc.co.uk")

        // 3. HTML-to-Markdown YAML frontmatter
        var mdRes = core_markdown_result_t()
        let mdSt = withView("<h1>Hello</h1><p>PrismWeb clean room</p>") { hv in
            withView("Hello") { tv in
                withView("https://example.com") { uv in
                    withView("2026-11-29T00:00:00Z") { cv in
                        core_html_to_markdown(arena, hv, tv, uv, cv, &mdRes)
                    }
                }
            }
        }
        #expect(mdSt == PW_OK)
        #expect(strFromView(mdRes.markdown).contains("estimated_tokens:"))

        // 4. RSS/Atom Feed parser
        var items = [core_feed_item_t](repeating: core_feed_item_t(), count: 4)
        var feedCount: Int = 0
        #expect(withView("<rss><channel><item><title>Swift 6</title><link>https://swift.org</link></item></channel></rss>") {
            core_parse_feed_xml($0, &items, items.count, &feedCount)
        } == PW_OK)
        #expect(feedCount == 1)

        // 5. Media route DRM fallback + lock-free ring
        let nf = Array("https://www.netflix.com/watch/123".utf8)
        let nfRoute = nf.withUnsafeBufferPointer { core_classify_media_target($0.baseAddress?.withMemoryRebound(to: CChar.self, capacity: $0.count) { $0 }, $0.count, false) }
        #expect(nfRoute == CORE_MEDIA_ROUTE_WEBKIT_DRM_FALLBACK)

        let mkv = Array("https://cdn.example.org/video.mkv".utf8)
        let mkvRoute = mkv.withUnsafeBufferPointer { core_classify_media_target($0.baseAddress?.withMemoryRebound(to: CChar.self, capacity: $0.count) { $0 }, $0.count, false) }
        #expect(mkvRoute == CORE_MEDIA_ROUTE_DIRECT_NATIVE)

        // 6. WCAG 2.1 contrast & OKLCH analyzer
        var bwIn = core_devtools_color_input_t(fg_r: 0, fg_g: 0, fg_b: 0, fg_a: 1, bg_r: 1, bg_g: 1, bg_b: 1)
        var bwOut = core_devtools_color_analysis_t()
        #expect(core_devtools_analyze_color(&bwIn, &bwOut) == PW_OK)
        #expect(abs(bwOut.contrast_ratio - 21.0) < 0.001)
        #expect(bwOut.pass_aaa_normal == true)

        let g77 = 119.0 / 255.0
        var gIn = core_devtools_color_input_t(fg_r: g77, fg_g: g77, fg_b: g77, fg_a: 1, bg_r: 1, bg_g: 1, bg_b: 1)
        var gOut = core_devtools_color_analysis_t()
        #expect(core_devtools_analyze_color(&gIn, &gOut) == PW_OK)
        #expect(abs(gOut.contrast_ratio - 4.48) < 0.01)
        #expect(gOut.pass_aa_normal == false && gOut.pass_aa_large == true)
    }

    // 7. DevTools 1,024-slot network ring wraparound + HAR 1.2 JSON schema
    var dtBacking = [UInt8](repeating: 0, count: core_devtools_tab_size() + pw_arena_header_size() + 4096)
    try dtBacking.withUnsafeMutableBufferPointer { buf in
        let arena = pw_arena_create_in_buffer(buf.baseAddress, buf.count)!
        let tab = core_devtools_tab_create(arena)!
        for i in 1...1_050 {
            var e = core_devtools_net_entry_t()
            e.status_code = 200
            e.encoded_bytes = UInt64(i)
            let m = Array("GET".utf8)
            let u = Array("https://example.org/r_\(i).js".utf8)
            _ = withUnsafeMutableBytes(of: &e.method) { dst in m.withUnsafeBytes { memcpy(dst.baseAddress!, $0.baseAddress!, m.count) } }
            e.method_len = m.count
            _ = withUnsafeMutableBytes(of: &e.url) { dst in u.withUnsafeBytes { memcpy(dst.baseAddress!, $0.baseAddress!, u.count) } }
            e.url_len = u.count
            #expect(core_devtools_record_request(tab, &e, nil) == PW_OK)
        }
        #expect(core_devtools_request_count(tab) == 1_024)
        var oldest = core_devtools_net_entry_t()
        #expect(core_devtools_get_request(tab, 0, &oldest) == PW_OK)
        #expect(oldest.id == 27)

        var harBuf = [UInt8](repeating: 0, count: 1_000_000)
        try harBuf.withUnsafeMutableBufferPointer { hb in
            let ha = pw_arena_create_in_buffer(hb.baseAddress, hb.count)!
            var harOut = pw_str_view_t()
            #expect(withView("CleanRoom") { core_devtools_export_har(tab, ha, $0, &harOut) } == PW_OK)
            let obj = try JSONSerialization.jsonObject(with: Data(strFromView(harOut).utf8)) as? [String: Any]
            let log = obj?["log"] as? [String: Any]
            #expect(log?["version"] as? String == "1.2")
            #expect((log?["entries"] as? [[String: Any]])?.count == 1_024)
        }
    }
}

@Test func computeMetalShadersAndSharedUniformABI() throws {
    #expect(MemoryLayout<PrismBackdropUniforms>.stride == 64)
    #expect(MemoryLayout<MediaVideoUniforms>.stride == 48)
    #expect(MemoryLayout<DevToolsOverlayUniforms>.stride == 112)
    #expect(MemoryLayout<DevToolsOverlayUniforms>.alignment == 16)

    let presenter = VideoPresenter()
    guard presenter.device != nil else { return }

    let lib = try presenter.compileLibrary()
    #expect(lib.makeFunction(name: "pw_prism_backdrop_fragment") != nil)
    #expect(lib.makeFunction(name: "pw_media_video_compute_kernel") != nil)
    #expect(lib.makeFunction(name: "pw_devtools_overlay_fragment") != nil)
    _ = try presenter.makeDevToolsOverlayPipeline()
    _ = try presenter.makeMediaComputePipeline()
}

@MainActor
@Test func appEngineRelayIsolationInspectableGuardPBKDF2CnameAndAutomation() async throws {
    // 1. Live WKContentRuleList compilation (zero '|' disjunctions)
    let compiled = try await WKContentRuleListStore.default().compileContentRuleList(
        forIdentifier: "com.prismweb.browser.telemetry-shield.v1",
        encodedContentRuleList: WebCoordinator.telemetryShieldRulesJSON
    )
    #expect(compiled != nil)

    // 2. RelaySessionStore PBKDF2-SHA256 + AES-GCM unlock/seal/retrieve/lockAndScrub
    let relay = RelaySessionStore()
    #expect(await relay.status() == .standby)
    #expect(await relay.unlock(passphrase: "test-relay-key-material") == true)
    #expect(await relay.status() == .connected)
    try await relay.store(key: "session", value: "ephemeral-token-42")
    #expect(try await relay.retrieve(key: "session") == "ephemeral-token-42")
    await relay.lockAndScrub()
    #expect(await relay.status() == .standby)
    #expect(try await relay.retrieve(key: "session") == nil)

    // 3. Operational isolation: standard tab isInspectable == true, relay tab isInspectable == false & bypasses History
    let coordinator = WebCoordinator()
    let stdTab = coordinator.openTab(rawURL: "https://developer.apple.com/documentation", isRelaySession: false)
    #expect(coordinator.isWebKitInspectable(for: stdTab) == true)

    let relayTab = coordinator.openTab(rawURL: "https://relay-isolated.example/session", isRelaySession: true)
    #expect(coordinator.isWebKitInspectable(for: relayTab) == false)
    coordinator.toggleDevTools()
    #expect(coordinator.devTools.isPresented == false)

    // Allow async history task to settle and verify relay URL was NEVER recorded
    let histRecorded = await coordinator.history.recordVisit(rawURL: "https://relay-isolated.example/session", title: "Relay", isRelaySession: true)
    #expect(histRecorded == false)

    // 4. CnameShield deterministic blocking + LRU cache hit
    let shield = CnameShield { host in host == "metrics.shop.example" ? "shop.omtrdc.net" : "cdn.fastly.net" }
    let v1 = await shield.inspectHost("metrics.shop.example")
    #expect(v1.isBlocked == true && v1.fromCache == false)
    let v2 = await shield.inspectHost("metrics.shop.example")
    #expect(v2.isBlocked == true && v2.fromCache == true)

    // 5. AutomationRouter deep links
    let dl = try #require(URL(string: "search-cmd://devtools/eyedropper"))
    #expect(AutomationRouter.parseDeepLink(dl) == .pickColor)
    let jsDL = try #require(URL(string: "search-cmd://security/toggle-js"))
    #expect(AutomationRouter.parseDeepLink(jsDL) == .togglePageScripts)
    let resetDL = try #require(URL(string: "search-cmd://security/reset-tab"))
    #expect(AutomationRouter.parseDeepLink(resetDL) == .resetCurrentTab)
}

private struct MockProxyProber: ProxyEndpointProber {
    let result: ProxyProbeResult
    func probe(profile: ProxyProfile) async -> ProxyProbeResult { result }
}

private struct MockSecurityFeedTransport: SecurityFeedTransport {
    let payload: Data
    func fetchJSON(from url: URL, proxyConfiguration: ProxyConfiguration?) async throws -> Data { payload }
}

private struct MockStreamManifestTransport: StreamManifestTransport {
    let responses: [String: Data]
    func fetchData(from url: URL, proxyConfiguration: ProxyConfiguration?) async throws -> Data {
        guard let data = responses[url.absoluteString] else { throw StreamExportError.manifestFetchFailed }
        return data
    }
}

@MainActor
@Test func vellumFeature1ThreatMonitorAutoJSKillAndFirewall() async {
    // Obfuscated IPv4, IPv6 NAT64, CGNAT, and download extension firewall
    func inspect(_ s: String) -> pw_nav_verdict_t {
        let b = Array(s.utf8)
        return b.withUnsafeBufferPointer { buf in
            pw_inspect_navigation_url(buf.baseAddress?.withMemoryRebound(to: CChar.self, capacity: buf.count) { $0 }, buf.count)
        }
    }
    #expect(inspect("https://example.com/watch") == PW_NAV_ALLOW)
    #expect(inspect("https://127.1/admin") == PW_NAV_BLOCK_LOCAL_NETWORK)
    #expect(inspect("https://2130706433/secret") == PW_NAV_BLOCK_LOCAL_NETWORK)
    #expect(inspect("https://0x7f000001/") == PW_NAV_BLOCK_LOCAL_NETWORK)
    #expect(inspect("https://100.64.1.2/") == PW_NAV_BLOCK_LOCAL_NETWORK)
    #expect(inspect("https://[64:ff9b::127.0.0.1]/") == PW_NAV_BLOCK_LOCAL_NETWORK)
    #expect(inspect("https://example.com/payload.dmg") == PW_NAV_BLOCK_DOWNLOAD_EXT)
    #expect(inspect("http://example.com/") == PW_NAV_BLOCK_INSECURE_HTTP)

    // Punycode / suspicious TLD & raw-IP/non-standard port C2 checks
    #expect("xn--pple-43d.com".withCString { pw_is_punycode_or_suspicious_tld($0, 14) } == true)
    #expect("dropper.zip".withCString { pw_is_punycode_or_suspicious_tld($0, 11) } == true)
    #expect("https://198.51.100.5/exfil".withCString { pw_is_raw_ip_or_nonstandard_port_url($0, 26) } == true)
    #expect("https://c2.example:8443/beacon".withCString { pw_is_raw_ip_or_nonstandard_port_url($0, 30) } == true)
    #expect("https://example.com:443/ok".withCString { pw_is_raw_ip_or_nonstandard_port_url($0, 26) } == false)

    // Threat evaluator & infected-JS auto-kill in WebCoordinator
    let coord = WebCoordinator()
    #expect(coord.isPageScriptsEnabled == true)
    let threat = coord.inspectScriptSample("const s = eval(atob('YWxlcnQoMSk='));")
    #expect(threat == .obfuscatedLoader)
    #expect(coord.isPageScriptsEnabled == false)
    #expect(coord.safetySnapshot.scriptsAutoDisabled == true)

    await coord.resetAndScrubActiveTab()
    #expect(coord.isPageScriptsEnabled == true)
    #expect(coord.safetySnapshot.level == .safe)
}

@Test func vellumFeature2ProxyPresetsFailClosedMonitor() async {
    #expect(ProxyTunnelMonitor.validateEndpoint(host: "socks5.relays.mullvad.net", port: 1080) == true)
    #expect(ProxyTunnelMonitor.validateEndpoint(host: "bad host!", port: 1080) == false)
    #expect(ProxyTunnelMonitor.validateEndpoint(host: "1.1.1.1", port: 0) == false)
    #expect(ProxyProviderKind.mullvad.exitTimezone == "UTC")
    #expect(ProxyProviderKind.proton.exitTimezone == "America/New_York")
    #expect(ProxyProviderKind.windscribe.exitTimezoneOffsetMinutes == 360)

    let activeMon = ProxyTunnelMonitor(prober: MockProxyProber(result: .success), pollIntervalSeconds: 60)
    let profile = ProxyProfile(provider: .mullvad, isEnabled: true)
    let st1 = await activeMon.startMonitoring(profile: profile)
    #expect(st1 == .active)
    #expect(ProxyTunnelMonitor.evaluateNavigationPolicy(proxyEnabled: true, tunnelStatus: st1).isAllowed == true)
    await activeMon.stopMonitoring()

    let failedMon = ProxyTunnelMonitor(prober: MockProxyProber(result: .failure("unreachable")), pollIntervalSeconds: 60)
    let st2 = await failedMon.startMonitoring(profile: profile)
    #expect(st2.isActive == false)
    #expect(ProxyTunnelMonitor.evaluateNavigationPolicy(proxyEnabled: true, tunnelStatus: st2).isAllowed == false)
    await failedMon.stopMonitoring()
}

@Test func vellumFeature3HLSStreamSnifferAndVariantParser() async {
    #expect(StreamCaptureEngine.classifyStreamURL("https://cdn.example.com/live/master.m3u8") == .hlsM3U8)
    #expect(StreamCaptureEngine.classifyStreamURL("https://127.0.0.1/live/master.m3u8") == .none)
    #expect(StreamCaptureEngine.classifyStreamURL("file:///tmp/movie.mp4") == .none)

    let masterURL = "https://cdn.example.com/v/master.m3u8"
    let variant1080URL = "https://cdn.example.com/v/1080p.m3u8"
    let masterText = """
    #EXTM3U
    #EXT-X-STREAM-INF:BANDWIDTH=2500000,RESOLUTION=1280x720,FRAME-RATE=30.0,CODECS="avc1.64001f,mp4a.40.2"
    720p.m3u8
    #EXT-X-STREAM-INF:BANDWIDTH=6000000,RESOLUTION=1920x1080,FRAME-RATE=60.0,CODECS="avc1.64002a,mp4a.40.2"
    1080p.m3u8
    """
    let variantPlaylist = """
    #EXTM3U
    #EXTINF:10.0,
    seg1.ts
    #EXTINF:10.0,
    seg2.ts
    """
    let engine = StreamCaptureEngine(transport: MockStreamManifestTransport(responses: [
        masterURL: Data(masterText.utf8),
        variant1080URL: Data(variantPlaylist.utf8)
    ]))
    let streams = await engine.ingestCandidate(urlString: masterURL, mimeType: "application/vnd.apple.mpegurl", pageTitle: "Demo Stream")
    #expect(streams.count == 1)
    #expect(streams[0].variants.count == 2)
    #expect(streams[0].variants[0].height == 1080)
    #expect(streams[0].variants[0].resolutionLabel == "1080p")
    #expect((streams[0].durationSeconds ?? 0) == 20.0)
    #expect(streams[0].variants[0].estimatedSizeMB > 14.0)
}

@Test func vellumFeature4DynamicUAViewportQuantizerAndSecuritySync() async throws {
    // Dynamic auto-advancing UA with zero app tokens
    let manifest = UAManifest()
    let safariUA = manifest.resolvedUserAgent(for: .safariMacOS)
    let chromeUA = manifest.resolvedUserAgent(for: .chromeMacOS)
    #expect(safariUA.contains("Safari/605.1.15") && !safariUA.lowercased().contains("prism"))
    #expect(chromeUA.contains("Chrome/") && !chromeUA.lowercased().contains("prism"))

    // Deterministic per-host salted selection
    let mA = UAManifest.selectMode(forHost: "example.com", sessionSalt: 0xABCD_1234)
    let mB = UAManifest.selectMode(forHost: "EXAMPLE.COM", sessionSalt: 0xABCD_1234)
    #expect(mA == mB)

    // 100x50 px viewport quantizer (bypassed in fullscreen video)
    let q = pw_quantize_viewport(1473, 887, false)
    #expect(q.width == 1400 && q.height == 850)
    let fs = pw_quantize_viewport(1473, 887, true)
    #expect(fs.width == 1473 && fs.height == 887)

    // SelfUpdatingSecurityEngine offline baseline + mock remote sync
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("prism-sec-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let feedJSON = Data("""
    {"safariMajor":28,"chromeMajor":162,"rulesVersion":"2026.12-test","extraBlockedDomains":["tracker.evil.example"]}
    """.utf8)
    let secEngine = SelfUpdatingSecurityEngine(
        baselineRulesJSON: WebCoordinator.telemetryShieldRulesJSON,
        cacheDirectory: tempDir,
        transport: MockSecurityFeedTransport(payload: feedJSON)
    )
    let boot = await secEngine.loadCachedOrBaseline()
    #expect(boot.manifest.ruleCount >= 10)
    let synced = await secEngine.syncRemoteManifest(profile: nil, auth: nil, tunnelStatus: .disconnected)
    #expect(synced.didUpdateFromRemote == true)
    #expect(synced.manifest.chromeMajor >= 162)
    #expect(synced.manifest.ruleCount == boot.manifest.ruleCount + 1)
    #expect(!synced.rulesJSON.contains("|"))
}

@MainActor
@Test func vellumFeature5HighlightSearchAndAntiLeakContextMenu() {
    let url = WebCoordinator.buildHighlightSearchURL(query: "  swift 6 concurrency & metal  ", engine: .brave)
    #expect(url == "https://search.brave.com/search?q=swift%206%20concurrency%20%26%20metal")

    // Custom %s search template validation & home origin extraction
    let tmpl = "https://search.brave.com/search?q=%s"
    #expect(tmpl.withCString { pw_validate_search_template($0, tmpl.utf8.count) } == true)
    let badTmpl = "https://127.0.0.1/search?q=%s"
    #expect(badTmpl.withCString { pw_validate_search_template($0, badTmpl.utf8.count) } == false)
    let custom = WebCoordinator.buildHighlightSearchURL(query: "prism", customTemplate: tmpl)
    #expect(custom == "https://search.brave.com/search?q=prism")

    var originBuf = [CChar](repeating: 0, count: 128)
    let originLen = tmpl.withCString { pw_extract_home_origin($0, tmpl.utf8.count, &originBuf, originBuf.count) }
    let originStr = String(decoding: originBuf.prefix(originLen).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    #expect(originStr == "https://search.brave.com")

    // PrismHardenedWebView anti-leak menu stripping + search insertion
    let wv = PrismHardenedWebView(frame: .zero, configuration: WKWebViewConfiguration())
    let menu = NSMenu()
    let leak1 = NSMenuItem(title: "Search with Google", action: nil, keyEquivalent: "")
    leak1.identifier = NSUserInterfaceItemIdentifier("WKMenuItemIdentifierSearchWeb")
    let leak2 = NSMenuItem(title: "Look Up \"prism\"", action: nil, keyEquivalent: "")
    leak2.identifier = NSUserInterfaceItemIdentifier("WKMenuItemIdentifierLookUp")
    let keep = NSMenuItem(title: "Copy", action: nil, keyEquivalent: "c")
    menu.addItem(leak1)
    menu.addItem(leak2)
    menu.addItem(keep)

    wv.configureContextMenu(menu, selectedText: "PrismWeb optical refraction browser", engine: .brave)
    #expect(!menu.items.contains { $0.identifier?.rawValue == "WKMenuItemIdentifierSearchWeb" })
    #expect(!menu.items.contains { $0.identifier?.rawValue == "WKMenuItemIdentifierLookUp" })
    #expect(menu.items.first?.identifier == PrismHardenedWebView.prismSearchMenuItemIdentifier)
    #expect(menu.items.first?.title.hasPrefix("Search Brave Search for \"") == true)
}

@Test func vellumFeature6PreviewCapturePNGValidation() throws {
    // Reject < 4 KB data
    #expect(PreviewCaptureEngine.validateCapturedPreviewPNG(Data(repeating: 0, count: 100)) != nil)

    // Helper to synthesize a real 480x300 PNG via CoreGraphics
    func makePNG(solid: Bool) throws -> Data {
        let w = 480, h = 300
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0 ..< h {
            for x in 0 ..< w {
                let idx = (y * w + x) * 4
                if solid {
                    pixels[idx] = 240; pixels[idx + 1] = 240; pixels[idx + 2] = 240; pixels[idx + 3] = 255
                } else {
                    pixels[idx] = UInt8((x * 3 + y * 5) & 0xFF)
                    pixels[idx + 1] = UInt8((x * 7 ^ y * 11) & 0xFF)
                    pixels[idx + 2] = UInt8((x + y * 13) & 0xFF)
                    pixels[idx + 3] = 255
                }
            }
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: w,
            pixelsHigh: h,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: w * 4,
            bitsPerPixel: 32
        ))
        if let dst = rep.bitmapData {
            pixels.withUnsafeBytes { src in
                if let sb = src.baseAddress { memcpy(dst, sb, pixels.count) }
            }
        }
        _ = cs
        return try #require(rep.representation(using: .png, properties: [:]))
    }

    let solidPNG = try makePNG(solid: true)
    #expect(PreviewCaptureEngine.validateCapturedPreviewPNG(solidPNG) != nil)

    let richPNG = try makePNG(solid: false)
    #expect(richPNG.count > PreviewCaptureEngine.minimumValidPNGBytes)
    #expect(PreviewCaptureEngine.validateCapturedPreviewPNG(richPNG) == nil)
}

@MainActor
@Test func qaScrubEndToEndParityAndRegressionTests() async throws {
    // 1. Regression: core_html_to_markdown strips inner <script>/<style>/<nav>/<footer> bodies
    let dirtyHTML = """
    <html><head><style>.hidden{color:red;}</style></head>
    <body>
      <nav>Top Nav Link</nav>
      <script>const leakedSecret = 'DO_NOT_APPEAR'; alert(1);</script>
      <article><h1>Optical Architecture</h1><p>Clean C17 article body.</p></article>
      <footer>Footer Copyright Noise</footer>
    </body></html>
    """
    let extracted = WebCoordinator.extractMarkdown(html: dirtyHTML, title: "Arch", sourceURL: "https://example.com/arch")
    #expect(extracted.markdown.contains("title: \"Arch\""))
    #expect(extracted.markdown.contains("# Optical Architecture"))
    #expect(extracted.markdown.contains("Clean C17 article body."))
    #expect(!extracted.markdown.contains("DO_NOT_APPEAR"))
    #expect(!extracted.markdown.contains("color:red"))
    #expect(!extracted.markdown.contains("Top Nav Link"))
    #expect(!extracted.markdown.contains("Footer Copyright Noise"))

    // 2. Regression: core_upgrade_to_https non-NUL-terminated allowlist slice (ASan-safe) + localhost exemption
    var arenaBuf = [UInt8](repeating: 0, count: 4096)
    arenaBuf.withUnsafeMutableBufferPointer { ab in
        let arena = pw_arena_create_in_buffer(ab.baseAddress, ab.count)!
        let rawHostBytes: [UInt8] = Array("legacy.example".utf8) // intentionally NOT NUL-terminated
        rawHostBytes.withUnsafeBufferPointer { hb in
            let allowEntry = pw_str_view_t(data: hb.baseAddress?.withMemoryRebound(to: CChar.self, capacity: hb.count) { $0 }, len: hb.count)
            var out = core_https_upgrade_result_t()
            withView("http://legacy.example/path") { uv in
                #expect(core_upgrade_to_https(arena, uv, [allowEntry], 1, &out) == PW_OK)
                #expect(out.bypassed_allowlist == true)
                #expect(out.upgraded == false)
            }
            withView("http://localhost:8080/api") { lv in
                #expect(core_upgrade_to_https(arena, lv, nil, 0, &out) == PW_OK)
                #expect(out.bypassed_local == true)
                #expect(out.upgraded == false)
            }
        }
    }

    // 3. Regression: WKContentRuleList installed onto live ManagedWebSurface + reopenClosedTab excludes Relay tabs
    let coord = WebCoordinator()
    await coord.installTelemetryShieldIfNeeded()
    #expect(coord.isTelemetryShieldCompiled == true)
    let stdTab = coord.openTab(rawURL: "https://webkit.org/", isRelaySession: false)
    #expect(coord.hasInstalledShieldRuleList(for: stdTab) == true)
    await coord.closeTab(stdTab)
    let reopened = coord.reopenLastClosedTab()
    #expect(reopened != nil)

    let relayTab = coord.openTab(rawURL: "https://isolated.example/", isRelaySession: true)
    await coord.closeTab(relayTab)
    #expect(!coord.closedStandardTabURLs.contains("https://isolated.example/"))

    // 4. Regression: Chrome JSON, Safari Plist & Netscape HTML bookmark importers
    let chromeJSON = Data("""
    {"roots":{"bookmark_bar":{"type":"folder","name":"Bar","children":[{"type":"url","name":"Swift","url":"https://swift.org"}]}}}
    """.utf8)
    #expect(await coord.bookmarks.importChromeJSON(chromeJSON) == 1)
    let netscapeHTML = #"<DL><DT><A HREF="https://webkit.org">WebKit</A></DL>"#
    #expect(await coord.bookmarks.importNetscapeHTML(netscapeHTML) == 1)
    let safariDict: [String: Any] = ["Title": "Root", "Children": [["URLString": "https://apple.com", "URIDictionary": ["title": "Apple"]]]]
    let safariPlist = try PropertyListSerialization.data(fromPropertyList: safariDict, format: .binary, options: 0)
    #expect(await coord.bookmarks.importSafariPlist(safariPlist) == 1)

    // 5. Regression: MediaCoordinator full transport controls
    let media = coord.media
    _ = await media.handoff(url: "https://cdn.example.com/video.mp4", title: "Clip")
    media.stepFrame(forward: true)
    #expect(media.hudState.isPaused == true)
    media.adjustRate(delta: 0.25)
    #expect(media.hudState.playbackRate == 1.25)
    media.cycleABLoop()
    #expect(media.hudState.abLoopState == .markA)
    media.toggleMute()
    #expect(media.hudState.isMuted == true)
    media.togglePiP()
    #expect(media.hudState.isPiPActive == true)

    // 6. Regression: 100% Stream Deck search-cmd:// deep link coverage
    let deckLinks = [
        "search-cmd://nav/back", "search-cmd://nav/forward", "search-cmd://nav/reload", "search-cmd://nav/hard-reload",
        "search-cmd://ui/toggle-sidebar", "search-cmd://layout/split", "search-cmd://tab/new", "search-cmd://ui/command-palette",
        "search-cmd://tab/prev", "search-cmd://tab/next", "search-cmd://tab/close", "search-cmd://page/zap",
        "search-cmd://page/reader", "search-cmd://page/dark-mode", "search-cmd://page/export-ai-md", "search-cmd://url/clean-copy",
        "search-cmd://relay/toggle", "search-cmd://relay/new-session", "search-cmd://relay/disconnect", "search-cmd://security/dispatch-input",
        "search-cmd://security/toggle-js", "search-cmd://security/reset-tab", "search-cmd://ui/toggle-visual-mode", "search-cmd://display/toggle-lut",
        "search-cmd://tab/stash-inactive", "search-cmd://open?url=tool://dashboard", "search-cmd://session/federated-signin",
        "search-cmd://space/1", "search-cmd://space/2", "search-cmd://bookmark/quick-add", "search-cmd://bookmark/library",
        "search-cmd://bookmark/open-tag?tag=workspace", "search-cmd://media/handoff", "search-cmd://media/play-pause",
        "search-cmd://media/step-back", "search-cmd://media/step-forward", "search-cmd://media/pip", "search-cmd://media/speed-down",
        "search-cmd://media/speed?rate=1.0", "search-cmd://media/speed-up", "search-cmd://media/ab-loop", "search-cmd://media/next-chapter",
        "search-cmd://media/cycle-subtitles", "search-cmd://media/cycle-audio", "search-cmd://media/shader?preset=anime4k",
        "search-cmd://media/screenshot", "search-cmd://media/toggle-mute", "search-cmd://history/forget-domain",
        "search-cmd://shield/toggle-forgetful", "search-cmd://devtools/toggle", "search-cmd://devtools/pick-element",
        "search-cmd://devtools/responsive", "search-cmd://devtools/export-har", "search-cmd://devtools/eyedropper",
        "search-cmd://history/purge", "search-cmd://bookmark/save-all-tabs", "search-cmd://bookmark/toggle-toolbar",
        "search-cmd://bookmark/import", "search-cmd://page/find", "search-cmd://ui/focus-address", "search-cmd://ui/dismiss",
        "search-cmd://tab/duplicate", "search-cmd://tab/reopen", "search-cmd://tab/mru", "search-cmd://ui/toggle-bar-orientation",
        "search-cmd://layout/focus-left", "search-cmd://layout/focus-right", "search-cmd://page/unhide", "search-cmd://url/copy",
        "search-cmd://url/paste-go", "search-cmd://ui/history", "search-cmd://ui/downloads", "search-cmd://ui/fulltext-search",
        "search-cmd://ui/settings"
    ]
    for raw in deckLinks {
        let u = try #require(URL(string: raw))
        #expect(AutomationRouter.parseDeepLink(u) != nil, "Missing AutomationRouter handler for \(raw)")
    }
}
