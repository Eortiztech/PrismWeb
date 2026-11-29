/* SPDX-License-Identifier: MIT */

#include "hardening_engine.h"
#include "core_engine.h"

#include <stddef.h>
#include <stdint.h>
#include <string.h>

enum {
    PW_HE_MAX_HOSTNAME_LEN = 253,
    PW_HE_MAX_LABEL_LEN    = 63,
    PW_HE_MAX_URL_LEN      = 2048
};

static const pw_proxy_preset_t k_proxy_presets[PW_PROXY_PROVIDER_COUNT] = {
    [PW_PROXY_PROVIDER_MULLVAD] = {
        .provider_id = PW_PROXY_PROVIDER_MULLVAD,
        .display_name = "Mullvad",
        .default_host = "socks5.relays.mullvad.net",
        .default_port = 1080u,
        .default_protocol = PW_PROXY_PROTOCOL_SOCKS5,
        .supports_https_connect = false,
        .dns_filter_name = "Mullvad DNS Blockers"
    },
    [PW_PROXY_PROVIDER_PROTON] = {
        .provider_id = PW_PROXY_PROVIDER_PROTON,
        .display_name = "Proton VPN",
        .default_host = "us.socks.protonvpn.net",
        .default_port = 1080u,
        .default_protocol = PW_PROXY_PROTOCOL_SOCKS5,
        .supports_https_connect = false,
        .dns_filter_name = "Proton NetShield"
    },
    [PW_PROXY_PROVIDER_NORDVPN] = {
        .provider_id = PW_PROXY_PROVIDER_NORDVPN,
        .display_name = "NordVPN",
        .default_host = "us.socks.nordhold.net",
        .default_port = 1080u,
        .default_protocol = PW_PROXY_PROTOCOL_SOCKS5,
        .supports_https_connect = false,
        .dns_filter_name = "NordVPN Threat Protection"
    },
    [PW_PROXY_PROVIDER_SURFSHARK] = {
        .provider_id = PW_PROXY_PROVIDER_SURFSHARK,
        .display_name = "Surfshark",
        .default_host = "us-nyc.prod.surfshark.com",
        .default_port = 1080u,
        .default_protocol = PW_PROXY_PROTOCOL_SOCKS5,
        .supports_https_connect = true,
        .dns_filter_name = "Surfshark CleanWeb"
    },
    [PW_PROXY_PROVIDER_WINDSCRIBE] = {
        .provider_id = PW_PROXY_PROVIDER_WINDSCRIBE,
        .display_name = "Windscribe",
        .default_host = "us-central.windscribe.com",
        .default_port = 1080u,
        .default_protocol = PW_PROXY_PROTOCOL_SOCKS5,
        .supports_https_connect = true,
        .dns_filter_name = "Windscribe R.O.B.E.R.T."
    }
};

static bool he_is_alpha(unsigned char ch) {
    return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z');
}

static bool he_is_digit(unsigned char ch) {
    return ch >= '0' && ch <= '9';
}

static bool he_is_alnum(unsigned char ch) {
    return he_is_alpha(ch) || he_is_digit(ch);
}

static unsigned char he_lower(unsigned char ch) {
    return (ch >= 'A' && ch <= 'Z') ? (unsigned char)(ch + ('a' - 'A')) : ch;
}

static size_t he_strnlen(const char *s, size_t max_len) {
    size_t n = 0u;
    while (n < max_len && s[n] != '\0') {
        n++;
    }
    return n;
}

static bool he_has_prefix_ci(const char *s, size_t len, const char *prefix) {
    size_t plen = strlen(prefix);
    if (len < plen) {
        return false;
    }
    for (size_t i = 0u; i < plen; i++) {
        if (he_lower((unsigned char)s[i]) != he_lower((unsigned char)prefix[i])) {
            return false;
        }
    }
    return true;
}

static bool he_equals_ci(const char *s, size_t len, const char *lit) {
    size_t llen = strlen(lit);
    return len == llen && he_has_prefix_ci(s, len, lit);
}

static bool he_has_suffix_ci(const char *s, size_t len, const char *suffix) {
    size_t slen = strlen(suffix);
    if (len < slen) {
        return false;
    }
    const char *tail = s + (len - slen);
    for (size_t i = 0u; i < slen; i++) {
        if (he_lower((unsigned char)tail[i]) != he_lower((unsigned char)suffix[i])) {
            return false;
        }
    }
    return true;
}

static bool he_contains_ci(const char *hay, size_t hay_len, const char *needle) {
    if (hay == NULL || needle == NULL) {
        return false;
    }
    size_t nlen = strlen(needle);
    if (nlen == 0u || nlen > hay_len) {
        return false;
    }
    size_t limit = hay_len - nlen;
    for (size_t i = 0u; i <= limit; i++) {
        bool match = true;
        for (size_t j = 0u; j < nlen; j++) {
            if (he_lower((unsigned char)hay[i + j]) != he_lower((unsigned char)needle[j])) {
                match = false;
                break;
            }
        }
        if (match) {
            return true;
        }
    }
    return false;
}

/* --- IPv4 / Obfuscated IPv4 / IPv6 Parsers --- */

static bool he_parse_ipv4_octets(const char *host, size_t len, uint8_t out[4]) {
    if (host == NULL || len < 7u || len > 15u) {
        return false;
    }
    size_t oct = 0u;
    size_t i = 0u;
    while (i < len) {
        if (oct >= 4u) {
            return false;
        }
        size_t digits = 0u;
        uint32_t val = 0u;
        if (host[i] == '0' && (i + 1u < len) && host[i + 1u] != '.') {
            return false;
        }
        while (i < len && host[i] != '.') {
            unsigned char ch = (unsigned char)host[i];
            if (!he_is_digit(ch) || digits >= 3u) {
                return false;
            }
            val = (val * 10u) + (uint32_t)(ch - '0');
            digits++;
            i++;
        }
        if (digits == 0u || val > 255u) {
            return false;
        }
        out[oct++] = (uint8_t)val;
        if (i < len) {
            if (host[i] != '.') {
                return false;
            }
            i++;
            if (i == len) {
                return false;
            }
        }
    }
    return oct == 4u;
}

static bool he_parse_ipv4_part(const char *part, size_t len, uint32_t *out_val) {
    if (part == NULL || len == 0u || len > 16u || out_val == NULL) {
        return false;
    }
    uint64_t val = 0u;
    size_t i = 0u;
    uint32_t base = 10u;
    if (len >= 2u && part[0] == '0' && (part[1] == 'x' || part[1] == 'X')) {
        base = 16u;
        i = 2u;
        if (i == len) {
            return false;
        }
    } else if (len >= 2u && part[0] == '0') {
        base = 8u;
        i = 1u;
    }
    for (; i < len; i++) {
        unsigned char ch = (unsigned char)part[i];
        uint32_t d = 0u;
        if (base == 8u) {
            if (ch < '0' || ch > '7') return false;
            d = (uint32_t)(ch - '0');
        } else if (base == 10u) {
            if (ch < '0' || ch > '9') return false;
            d = (uint32_t)(ch - '0');
        } else {
            if (ch >= '0' && ch <= '9') d = (uint32_t)(ch - '0');
            else if (ch >= 'a' && ch <= 'f') d = (uint32_t)(ch - 'a' + 10);
            else if (ch >= 'A' && ch <= 'F') d = (uint32_t)(ch - 'A' + 10);
            else return false;
        }
        val = (val * (uint64_t)base) + (uint64_t)d;
        if (val > 0xFFFFFFFFULL) {
            return false;
        }
    }
    *out_val = (uint32_t)val;
    return true;
}

static bool he_parse_obfuscated_ipv4(const char *host, size_t len, uint8_t out[4]) {
    if (host == NULL || len == 0u || len > 64u || host[0] == '.' || host[len - 1u] == '.') {
        return false;
    }
    uint32_t parts[4] = {0u, 0u, 0u, 0u};
    size_t count = 0u;
    size_t i = 0u;
    while (i < len) {
        if (count >= 4u) return false;
        size_t s = i;
        while (i < len && host[i] != '.') i++;
        if (i == s || !he_parse_ipv4_part(host + s, i - s, &parts[count])) return false;
        count++;
        if (i < len && host[i] == '.') i++;
    }
    uint32_t addr = 0u;
    switch (count) {
    case 1u:
        addr = parts[0];
        break;
    case 2u:
        if (parts[0] > 0xFFu || parts[1] > 0xFFFFFFu) return false;
        addr = (parts[0] << 24) | parts[1];
        break;
    case 3u:
        if (parts[0] > 0xFFu || parts[1] > 0xFFu || parts[2] > 0xFFFFu) return false;
        addr = (parts[0] << 24) | (parts[1] << 16) | parts[2];
        break;
    case 4u:
        if (parts[0] > 0xFFu || parts[1] > 0xFFu || parts[2] > 0xFFu || parts[3] > 0xFFu) return false;
        addr = (parts[0] << 24) | (parts[1] << 16) | (parts[2] << 8) | parts[3];
        break;
    default:
        return false;
    }
    out[0] = (uint8_t)((addr >> 24) & 0xFFu);
    out[1] = (uint8_t)((addr >> 16) & 0xFFu);
    out[2] = (uint8_t)((addr >> 8) & 0xFFu);
    out[3] = (uint8_t)(addr & 0xFFu);
    return true;
}

static bool he_is_private_ipv4(const uint8_t o[4]) {
    if (o[0] == 0u || o[0] == 10u || o[0] == 127u || o[0] >= 224u) return true;
    if (o[0] == 100u && o[1] >= 64u && o[1] <= 127u) return true;
    if (o[0] == 169u && o[1] == 254u) return true;
    if (o[0] == 172u && o[1] >= 16u && o[1] <= 31u) return true;
    if (o[0] == 192u && o[1] == 0u && o[2] == 0u) return true;
    if (o[0] == 192u && o[1] == 168u) return true;
    if (o[0] == 198u && (o[1] == 18u || o[1] == 19u)) return true;
    return false;
}

static int he_hex_val(unsigned char ch) {
    if (ch >= '0' && ch <= '9') return (int)(ch - '0');
    if (ch >= 'a' && ch <= 'f') return (int)(ch - 'a' + 10);
    if (ch >= 'A' && ch <= 'F') return (int)(ch - 'A' + 10);
    return -1;
}

static bool he_parse_ipv6(const char *addr, size_t len, uint8_t out[16]) {
    if (addr == NULL || len < 2u || len > 45u) return false;
    uint16_t head[8] = {0};
    uint16_t tail[8] = {0};
    size_t hc = 0u, tc = 0u, i = 0u;
    bool dbl = false;
    if (addr[0] == ':') {
        if (len < 2u || addr[1] != ':') return false;
        dbl = true;
        i = 2u;
    }
    while (i < len) {
        bool has_dot = false;
        for (size_t j = i; j < len; j++) {
            if (addr[j] == '.') { has_dot = true; break; }
            if (addr[j] == ':') break;
        }
        if (has_dot) {
            uint8_t v4[4];
            if (!he_parse_ipv4_octets(addr + i, len - i, v4)) return false;
            uint16_t hi = (uint16_t)(((uint16_t)v4[0] << 8) | (uint16_t)v4[1]);
            uint16_t lo = (uint16_t)(((uint16_t)v4[2] << 8) | (uint16_t)v4[3]);
            if (dbl) {
                if (tc + 2u > 8u) return false;
                tail[tc++] = hi;
                tail[tc++] = lo;
            } else {
                if (hc + 2u > 8u) return false;
                head[hc++] = hi;
                head[hc++] = lo;
            }
            break;
        }
        size_t digits = 0u;
        uint32_t grp = 0u;
        while (i < len && addr[i] != ':') {
            int hv = he_hex_val((unsigned char)addr[i]);
            if (hv < 0 || digits >= 4u) return false;
            grp = (grp << 4) | (uint32_t)hv;
            digits++;
            i++;
        }
        if (digits == 0u) return false;
        if (dbl) {
            if (tc >= 8u) return false;
            tail[tc++] = (uint16_t)grp;
        } else {
            if (hc >= 8u) return false;
            head[hc++] = (uint16_t)grp;
        }
        if (i < len) {
            if (addr[i] != ':') return false;
            i++;
            if (i == len) return false;
            if (addr[i] == ':') {
                if (dbl) return false;
                dbl = true;
                i++;
            }
        }
    }
    if (dbl ? (hc + tc >= 8u) : (hc != 8u)) return false;
    uint16_t groups[8] = {0};
    for (size_t k = 0u; k < hc; k++) groups[k] = head[k];
    size_t ts = 8u - tc;
    for (size_t k = 0u; k < tc; k++) groups[ts + k] = tail[k];
    for (size_t k = 0u; k < 8u; k++) {
        out[k * 2u] = (uint8_t)(groups[k] >> 8);
        out[k * 2u + 1u] = (uint8_t)(groups[k] & 0xFFu);
    }
    return true;
}

static bool he_is_private_ipv6(const uint8_t b[16]) {
    bool zero15 = true;
    for (size_t i = 0u; i < 15u; i++) {
        if (b[i] != 0u) { zero15 = false; break; }
    }
    if (zero15 && (b[15] == 0u || b[15] == 1u)) return true;
    if ((b[0] & 0xFEu) == 0xFCu) return true;
    if (b[0] == 0xFEu && ((b[1] & 0xC0u) == 0x80u || (b[1] & 0xC0u) == 0xC0u)) return true;
    if (b[0] == 0xFFu) return true;
    if (b[0] == 0x00u && b[1] == 0x64u && b[2] == 0xFFu && b[3] == 0x9Bu &&
        b[4] == 0u && b[5] == 0u && b[6] == 0u && b[7] == 0u &&
        b[8] == 0u && b[9] == 0u && b[10] == 0u && b[11] == 0u) {
        uint8_t v4[4] = {b[12], b[13], b[14], b[15]};
        return he_is_private_ipv4(v4);
    }
    bool mapped = true;
    for (size_t i = 0u; i < 10u; i++) {
        if (b[i] != 0u) { mapped = false; break; }
    }
    if (mapped && b[10] == 0xFFu && b[11] == 0xFFu) {
        uint8_t v4[4] = {b[12], b[13], b[14], b[15]};
        return he_is_private_ipv4(v4);
    }
    return false;
}

static bool he_validate_host_slice(const char *host, size_t len) {
    if (host == NULL || len == 0u || len > PW_HE_MAX_HOSTNAME_LEN) return false;
    bool all_dd = true;
    for (size_t i = 0u; i < len; i++) {
        unsigned char ch = (unsigned char)host[i];
        if (!he_is_digit(ch) && ch != '.') { all_dd = false; break; }
    }
    if (all_dd) {
        uint8_t oct[4];
        return he_parse_ipv4_octets(host, len, oct);
    }
    if (host[0] == '.' || host[len - 1u] == '.') return false;
    size_t llen = 0u, lcnt = 0u;
    bool all_digits = true;
    for (size_t i = 0u; i <= len; i++) {
        bool end = (i == len) || (host[i] == '.');
        if (end) {
            if (llen == 0u || llen > PW_HE_MAX_LABEL_LEN || host[i - 1u] == '-') return false;
            lcnt++;
            if (i == len && lcnt > 1u && all_digits) return false;
            llen = 0u;
            all_digits = true;
            continue;
        }
        unsigned char ch = (unsigned char)host[i];
        if (llen == 0u ? !he_is_alnum(ch) : (!he_is_alnum(ch) && ch != '-')) return false;
        if (!he_is_digit(ch)) all_digits = false;
        llen++;
    }
    return lcnt >= 1u;
}

static bool he_is_local_or_lan_host(const char *host, size_t len, bool is_ipv6) {
    if (host == NULL || len == 0u) return true;
    if (is_ipv6) {
        uint8_t v6[16];
        return !he_parse_ipv6(host, len, v6) || he_is_private_ipv6(v6);
    }
    if (he_equals_ci(host, len, "localhost") ||
        he_has_suffix_ci(host, len, ".localhost") ||
        he_equals_ci(host, len, "local") ||
        he_has_suffix_ci(host, len, ".local")) {
        return true;
    }
    uint8_t v4[4];
    if (he_parse_ipv4_octets(host, len, v4) || he_parse_obfuscated_ipv4(host, len, v4)) {
        return he_is_private_ipv4(v4);
    }
    return false;
}

static bool he_has_blocked_download_ext(const char *path, size_t len) {
    static const char *const k_exts[] = {
        ".dmg", ".pkg", ".zip", ".exe", ".sh", ".app", ".iso", ".torrent"
    };
    size_t eff = len;
    while (eff > 0u && path[eff - 1u] == '/') eff--;
    if (eff == 0u) return false;
    for (size_t i = 0u; i < (sizeof(k_exts) / sizeof(k_exts[0])); i++) {
        if (he_has_suffix_ci(path, eff, k_exts[i])) return true;
    }
    return false;
}

static bool he_parse_authority(
    const char *auth,
    size_t rem,
    const char **out_host,
    size_t *out_host_len,
    bool *out_is_ipv6,
    const char **out_path,
    size_t *out_path_len
) {
    size_t alen = 0u;
    while (alen < rem && auth[alen] != '/' && auth[alen] != '?' && auth[alen] != '#') {
        if (auth[alen] == '@') return false;
        alen++;
    }
    if (alen == 0u) return false;
    const char *hs = auth;
    size_t hlen = 0u;
    bool is_v6 = false;
    const char *colon = NULL;
    if (auth[0] == '[') {
        const char *rb = NULL;
        for (size_t i = 1u; i < alen; i++) {
            if (auth[i] == ']') { rb = auth + i; break; }
        }
        if (rb == NULL) return false;
        hs = auth + 1u;
        hlen = (size_t)(rb - hs);
        is_v6 = true;
        uint8_t v6[16];
        if (!he_parse_ipv6(hs, hlen, v6)) return false;
        if (rb + 1 < auth + alen) {
            if (*(rb + 1) != ':') return false;
            colon = rb + 1;
        }
    } else {
        for (size_t i = 0u; i < alen; i++) {
            if (auth[i] == ':') {
                if (colon != NULL) return false;
                colon = auth + i;
            }
        }
        hlen = (colon != NULL) ? (size_t)(colon - auth) : alen;
        uint8_t obf[4];
        if (!he_validate_host_slice(auth, hlen) && !he_parse_obfuscated_ipv4(auth, hlen, obf)) {
            return false;
        }
    }
    if (colon != NULL) {
        const char *ps = colon + 1;
        size_t plen = (size_t)((auth + alen) - ps);
        if (plen == 0u || plen > 5u) return false;
        uint32_t pv = 0u;
        for (size_t i = 0u; i < plen; i++) {
            unsigned char ch = (unsigned char)ps[i];
            if (!he_is_digit(ch)) return false;
            pv = (pv * 10u) + (uint32_t)(ch - '0');
        }
        if (pv == 0u || pv > 65535u) return false;
    }
    const char *path_s = auth + alen;
    size_t path_l = 0u;
    if (alen < rem && auth[alen] == '/') {
        while (alen + path_l < rem && auth[alen + path_l] != '?' && auth[alen + path_l] != '#') {
            path_l++;
        }
    }
    if (out_host) *out_host = hs;
    if (out_host_len) *out_host_len = hlen;
    if (out_is_ipv6) *out_is_ipv6 = is_v6;
    if (out_path) *out_path = path_s;
    if (out_path_len) *out_path_len = path_l;
    return true;
}

/* =========================================================================
 * 1. Navigation Firewall Implementation
 * ========================================================================= */

pw_nav_verdict_t pw_inspect_navigation_url_ex(const char *url, size_t len, bool allow_insecure_http) {
    if (url == NULL || len == 0u || len > PW_HE_MAX_URL_LEN) return PW_NAV_BLOCK_MALFORMED;
    for (size_t i = 0u; i < len; i++) {
        unsigned char ch = (unsigned char)url[i];
        if (ch == '\0' || ch <= 0x20u || ch == 0x7Fu) return PW_NAV_BLOCK_MALFORMED;
    }
    if (he_equals_ci(url, len, "about:blank") || he_equals_ci(url, len, "about:dashboard")) {
        return PW_NAV_ALLOW;
    }
    if (he_has_prefix_ci(url, len, "blob:")) {
        const char *inner = url + 5u;
        size_t ilen = len - 5u;
        if (ilen == 0u) return PW_NAV_BLOCK_MALFORMED;
        if (he_has_prefix_ci(inner, ilen, "null/")) {
            if (ilen <= 5u) return PW_NAV_BLOCK_MALFORMED;
            return he_has_blocked_download_ext(inner + 4u, ilen - 4u)
                ? PW_NAV_BLOCK_DOWNLOAD_EXT : PW_NAV_ALLOW;
        }
        size_t slen = 0u;
        bool is_http = false;
        if (he_has_prefix_ci(inner, ilen, "https://")) slen = 8u;
        else if (he_has_prefix_ci(inner, ilen, "http://")) { slen = 7u; is_http = true; }
        else return PW_NAV_BLOCK_SCHEME;

        const char *hs = NULL, *ps = NULL;
        size_t hl = 0u, pl = 0u;
        bool is_v6 = false;
        if (!he_parse_authority(inner + slen, ilen - slen, &hs, &hl, &is_v6, &ps, &pl)) {
            return PW_NAV_BLOCK_MALFORMED;
        }
        if (he_is_local_or_lan_host(hs, hl, is_v6)) return PW_NAV_BLOCK_LOCAL_NETWORK;
        if (is_http && !allow_insecure_http) return PW_NAV_BLOCK_INSECURE_HTTP;
        if (he_has_blocked_download_ext(ps, pl)) return PW_NAV_BLOCK_DOWNLOAD_EXT;
        return PW_NAV_ALLOW;
    }

    size_t slen = 0u;
    bool is_http = false;
    if (he_has_prefix_ci(url, len, "https://")) slen = 8u;
    else if (he_has_prefix_ci(url, len, "http://")) { slen = 7u; is_http = true; }
    else return PW_NAV_BLOCK_SCHEME;

    const char *hs = NULL, *ps = NULL;
    size_t hl = 0u, pl = 0u;
    bool is_v6 = false;
    if (!he_parse_authority(url + slen, len - slen, &hs, &hl, &is_v6, &ps, &pl)) {
        return PW_NAV_BLOCK_MALFORMED;
    }
    if (he_is_local_or_lan_host(hs, hl, is_v6)) return PW_NAV_BLOCK_LOCAL_NETWORK;
    if (is_http && !allow_insecure_http) return PW_NAV_BLOCK_INSECURE_HTTP;
    if (he_has_blocked_download_ext(ps, pl)) return PW_NAV_BLOCK_DOWNLOAD_EXT;
    return PW_NAV_ALLOW;
}

pw_nav_verdict_t pw_inspect_navigation_url(const char *url, size_t len) {
    return pw_inspect_navigation_url_ex(url, len, false);
}

/* =========================================================================
 * 2. Threat Monitor & JS Signature Inspector
 * ========================================================================= */

pw_threat_level_t pw_evaluate_threat_level(const pw_threat_telemetry_t *t) {
    if (t == NULL) return PW_THREAT_CRITICAL;
    if (t->blocked_downloads > 0u ||
        t->blocked_lan_probes > 0u ||
        t->tls_warning ||
        t->redirect_burst_count >= 3u) {
        return PW_THREAT_CRITICAL;
    }
    if (!t->has_only_secure_content ||
        t->is_punycode_or_suspicious_tld ||
        t->blocked_popups >= 2u) {
        return PW_THREAT_CAUTION;
    }
    return PW_THREAT_SAFE;
}

bool pw_is_punycode_or_suspicious_tld(const char *host, size_t len) {
    if (host == NULL || len == 0u || len > PW_HE_MAX_HOSTNAME_LEN) return false;
    size_t i = 0u;
    while (i < len) {
        size_t s = i;
        while (i < len && host[i] != '.') i++;
        if ((i - s) >= 4u && he_has_prefix_ci(host + s, i - s, "xn--")) return true;
        if (i < len && host[i] == '.') i++;
    }
    static const char *const k_tlds[] = {
        ".zip", ".mov", ".tk", ".ml", ".ga", ".cf",
        ".gq", ".click", ".top", ".xyz", ".icu", ".buzz"
    };
    for (size_t k = 0u; k < (sizeof(k_tlds) / sizeof(k_tlds[0])); k++) {
        if (he_has_suffix_ci(host, len, k_tlds[k])) return true;
    }
    return false;
}

bool pw_is_raw_ip_or_nonstandard_port_url(const char *url, size_t len) {
    if (url == NULL || len == 0u || len > PW_HE_MAX_URL_LEN) return false;
    size_t slen = 0u;
    if (he_has_prefix_ci(url, len, "https://")) slen = 8u;
    else if (he_has_prefix_ci(url, len, "http://")) slen = 7u;
    else return false;

    const char *auth = url + slen;
    size_t rem = len - slen;
    const char *hs = NULL;
    size_t hl = 0u;
    bool is_v6 = false;
    if (!he_parse_authority(auth, rem, &hs, &hl, &is_v6, NULL, NULL)) return false;
    if (is_v6) return true;
    uint8_t v4[4];
    if (he_parse_ipv4_octets(hs, hl, v4) || he_parse_obfuscated_ipv4(hs, hl, v4)) return true;

    size_t alen = 0u;
    while (alen < rem && auth[alen] != '/' && auth[alen] != '?' && auth[alen] != '#') alen++;
    const char *colon = NULL;
    for (size_t i = 0u; i < alen; i++) {
        if (auth[i] == ':') { colon = auth + i; break; }
    }
    if (colon == NULL) return false;
    const char *ps = colon + 1;
    size_t plen = (size_t)((auth + alen) - ps);
    uint32_t pv = 0u;
    for (size_t i = 0u; i < plen; i++) {
        pv = (pv * 10u) + (uint32_t)((unsigned char)ps[i] - '0');
    }
    return pv != 80u && pv != 443u;
}

pw_js_threat_kind_t pw_detect_malicious_js_signature(const char *sample, size_t len) {
    if (sample == NULL || len == 0u) return PW_JS_THREAT_NONE;
    size_t blen = len > 65536u ? 65536u : len;

    static const char *const k_miners[] = {
        "coinhive", "coin-hive", "authedmine", "cryptoloot", "crypto-loot",
        "webminepool", "monerominer", "minero.cc", "jsecoin", "wasm-miner"
    };
    for (size_t i = 0u; i < (sizeof(k_miners) / sizeof(k_miners[0])); i++) {
        if (he_contains_ci(sample, blen, k_miners[i])) return PW_JS_THREAT_CRYPTOMINER;
    }

    static const char *const k_obf[] = {
        "eval(atob(", "eval(unescape(", "eval(function(p,a,c,k,e,",
        "function(atob(", "new function(atob(", "document.write(unescape(", "document.write(atob("
    };
    for (size_t i = 0u; i < (sizeof(k_obf) / sizeof(k_obf[0])); i++) {
        if (he_contains_ci(sample, blen, k_obf[i])) return PW_JS_THREAT_OBFUSCATED_LOADER;
    }
    if (he_contains_ci(sample, blen, "fromcharcode(") && he_contains_ci(sample, blen, "eval(")) {
        return PW_JS_THREAT_OBFUSCATED_LOADER;
    }

    static const char *const k_skim[] = {
        "keylogger", "exfil-raw-ip", "skimmer-detected",
        "javascript:eval(", "data:text/javascript", "data:application/javascript"
    };
    for (size_t i = 0u; i < (sizeof(k_skim) / sizeof(k_skim[0])); i++) {
        if (he_contains_ci(sample, blen, k_skim[i])) return PW_JS_THREAT_SKIMMER_OR_EXFIL;
    }

    static const char *const k_malv[] = {
        "popads.net", "popcash.net", "propellerads.com", "exoclick.com",
        "adsterra.com", "onclickads.net", "hilltopads.net", "popunder", "clickunder"
    };
    for (size_t i = 0u; i < (sizeof(k_malv) / sizeof(k_malv[0])); i++) {
        if (he_contains_ci(sample, blen, k_malv[i])) return PW_JS_THREAT_MALVERTISING_INJECTION;
    }
    return PW_JS_THREAT_NONE;
}

bool pw_should_auto_disable_js(
    pw_threat_level_t threat_level,
    const pw_threat_telemetry_t *t,
    pw_js_threat_kind_t js_threat
) {
    if (js_threat != PW_JS_THREAT_NONE || threat_level == PW_THREAT_CRITICAL) return true;
    if (t != NULL) {
        if (t->blocked_downloads > 0u ||
            t->blocked_lan_probes > 0u ||
            t->tls_warning ||
            t->redirect_burst_count >= 3u ||
            t->blocked_popups >= 2u) {
            return true;
        }
    }
    return false;
}

/* =========================================================================
 * 3. Proxy Presets, Endpoint Validator & Exit Timezone
 * ========================================================================= */

bool pw_proxy_preset_get(pw_proxy_provider_id_t provider_id, pw_proxy_preset_t *out_preset) {
    if (out_preset == NULL || (uint32_t)provider_id >= (uint32_t)PW_PROXY_PROVIDER_COUNT) {
        return false;
    }
    *out_preset = k_proxy_presets[provider_id];
    return true;
}

bool pw_validate_endpoint(const char *host, uint16_t port) {
    if (host == NULL || port == 0u) return false;
    size_t len = he_strnlen(host, PW_HE_MAX_HOSTNAME_LEN + 1u);
    if (len == 0u || len > PW_HE_MAX_HOSTNAME_LEN) return false;
    return he_validate_host_slice(host, len);
}

const char *pw_timezone_for_proxy_provider(uint32_t provider_id) {
    switch (provider_id) {
    case (uint32_t)PW_PROXY_PROVIDER_PROTON:
    case (uint32_t)PW_PROXY_PROVIDER_NORDVPN:
    case (uint32_t)PW_PROXY_PROVIDER_SURFSHARK:
        return "America/New_York";
    case (uint32_t)PW_PROXY_PROVIDER_WINDSCRIBE:
        return "America/Chicago";
    case (uint32_t)PW_PROXY_PROVIDER_MULLVAD:
    default:
        return "UTC";
    }
}

int32_t pw_timezone_offset_minutes_for_proxy_provider(uint32_t provider_id) {
    switch (provider_id) {
    case (uint32_t)PW_PROXY_PROVIDER_PROTON:
    case (uint32_t)PW_PROXY_PROVIDER_NORDVPN:
    case (uint32_t)PW_PROXY_PROVIDER_SURFSHARK:
        return 300;
    case (uint32_t)PW_PROXY_PROVIDER_WINDSCRIBE:
        return 360;
    case (uint32_t)PW_PROXY_PROVIDER_MULLVAD:
    default:
        return 0;
    }
}

/* =========================================================================
 * 4. HLS / DASH Stream Classifier & Master Variant Parser
 * ========================================================================= */

static size_t he_trim_mime(const char *mime, size_t mlen, const char **out_start) {
    if (mime == NULL || mlen == 0u) { *out_start = NULL; return 0u; }
    size_t s = 0u;
    while (s < mlen && (mime[s] == ' ' || mime[s] == '\t')) s++;
    size_t e = s;
    while (e < mlen && mime[e] != ';') e++;
    while (e > s && (mime[e - 1u] == ' ' || mime[e - 1u] == '\t')) e--;
    *out_start = mime + s;
    return e - s;
}

pw_stream_kind_t pw_classify_stream_url(
    const char *url,
    size_t url_len,
    const char *mime_type,
    size_t mime_len
) {
    if (url == NULL || url_len == 0u || url_len > PW_HE_MAX_URL_LEN) return PW_STREAM_NONE;
    bool is_https = he_has_prefix_ci(url, url_len, "https://");
    bool is_http = !is_https && he_has_prefix_ci(url, url_len, "http://");
    if (!is_https && !is_http) return PW_STREAM_NONE;

    pw_nav_verdict_t v = pw_inspect_navigation_url_ex(url, url_len, is_http);
    if (v != PW_NAV_ALLOW) return PW_STREAM_NONE;

    const char *mc = NULL;
    size_t ml = he_trim_mime(mime_type, mime_len, &mc);
    if (mc != NULL && ml > 0u) {
        if (he_equals_ci(mc, ml, "application/vnd.apple.mpegurl") ||
            he_equals_ci(mc, ml, "application/x-mpegurl") ||
            he_equals_ci(mc, ml, "audio/mpegurl") ||
            he_equals_ci(mc, ml, "audio/x-mpegurl")) return PW_STREAM_HLS_M3U8;
        if (he_equals_ci(mc, ml, "application/dash+xml")) return PW_STREAM_DASH_MPD;
        if (he_equals_ci(mc, ml, "video/mp4") || he_equals_ci(mc, ml, "video/webm") ||
            he_equals_ci(mc, ml, "video/quicktime") || he_equals_ci(mc, ml, "video/x-m4v") ||
            he_equals_ci(mc, ml, "video/x-matroska")) return PW_STREAM_DIRECT_VIDEO;
        if (he_equals_ci(mc, ml, "audio/mpeg") || he_equals_ci(mc, ml, "audio/mp4") ||
            he_equals_ci(mc, ml, "audio/x-m4a") || he_equals_ci(mc, ml, "audio/aac") ||
            he_equals_ci(mc, ml, "audio/ogg") || he_equals_ci(mc, ml, "audio/flac") ||
            he_equals_ci(mc, ml, "audio/webm")) return PW_STREAM_DIRECT_AUDIO;
    }

    size_t ps = is_https ? 8u : 7u;
    while (ps < url_len && url[ps] != '/' && url[ps] != '?' && url[ps] != '#') ps++;
    if (ps >= url_len || url[ps] != '/') return PW_STREAM_NONE;
    size_t pe = ps;
    while (pe < url_len && url[pe] != '?' && url[pe] != '#') pe++;
    const char *path = url + ps;
    size_t pl = pe - ps;

    if (he_has_suffix_ci(path, pl, ".m3u8")) return PW_STREAM_HLS_M3U8;
    if (he_has_suffix_ci(path, pl, ".mpd")) return PW_STREAM_DASH_MPD;
    if (he_has_suffix_ci(path, pl, ".mp4") || he_has_suffix_ci(path, pl, ".webm") ||
        he_has_suffix_ci(path, pl, ".mov") || he_has_suffix_ci(path, pl, ".m4v")) {
        return PW_STREAM_DIRECT_VIDEO;
    }
    if (he_has_suffix_ci(path, pl, ".mp3") || he_has_suffix_ci(path, pl, ".m4a") ||
        he_has_suffix_ci(path, pl, ".aac") || he_has_suffix_ci(path, pl, ".ogg") ||
        he_has_suffix_ci(path, pl, ".flac")) {
        return PW_STREAM_DIRECT_AUDIO;
    }
    return PW_STREAM_NONE;
}

static bool he_parse_u64(const char *s, size_t len, uint64_t *out_val) {
    if (s == NULL || len == 0u || out_val == NULL) return false;
    uint64_t acc = 0u;
    for (size_t i = 0u; i < len; i++) {
        unsigned char ch = (unsigned char)s[i];
        if (!he_is_digit(ch)) return false;
        uint64_t d = (uint64_t)(ch - '0');
        if (acc > (UINT64_MAX - d) / 10u) return false;
        acc = (acc * 10u) + d;
    }
    *out_val = acc;
    return true;
}

static bool he_parse_double(const char *s, size_t len, double *out_val) {
    if (s == NULL || len == 0u || out_val == NULL) return false;
    double whole = 0.0, frac = 0.0, scale = 0.1;
    bool dot = false, any = false;
    for (size_t i = 0u; i < len; i++) {
        unsigned char ch = (unsigned char)s[i];
        if (ch == '.') {
            if (dot) return false;
            dot = true;
            continue;
        }
        if (!he_is_digit(ch)) return false;
        any = true;
        double d = (double)(ch - '0');
        if (!dot) whole = (whole * 10.0) + d;
        else { frac += d * scale; scale *= 0.1; }
    }
    if (!any) return false;
    *out_val = whole + frac;
    return true;
}

bool pw_parse_hls_variant_line(
    const char *line,
    size_t line_len,
    pw_hls_variant_t *out_variant
) {
    if (line == NULL || line_len == 0u || out_variant == NULL) return false;
    memset(out_variant, 0, sizeof(*out_variant));
    size_t s = 0u;
    while (s < line_len && (line[s] == ' ' || line[s] == '\t' || line[s] == '\r' || line[s] == '\n')) s++;
    size_t e = line_len;
    while (e > s && (line[e - 1u] == ' ' || line[e - 1u] == '\t' || line[e - 1u] == '\r' || line[e - 1u] == '\n')) e--;

    const char *prefix = "#EXT-X-STREAM-INF:";
    size_t plen = 18u;
    if ((e - s) <= plen || !he_has_prefix_ci(line + s, e - s, prefix)) return false;

    size_t pos = s + plen;
    while (pos < e) {
        while (pos < e && (line[pos] == ',' || line[pos] == ' ' || line[pos] == '\t')) pos++;
        if (pos >= e) break;
        size_t ks = pos;
        while (pos < e && line[pos] != '=' && line[pos] != ',') pos++;
        size_t kl = pos - ks;
        if (pos >= e || line[pos] != '=') {
            while (pos < e && line[pos] != ',') pos++;
            continue;
        }
        pos++;
        size_t vs = pos, vl = 0u;
        if (pos < e && line[pos] == '"') {
            pos++;
            vs = pos;
            while (pos < e && line[pos] != '"') pos++;
            vl = pos - vs;
            if (pos < e && line[pos] == '"') pos++;
            while (pos < e && line[pos] != ',') pos++;
        } else {
            while (pos < e && line[pos] != ',') pos++;
            vl = pos - vs;
            while (vl > 0u && (line[vs + vl - 1u] == ' ' || line[vs + vl - 1u] == '\t')) vl--;
        }
        const char *key = line + ks;
        const char *val = line + vs;
        if (he_equals_ci(key, kl, "BANDWIDTH")) {
            uint64_t bw = 0u;
            if (he_parse_u64(val, vl, &bw)) out_variant->bandwidth_bps = bw;
        } else if (he_equals_ci(key, kl, "AVERAGE-BANDWIDTH")) {
            uint64_t abw = 0u;
            if (he_parse_u64(val, vl, &abw)) out_variant->average_bandwidth_bps = abw;
        } else if (he_equals_ci(key, kl, "RESOLUTION")) {
            size_t sep = 0u;
            while (sep < vl && val[sep] != 'x' && val[sep] != 'X') sep++;
            if (sep > 0u && (sep + 1u) < vl) {
                uint64_t w = 0u, h = 0u;
                if (he_parse_u64(val, sep, &w) &&
                    he_parse_u64(val + sep + 1u, vl - sep - 1u, &h) &&
                    w <= 16384u && h <= 16384u) {
                    out_variant->width = (uint32_t)w;
                    out_variant->height = (uint32_t)h;
                }
            }
        } else if (he_equals_ci(key, kl, "FRAME-RATE")) {
            double fps = 0.0;
            if (he_parse_double(val, vl, &fps) && fps >= 0.0 && fps <= 240.0) {
                out_variant->frame_rate = fps;
            }
        } else if (he_equals_ci(key, kl, "CODECS")) {
            size_t cl = vl < (sizeof(out_variant->codecs) - 1u) ? vl : (sizeof(out_variant->codecs) - 1u);
            if (cl > 0u) memcpy(out_variant->codecs, val, cl);
            out_variant->codecs[cl] = '\0';
        }
    }
    return out_variant->bandwidth_bps > 0u;
}

double pw_estimate_stream_size_mb(uint64_t bandwidth_bps, double duration_sec) {
    if (bandwidth_bps == 0u || duration_sec <= 0.0) return 0.0;
    return (((double)bandwidth_bps / 8.0) * duration_sec) / (1024.0 * 1024.0);
}

/* =========================================================================
 * 5. Dynamic Auto-Advancing UA Camouflage & Viewport Quantizer (Zero stdio)
 * ========================================================================= */

uint32_t pw_resolve_ua_major_version(
    pw_ua_mode_t mode,
    int64_t unix_epoch_seconds,
    uint32_t override_major
) {
    const int64_t k_baseline_epoch = 1793491200LL; /* Nov 1, 2026 UTC */
    const int64_t k_day = 86400LL;
    int64_t delta = unix_epoch_seconds > k_baseline_epoch ? (unix_epoch_seconds - k_baseline_epoch) : 0LL;

    uint32_t baseline = (mode == PW_UA_CHROME_MACOS) ? 158u : 27u;
    uint32_t computed = baseline;
    if (mode == PW_UA_CHROME_MACOS) {
        int64_t cycles = delta / (28LL * k_day);
        if (cycles > 400LL) cycles = 400LL;
        computed = baseline + (uint32_t)cycles;
    } else {
        int64_t years = delta / (365LL * k_day);
        if (years > 100LL) years = 100LL;
        computed = baseline + (uint32_t)years;
    }
    if (override_major >= baseline && override_major <= 999u && override_major > computed) {
        return override_major;
    }
    return computed;
}

static bool he_append_str(char *buf, size_t cap, size_t *pos, const char *lit) {
    size_t n = strlen(lit);
    if (*pos + n >= cap) return false;
    memcpy(buf + *pos, lit, n);
    *pos += n;
    buf[*pos] = '\0';
    return true;
}

static bool he_append_u32(char *buf, size_t cap, size_t *pos, uint32_t v) {
    char tmp[16];
    size_t n = 0u;
    if (v == 0u) {
        tmp[n++] = '0';
    } else {
        while (v > 0u && n < sizeof(tmp)) {
            tmp[n++] = (char)('0' + (v % 10u));
            v /= 10u;
        }
    }
    if (*pos + n >= cap) return false;
    while (n > 0u) {
        buf[(*pos)++] = tmp[--n];
    }
    buf[*pos] = '\0';
    return true;
}

size_t pw_build_current_user_agent(
    pw_ua_mode_t mode,
    int64_t unix_epoch_seconds,
    uint32_t override_major,
    char *out_buf,
    size_t out_cap
) {
    if (out_buf == NULL || out_cap < 32u) return 0u;
    uint32_t major = pw_resolve_ua_major_version(mode, unix_epoch_seconds, override_major);
    size_t pos = 0u;
    out_buf[0] = '\0';
    bool ok = false;
    if (mode == PW_UA_CHROME_MACOS) {
        ok = he_append_str(out_buf, out_cap, &pos,
                           "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWeb" "Kit/537.36 (KHTML, like Gecko) Chrome/") &&
             he_append_u32(out_buf, out_cap, &pos, major) &&
             he_append_str(out_buf, out_cap, &pos, ".0.0.0 Safari/537.36");
    } else {
        ok = he_append_str(out_buf, out_cap, &pos,
                           "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWeb" "Kit/605.1.15 (KHTML, like Gecko) Version/") &&
             he_append_u32(out_buf, out_cap, &pos, major) &&
             he_append_str(out_buf, out_cap, &pos, ".0 Safari/605.1.15");
    }
    if (!ok) {
        out_buf[0] = '\0';
        return 0u;
    }
    return pos;
}

pw_ua_mode_t pw_select_ua_mode_for_host(
    const char *host,
    size_t host_len,
    uint64_t session_salt
) {
    uint64_t h = 14695981039346656037ULL ^ session_salt;
    if (host != NULL && host_len > 0u) {
        size_t b = host_len > PW_HE_MAX_HOSTNAME_LEN ? PW_HE_MAX_HOSTNAME_LEN : host_len;
        for (size_t i = 0u; i < b; i++) {
            h ^= (uint64_t)he_lower((unsigned char)host[i]);
            h *= 1099511628211ULL;
        }
    }
    h ^= (h >> 33);
    h *= 0xff51afd7ed558ccdULL;
    h ^= (h >> 33);
    return (h & 1ULL) == 0ULL ? PW_UA_SAFARI_MACOS : PW_UA_CHROME_MACOS;
}

pw_quantized_viewport_t pw_quantize_viewport(
    uint32_t raw_width,
    uint32_t raw_height,
    bool is_fullscreen_video
) {
    pw_quantized_viewport_t out;
    if (is_fullscreen_video) {
        out.width = raw_width;
        out.height = raw_height;
        return out;
    }
    out.width = (raw_width >= 100u) ? (raw_width - (raw_width % 100u)) : raw_width;
    out.height = (raw_height >= 50u) ? (raw_height - (raw_height % 50u)) : raw_height;
    return out;
}

/* =========================================================================
 * 6. Highlight-to-Search RFC 3986 Builder & Custom Template Validator
 * ========================================================================= */

static bool he_is_rfc3986_unreserved(unsigned char ch) {
    return he_is_alnum(ch) || ch == '-' || ch == '_' || ch == '.' || ch == '~';
}

static size_t he_utf8_len(unsigned char lead) {
    if ((lead & 0x80u) == 0u) return 1u;
    if ((lead & 0xE0u) == 0xC0u) return 2u;
    if ((lead & 0xF0u) == 0xE0u) return 3u;
    if ((lead & 0xF8u) == 0xF0u) return 4u;
    return 1u;
}

static size_t he_clean_search_query(const char *query, size_t qlen, unsigned char cleaned[256]) {
    size_t s = 0u;
    while (s < qlen && ((unsigned char)query[s] <= 0x20u || (unsigned char)query[s] == 0x7Fu)) s++;
    size_t e = qlen;
    while (e > s && ((unsigned char)query[e - 1u] <= 0x20u || (unsigned char)query[e - 1u] == 0x7Fu)) e--;
    if (s >= e) return 0u;

    size_t n = 0u;
    for (size_t i = s; i < e && n < 256u; i++) {
        unsigned char ch = (unsigned char)query[i];
        if (ch <= 0x1Fu || ch == 0x7Fu) continue;
        cleaned[n++] = ch;
    }
    if (n == 256u && (cleaned[n - 1u] & 0x80u) != 0u) {
        size_t back = n;
        while (back > 0u && (cleaned[back - 1u] & 0xC0u) == 0x80u) back--;
        if (back > 0u && (cleaned[back - 1u] & 0xC0u) == 0xC0u) {
            size_t need = he_utf8_len(cleaned[back - 1u]);
            if ((n - (back - 1u)) < need) n = back - 1u;
        }
    }
    while (n > 0u && cleaned[n - 1u] == 0x20u) n--;
    size_t lead = 0u;
    while (lead < n && cleaned[lead] == 0x20u) lead++;
    if (lead >= n) return 0u;
    if (lead > 0u) {
        memmove(cleaned, cleaned + lead, n - lead);
        n -= lead;
    }
    return n;
}

static bool he_percent_encode_into(
    const unsigned char *src,
    size_t src_len,
    char *out_buf,
    size_t out_cap,
    size_t *io_pos
) {
    static const char k_hex[] = "0123456789ABCDEF";
    size_t pos = *io_pos;
    for (size_t i = 0u; i < src_len; i++) {
        unsigned char ch = src[i];
        if (he_is_rfc3986_unreserved(ch)) {
            if (pos + 2u > out_cap) return false;
            out_buf[pos++] = (char)ch;
        } else {
            if (pos + 4u > out_cap) return false;
            out_buf[pos++] = '%';
            out_buf[pos++] = k_hex[(ch >> 4u) & 0x0Fu];
            out_buf[pos++] = k_hex[ch & 0x0Fu];
        }
    }
    *io_pos = pos;
    return true;
}

size_t pw_build_search_url(
    pw_search_engine_id_t engine,
    const char *query,
    size_t query_len,
    char *out_buf,
    size_t out_cap
) {
    static const char *const k_prefixes[PW_SEARCH_ENGINE_COUNT] = {
        [PW_SEARCH_ENGINE_DUCKDUCKGO] = "https://duckduckgo.com/?q=",
        [PW_SEARCH_ENGINE_BRAVE]      = "https://search.brave.com/search?q=",
        [PW_SEARCH_ENGINE_STARTPAGE]  = "https://www.startpage.com/sp/search?query=",
        [PW_SEARCH_ENGINE_KAGI]       = "https://kagi.com/search?q="
    };
    if (query == NULL || query_len == 0u || out_buf == NULL || out_cap == 0u) return 0u;
    unsigned char cleaned[256];
    size_t clen = he_clean_search_query(query, query_len, cleaned);
    if (clen == 0u) {
        core_secure_zero(cleaned, sizeof(cleaned));
        return 0u;
    }
    size_t idx = ((uint32_t)engine < (uint32_t)PW_SEARCH_ENGINE_COUNT) ? (size_t)engine : 0u;
    const char *pref = k_prefixes[idx];
    size_t plen = strlen(pref);
    if (plen + 1u >= out_cap) {
        core_secure_zero(cleaned, sizeof(cleaned));
        return 0u;
    }
    memcpy(out_buf, pref, plen);
    size_t pos = plen;
    bool ok = he_percent_encode_into(cleaned, clen, out_buf, out_cap, &pos);
    core_secure_zero(cleaned, sizeof(cleaned));
    if (!ok) {
        core_secure_zero(out_buf, out_cap);
        return 0u;
    }
    out_buf[pos] = '\0';
    if (pw_inspect_navigation_url(out_buf, pos) != PW_NAV_ALLOW) {
        core_secure_zero(out_buf, out_cap);
        return 0u;
    }
    return pos;
}

static bool he_find_percent_s(const char *s, size_t len, size_t *out_idx) {
    if (s == NULL || len < 2u) return false;
    for (size_t i = 0u; i + 1u < len; i++) {
        if (s[i] == '%' && s[i + 1u] == 's') {
            if (out_idx) *out_idx = i;
            return true;
        }
    }
    return false;
}

bool pw_validate_search_template(const char *tmpl, size_t len) {
    if (tmpl == NULL || len <= 8u || len > PW_HE_MAX_URL_LEN) return false;
    if (!he_has_prefix_ci(tmpl, len, "https://")) return false;
    if (pw_inspect_navigation_url(tmpl, len) != PW_NAV_ALLOW) return false;
    size_t auth_end = 8u;
    while (auth_end < len && tmpl[auth_end] != '/' && tmpl[auth_end] != '?' && tmpl[auth_end] != '#') {
        auth_end++;
    }
    if (auth_end >= len) return false;
    size_t ph = 0u;
    if (he_find_percent_s(tmpl, len, &ph)) {
        return ph >= auth_end;
    }
    static const char *const k_q[] = {"?q=", "&q=", "?query=", "&query=", "?search=", "&search="};
    for (size_t i = 0u; i < (sizeof(k_q) / sizeof(k_q[0])); i++) {
        if (he_has_suffix_ci(tmpl, len, k_q[i])) return true;
    }
    return false;
}

size_t pw_format_custom_search_url(
    const char *tmpl,
    size_t tmpl_len,
    const char *query,
    size_t query_len,
    char *out_buf,
    size_t out_cap
) {
    if (!pw_validate_search_template(tmpl, tmpl_len) ||
        query == NULL || query_len == 0u || out_buf == NULL || out_cap == 0u) {
        return 0u;
    }
    unsigned char cleaned[256];
    size_t clen = he_clean_search_query(query, query_len, cleaned);
    if (clen == 0u) {
        core_secure_zero(cleaned, sizeof(cleaned));
        return 0u;
    }
    size_t ph = 0u;
    bool has_ph = he_find_percent_s(tmpl, tmpl_len, &ph);
    size_t pre_len = has_ph ? ph : tmpl_len;
    size_t suf_off = has_ph ? (ph + 2u) : tmpl_len;
    size_t suf_len = tmpl_len - suf_off;
    if (pre_len + 1u >= out_cap) {
        core_secure_zero(cleaned, sizeof(cleaned));
        return 0u;
    }
    memcpy(out_buf, tmpl, pre_len);
    size_t pos = pre_len;
    bool ok = he_percent_encode_into(cleaned, clen, out_buf, out_cap, &pos);
    core_secure_zero(cleaned, sizeof(cleaned));
    if (!ok || (pos + suf_len + 1u) > out_cap) {
        core_secure_zero(out_buf, out_cap);
        return 0u;
    }
    if (suf_len > 0u) {
        memcpy(out_buf + pos, tmpl + suf_off, suf_len);
        pos += suf_len;
    }
    out_buf[pos] = '\0';
    if (pw_inspect_navigation_url(out_buf, pos) != PW_NAV_ALLOW) {
        core_secure_zero(out_buf, out_cap);
        return 0u;
    }
    return pos;
}

size_t pw_extract_home_origin(
    const char *tmpl,
    size_t tmpl_len,
    char *out_origin,
    size_t out_cap
) {
    if (tmpl == NULL || out_origin == NULL || out_cap == 0u || !pw_validate_search_template(tmpl, tmpl_len)) {
        return 0u;
    }
    size_t end = 8u;
    while (end < tmpl_len && tmpl[end] != '/' && tmpl[end] != '?' && tmpl[end] != '#') {
        end++;
    }
    if (end <= 8u || end + 1u > out_cap) return 0u;
    memcpy(out_origin, tmpl, end);
    out_origin[end] = '\0';
    return end;
}

size_t pw_format_truncated_preview(
    const char *raw_text,
    char *out_preview,
    size_t max_chars
) {
    if (raw_text == NULL || out_preview == NULL || max_chars == 0u) return 0u;
    size_t raw_len = he_strnlen(raw_text, 1024u);
    if (raw_len == 0u) { out_preview[0] = '\0'; return 0u; }

    unsigned char norm[1024];
    size_t nlen = 0u;
    bool prev_sp = true;
    for (size_t i = 0u; i < raw_len && nlen < sizeof(norm); ) {
        unsigned char ch = (unsigned char)raw_text[i];
        if (ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n') {
            if (!prev_sp) { norm[nlen++] = ' '; prev_sp = true; }
            i++;
            continue;
        }
        if (ch <= 0x1Fu || ch == 0x7Fu) { i++; continue; }
        size_t sl = he_utf8_len(ch);
        if (sl > 1u) {
            if (i + sl > raw_len) break;
            bool ok = true;
            for (size_t k = 1u; k < sl; k++) {
                if (((unsigned char)raw_text[i + k] & 0xC0u) != 0x80u) { ok = false; break; }
            }
            if (!ok) { i++; continue; }
            if (nlen + sl > sizeof(norm)) break;
            for (size_t k = 0u; k < sl; k++) norm[nlen++] = (unsigned char)raw_text[i + k];
            prev_sp = false;
            i += sl;
        } else {
            norm[nlen++] = ch;
            prev_sp = false;
            i++;
        }
    }
    while (nlen > 0u && norm[nlen - 1u] == ' ') nlen--;
    if (nlen == 0u) {
        out_preview[0] = '\0';
        core_secure_zero(norm, sizeof(norm));
        return 0u;
    }

    size_t cps = 0u;
    for (size_t i = 0u; i < nlen; ) {
        size_t sl = he_utf8_len(norm[i]);
        if (i + sl > nlen) break;
        cps++;
        i += sl;
    }
    if (cps <= max_chars && nlen <= max_chars) {
        memcpy(out_preview, norm, nlen);
        out_preview[nlen] = '\0';
        core_secure_zero(norm, sizeof(norm));
        return nlen;
    }

    const unsigned char ell[3] = { 0xE2u, 0x80u, 0xA6u };
    size_t bb = (max_chars > 3u) ? (max_chars - 3u) : max_chars;
    size_t cb = (max_chars > 1u) ? (max_chars - 1u) : max_chars;
    size_t pos = 0u, cc = 0u;
    for (size_t i = 0u; i < nlen; ) {
        size_t sl = he_utf8_len(norm[i]);
        if (i + sl > nlen) break;
        if (pos + sl > bb || cc + 1u > cb) break;
        memcpy(out_preview + pos, norm + i, sl);
        pos += sl;
        cc++;
        i += sl;
    }
    while (pos > 0u && out_preview[pos - 1u] == ' ') pos--;
    if (max_chars > 3u && pos + 3u <= max_chars) {
        memcpy(out_preview + pos, ell, 3u);
        pos += 3u;
    }
    out_preview[pos] = '\0';
    core_secure_zero(norm, sizeof(norm));
    return pos;
}
