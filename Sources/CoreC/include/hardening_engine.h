/* SPDX-License-Identifier: MIT */

#ifndef PRISM_CORE_HARDENING_ENGINE_H
#define PRISM_CORE_HARDENING_ENGINE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* =========================================================================
 * 1. Pure C17 Navigation, Obfuscated-IP/LAN & Download-Extension Firewall
 * ========================================================================= */

typedef enum pw_nav_verdict {
    PW_NAV_ALLOW                = 0,
    PW_NAV_BLOCK_MALFORMED      = 1,
    PW_NAV_BLOCK_SCHEME         = 2,
    PW_NAV_BLOCK_DOWNLOAD_EXT   = 3,
    PW_NAV_BLOCK_LOCAL_NETWORK  = 4,
    PW_NAV_BLOCK_INSECURE_HTTP  = 5
} pw_nav_verdict_t;

pw_nav_verdict_t pw_inspect_navigation_url(const char *url, size_t len);
pw_nav_verdict_t pw_inspect_navigation_url_ex(const char *url, size_t len, bool allow_insecure_http);

/* =========================================================================
 * 2. Real-Time Threat Monitor & Infected-JS Auto-Kill Engine
 * ========================================================================= */

typedef enum pw_threat_level {
    PW_THREAT_SAFE     = 0,
    PW_THREAT_CAUTION  = 1,
    PW_THREAT_CRITICAL = 2
} pw_threat_level_t;

typedef struct pw_threat_telemetry {
    uint32_t blocked_popups;
    uint32_t blocked_downloads;
    uint32_t blocked_lan_probes;
    uint32_t redirect_burst_count;
    bool     has_only_secure_content;
    bool     is_punycode_or_suspicious_tld;
    bool     tls_warning;
} pw_threat_telemetry_t;

typedef enum pw_js_threat_kind {
    PW_JS_THREAT_NONE                   = 0,
    PW_JS_THREAT_CRYPTOMINER            = 1,
    PW_JS_THREAT_OBFUSCATED_LOADER      = 2,
    PW_JS_THREAT_SKIMMER_OR_EXFIL       = 3,
    PW_JS_THREAT_MALVERTISING_INJECTION = 4
} pw_js_threat_kind_t;

pw_threat_level_t pw_evaluate_threat_level(const pw_threat_telemetry_t *telemetry);
bool pw_is_punycode_or_suspicious_tld(const char *host, size_t len);
bool pw_is_raw_ip_or_nonstandard_port_url(const char *url, size_t len);
pw_js_threat_kind_t pw_detect_malicious_js_signature(const char *sample, size_t len);
bool pw_should_auto_disable_js(
    pw_threat_level_t threat_level,
    const pw_threat_telemetry_t *telemetry,
    pw_js_threat_kind_t js_threat
);

/* =========================================================================
 * 3. Built-In Proxy Presets, RFC 1123 Endpoint Validator & Exit Timezone
 * ========================================================================= */

typedef enum pw_proxy_provider_id {
    PW_PROXY_PROVIDER_MULLVAD    = 0,
    PW_PROXY_PROVIDER_PROTON     = 1,
    PW_PROXY_PROVIDER_NORDVPN    = 2,
    PW_PROXY_PROVIDER_SURFSHARK  = 3,
    PW_PROXY_PROVIDER_WINDSCRIBE = 4,
    PW_PROXY_PROVIDER_COUNT      = 5
} pw_proxy_provider_id_t;

typedef enum pw_proxy_protocol {
    PW_PROXY_PROTOCOL_SOCKS5 = 0,
    PW_PROXY_PROTOCOL_HTTPS  = 1
} pw_proxy_protocol_t;

typedef struct pw_proxy_preset {
    pw_proxy_provider_id_t provider_id;
    const char            *display_name;
    const char            *default_host;
    uint16_t               default_port;
    pw_proxy_protocol_t    default_protocol;
    bool                   supports_https_connect;
    const char            *dns_filter_name;
} pw_proxy_preset_t;

bool pw_proxy_preset_get(pw_proxy_provider_id_t provider_id, pw_proxy_preset_t *out_preset);
bool pw_validate_endpoint(const char *host, uint16_t port);
const char *pw_timezone_for_proxy_provider(uint32_t provider_id);
int32_t pw_timezone_offset_minutes_for_proxy_provider(uint32_t provider_id);

/* =========================================================================
 * 4. HLS / DASH Stream Classifier & Master Playlist Variant Parser
 * ========================================================================= */

typedef enum pw_stream_kind {
    PW_STREAM_NONE         = 0,
    PW_STREAM_HLS_M3U8     = 1,
    PW_STREAM_DASH_MPD     = 2,
    PW_STREAM_DIRECT_VIDEO = 3,
    PW_STREAM_DIRECT_AUDIO = 4
} pw_stream_kind_t;

typedef struct pw_hls_variant {
    uint64_t bandwidth_bps;
    uint64_t average_bandwidth_bps;
    uint32_t width;
    uint32_t height;
    double   frame_rate;
    char     codecs[128];
} pw_hls_variant_t;

pw_stream_kind_t pw_classify_stream_url(
    const char *url,
    size_t url_len,
    const char *mime_type,
    size_t mime_len
);
bool pw_parse_hls_variant_line(
    const char *line,
    size_t line_len,
    pw_hls_variant_t *out_variant
);
double pw_estimate_stream_size_mb(uint64_t bandwidth_bps, double duration_sec);

/* =========================================================================
 * 5. Dynamic Auto-Advancing UA Camouflage & Viewport Quantizer
 * ========================================================================= */

typedef enum pw_ua_mode {
    PW_UA_SAFARI_MACOS = 0,
    PW_UA_CHROME_MACOS = 1
} pw_ua_mode_t;

typedef struct pw_quantized_viewport {
    uint32_t width;
    uint32_t height;
} pw_quantized_viewport_t;

uint32_t pw_resolve_ua_major_version(
    pw_ua_mode_t mode,
    int64_t unix_epoch_seconds,
    uint32_t override_major
);
size_t pw_build_current_user_agent(
    pw_ua_mode_t mode,
    int64_t unix_epoch_seconds,
    uint32_t override_major,
    char *out_buf,
    size_t out_cap
);
pw_ua_mode_t pw_select_ua_mode_for_host(
    const char *host,
    size_t host_len,
    uint64_t session_salt
);
pw_quantized_viewport_t pw_quantize_viewport(
    uint32_t raw_width,
    uint32_t raw_height,
    bool is_fullscreen_video
);

/* =========================================================================
 * 6. Highlight-to-Search RFC 3986 Builder & Custom Template Validator
 * ========================================================================= */

typedef enum pw_search_engine_id {
    PW_SEARCH_ENGINE_DUCKDUCKGO = 0,
    PW_SEARCH_ENGINE_BRAVE      = 1,
    PW_SEARCH_ENGINE_STARTPAGE  = 2,
    PW_SEARCH_ENGINE_KAGI       = 3,
    PW_SEARCH_ENGINE_COUNT      = 4
} pw_search_engine_id_t;

size_t pw_build_search_url(
    pw_search_engine_id_t engine,
    const char *query,
    size_t query_len,
    char *out_buf,
    size_t out_cap
);
bool pw_validate_search_template(const char *tmpl, size_t len);
size_t pw_format_custom_search_url(
    const char *tmpl,
    size_t tmpl_len,
    const char *query,
    size_t query_len,
    char *out_buf,
    size_t out_cap
);
size_t pw_extract_home_origin(
    const char *tmpl,
    size_t tmpl_len,
    char *out_origin,
    size_t out_cap
);
size_t pw_format_truncated_preview(
    const char *raw_text,
    char *out_preview,
    size_t max_chars
);

#ifdef __cplusplus
}
#endif

#endif /* PRISM_CORE_HARDENING_ENGINE_H */
