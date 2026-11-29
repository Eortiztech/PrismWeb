/* SPDX-License-Identifier: MIT */

#include "devtools_engine.h"

#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

struct core_devtools_tab {
    core_devtools_net_entry_t     net_ring[CORE_DEVTOOLS_NET_RING_CAP];
    size_t                        net_head;
    size_t                        net_count;
    uint64_t                      net_total;
    core_devtools_console_entry_t con_ring[CORE_DEVTOOLS_CONSOLE_RING_CAP];
    size_t                        con_head;
    size_t                        con_count;
    uint64_t                      con_total;
};

typedef struct dt_w {
    char  *buf;
    size_t cap;
    size_t pos;
} dt_w_t;

static char dt_lower(char c) {
    return (c >= 'A' && c <= 'Z') ? (char)(c + ('a' - 'A')) : c;
}

static void dt_ch(dt_w_t *w, char c) {
    if (w->buf != NULL && w->pos < w->cap) { w->buf[w->pos] = c; }
    w->pos++;
}

static void dt_bytes(dt_w_t *w, const char *s, size_t len) {
    if (s == NULL || len == 0u) { return; }
    if (w->buf != NULL && w->pos + len <= w->cap) { memcpy(w->buf + w->pos, s, len); }
    w->pos += len;
}

static void dt_lit(dt_w_t *w, const char *s) { dt_bytes(w, s, strlen(s)); }

static void dt_u64(dt_w_t *w, uint64_t v) {
    char tmp[32];
    size_t n = 0u;
    if (v == 0u) { dt_ch(w, '0'); return; }
    while (v > 0u && n < sizeof(tmp)) { tmp[n++] = (char)('0' + (char)(v % 10u)); v /= 10u; }
    while (n > 0u) { dt_ch(w, tmp[--n]); }
}

static void dt_pad_u32(dt_w_t *w, uint32_t v, size_t width) {
    char tmp[16];
    for (size_t i = width; i > 0u; i--) { tmp[i - 1u] = (char)('0' + (char)(v % 10u)); v /= 10u; }
    dt_bytes(w, tmp, width);
}

static void dt_fixed(dt_w_t *w, double val, uint32_t dec) {
    if (val < 0.0) { val = 0.0; }
    uint64_t scale = 1u;
    for (uint32_t i = 0u; i < dec; i++) { scale *= 10u; }
    uint64_t scaled = (uint64_t)(val * (double)scale + 0.5);
    dt_u64(w, scaled / scale);
    if (dec > 0u) {
        dt_ch(w, '.');
        dt_pad_u32(w, (uint32_t)(scaled % scale), (size_t)dec);
    }
}

static void dt_json_str(dt_w_t *w, const char *s, size_t len) {
    dt_ch(w, '"');
    for (size_t i = 0u; i < len && s != NULL; i++) {
        char c = s[i];
        if (c == '"') { dt_lit(w, "\\\""); }
        else if (c == '\\') { dt_lit(w, "\\\\"); }
        else if (c == '\n') { dt_lit(w, "\\n"); }
        else if (c == '\r') { dt_lit(w, "\\r"); }
        else if (c == '\t') { dt_lit(w, "\\t"); }
        else if ((unsigned char)c >= 0x20u) { dt_ch(w, c); }
    }
    dt_ch(w, '"');
}

size_t core_devtools_tab_size(void) { return sizeof(struct core_devtools_tab); }

core_devtools_tab_t *core_devtools_tab_create(pw_arena_t *arena) {
    core_devtools_tab_t *t = (core_devtools_tab_t *)pw_arena_alloc(arena, sizeof(struct core_devtools_tab), 16u);
    if (t != NULL) { memset(t, 0, sizeof(*t)); }
    return t;
}

pw_status_t core_devtools_record_request(core_devtools_tab_t *tab, const core_devtools_net_entry_t *entry, uint64_t *out_id) {
    if (tab == NULL || entry == NULL) { return PW_ERR_INVALID_ARG; }
    tab->net_total++;
    core_devtools_net_entry_t *slot = &tab->net_ring[tab->net_head];
    *slot = *entry;
    slot->id = tab->net_total;
    tab->net_head = (tab->net_head + 1u) % CORE_DEVTOOLS_NET_RING_CAP;
    if (tab->net_count < CORE_DEVTOOLS_NET_RING_CAP) { tab->net_count++; }
    if (out_id != NULL) { *out_id = slot->id; }
    return PW_OK;
}

size_t core_devtools_request_count(const core_devtools_tab_t *tab) { return tab != NULL ? tab->net_count : 0u; }

pw_status_t core_devtools_get_request(const core_devtools_tab_t *tab, size_t chrono_idx, core_devtools_net_entry_t *out_entry) {
    if (tab == NULL || out_entry == NULL) { return PW_ERR_INVALID_ARG; }
    if (chrono_idx >= tab->net_count) { return PW_ERR_NOT_FOUND; }
    size_t idx = (tab->net_count < CORE_DEVTOOLS_NET_RING_CAP)
        ? chrono_idx
        : ((tab->net_head + chrono_idx) % CORE_DEVTOOLS_NET_RING_CAP);
    *out_entry = tab->net_ring[idx];
    return PW_OK;
}

static void dt_emit_har(dt_w_t *w, const core_devtools_tab_t *tab, pw_str_view_t page_title) {
    dt_lit(w, "{\"log\":{\"version\":\"1.2\",\"creator\":{\"name\":\"PrismWeb\",\"version\":\"1.0\"},\"pages\":[{\"id\":\"page_1\",\"title\":");
    dt_json_str(w, page_title.data, page_title.len);
    dt_lit(w, "}],\"entries\":[");
    for (size_t c = 0u; c < tab->net_count; c++) {
        core_devtools_net_entry_t e;
        if (core_devtools_get_request(tab, c, &e) != PW_OK) { continue; }
        if (c > 0u) { dt_ch(w, ','); }
        dt_lit(w, "{\"pageref\":\"page_1\",\"time\":");
        dt_fixed(w, e.duration_ms, 2u);
        dt_lit(w, ",\"request\":{\"method\":");
        dt_json_str(w, e.method, e.method_len);
        dt_lit(w, ",\"url\":");
        dt_json_str(w, e.url, e.url_len);
        dt_lit(w, "},\"response\":{\"status\":");
        dt_u64(w, (uint64_t)(e.status_code > 0 ? e.status_code : 0));
        dt_lit(w, ",\"bodySize\":");
        dt_u64(w, e.encoded_bytes);
        dt_lit(w, "},\"_prismBlocked\":");
        dt_lit(w, e.blocked_by_shield ? "true" : "false");
        dt_ch(w, '}');
    }
    dt_lit(w, "]}}");
}

pw_status_t core_devtools_export_har(const core_devtools_tab_t *tab, pw_arena_t *arena, pw_str_view_t page_title, pw_str_view_t *out_json) {
    if (tab == NULL || arena == NULL || out_json == NULL) { return PW_ERR_INVALID_ARG; }
    dt_w_t m = { NULL, 0u, 0u };
    dt_emit_har(&m, tab, page_title);
    char *dst = (char *)pw_arena_alloc(arena, m.pos + 1u, 1u);
    if (dst == NULL) { return PW_ERR_OUT_OF_MEMORY; }
    dt_w_t w = { dst, m.pos, 0u };
    dt_emit_har(&w, tab, page_title);
    dst[w.pos] = '\0';
    out_json->data = dst;
    out_json->len = w.pos;
    return PW_OK;
}

pw_status_t core_devtools_format_curl(const core_devtools_net_entry_t *entry, pw_arena_t *arena, pw_str_view_t *out_curl) {
    if (entry == NULL || arena == NULL || out_curl == NULL) { return PW_ERR_INVALID_ARG; }
    dt_w_t m = { NULL, 0u, 0u };
    dt_lit(&m, "curl -X ");
    dt_bytes(&m, entry->method_len > 0u ? entry->method : "GET", entry->method_len > 0u ? entry->method_len : 3u);
    dt_lit(&m, " '");
    for (size_t i = 0u; i < entry->url_len; i++) {
        if (entry->url[i] == '\'') { dt_lit(&m, "'\\''"); } else { dt_ch(&m, entry->url[i]); }
    }
    dt_ch(&m, '\'');
    char *dst = (char *)pw_arena_alloc(arena, m.pos + 1u, 1u);
    if (dst == NULL) { return PW_ERR_OUT_OF_MEMORY; }
    dt_w_t w = { dst, m.pos, 0u };
    dt_lit(&w, "curl -X ");
    dt_bytes(&w, entry->method_len > 0u ? entry->method : "GET", entry->method_len > 0u ? entry->method_len : 3u);
    dt_lit(&w, " '");
    for (size_t i = 0u; i < entry->url_len; i++) {
        if (entry->url[i] == '\'') { dt_lit(&w, "'\\''"); } else { dt_ch(&w, entry->url[i]); }
    }
    dt_ch(&w, '\'');
    dst[w.pos] = '\0';
    out_curl->data = dst;
    out_curl->len = w.pos;
    return PW_OK;
}

pw_status_t core_devtools_record_console(core_devtools_tab_t *tab, core_devtools_console_level_t level, int64_t ts_ms, pw_str_view_t source, uint32_t line, pw_str_view_t msg, uint64_t *out_id) {
    if (tab == NULL) { return PW_ERR_INVALID_ARG; }
    tab->con_total++;
    core_devtools_console_entry_t *e = &tab->con_ring[tab->con_head];
    memset(e, 0, sizeof(*e));
    e->id = tab->con_total;
    e->level = level;
    e->timestamp_ms = ts_ms;
    e->line_number = line;
    if (source.data != NULL && source.len > 0u) {
        e->source_len = source.len < sizeof(e->source_file) ? source.len : (sizeof(e->source_file) - 1u);
        memcpy(e->source_file, source.data, e->source_len);
    }
    if (msg.data != NULL && msg.len > 0u) {
        e->message_len = msg.len < sizeof(e->message) ? msg.len : (sizeof(e->message) - 1u);
        memcpy(e->message, msg.data, e->message_len);
    }
    tab->con_head = (tab->con_head + 1u) % CORE_DEVTOOLS_CONSOLE_RING_CAP;
    if (tab->con_count < CORE_DEVTOOLS_CONSOLE_RING_CAP) { tab->con_count++; }
    if (out_id != NULL) { *out_id = e->id; }
    return PW_OK;
}

size_t core_devtools_console_count(const core_devtools_tab_t *tab) { return tab != NULL ? tab->con_count : 0u; }

pw_status_t core_devtools_get_console(const core_devtools_tab_t *tab, size_t chrono_idx, core_devtools_console_entry_t *out_entry) {
    if (tab == NULL || out_entry == NULL) { return PW_ERR_INVALID_ARG; }
    if (chrono_idx >= tab->con_count) { return PW_ERR_NOT_FOUND; }
    size_t idx = (tab->con_count < CORE_DEVTOOLS_CONSOLE_RING_CAP)
        ? chrono_idx
        : ((tab->con_head + chrono_idx) % CORE_DEVTOOLS_CONSOLE_RING_CAP);
    *out_entry = tab->con_ring[idx];
    return PW_OK;
}

void core_devtools_tab_scrub_all(core_devtools_tab_t *tab) {
    if (tab == NULL) { return; }
    core_secure_zero(tab, sizeof(*tab));
}

static double dt_clamp01(double v) { return v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v); }
static double dt_lin(double c) { return (c <= 0.04045) ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4); }

pw_status_t core_devtools_analyze_color(const core_devtools_color_input_t *in, core_devtools_color_analysis_t *out) {
    if (in == NULL || out == NULL) { return PW_ERR_INVALID_ARG; }
    memset(out, 0, sizeof(*out));
    static const char kHex[] = "0123456789ABCDEF";
    const double r = dt_clamp01(in->fg_r), g = dt_clamp01(in->fg_g), b = dt_clamp01(in->fg_b), a = dt_clamp01(in->fg_a);
    const double br = dt_clamp01(in->bg_r), bg = dt_clamp01(in->bg_g), bb = dt_clamp01(in->bg_b);
    const uint32_t r8 = (uint32_t)(r * 255.0 + 0.5), g8 = (uint32_t)(g * 255.0 + 0.5), b8 = (uint32_t)(b * 255.0 + 0.5), a8 = (uint32_t)(a * 255.0 + 0.5);

    dt_w_t wh = { out->hex, sizeof(out->hex) - 1u, 0u };
    dt_ch(&wh, '#');
    dt_ch(&wh, kHex[(r8 >> 4) & 0xFu]); dt_ch(&wh, kHex[r8 & 0xFu]);
    dt_ch(&wh, kHex[(g8 >> 4) & 0xFu]); dt_ch(&wh, kHex[g8 & 0xFu]);
    dt_ch(&wh, kHex[(b8 >> 4) & 0xFu]); dt_ch(&wh, kHex[b8 & 0xFu]);
    if (a8 < 255u) { dt_ch(&wh, kHex[(a8 >> 4) & 0xFu]); dt_ch(&wh, kHex[a8 & 0xFu]); }
    out->hex[wh.pos] = '\0'; out->hex_len = wh.pos;

    dt_w_t wr = { out->rgb_css, sizeof(out->rgb_css) - 1u, 0u };
    dt_lit(&wr, a8 < 255u ? "rgba(" : "rgb(");
    dt_u64(&wr, r8); dt_lit(&wr, ", "); dt_u64(&wr, g8); dt_lit(&wr, ", "); dt_u64(&wr, b8);
    if (a8 < 255u) { dt_lit(&wr, ", "); dt_fixed(&wr, a, 2u); }
    dt_ch(&wr, ')'); out->rgb_css[wr.pos] = '\0'; out->rgb_len = wr.pos;

    const double cmax = fmax(r, fmax(g, b)), cmin = fmin(r, fmin(g, b)), d = cmax - cmin;
    const double l = 0.5 * (cmax + cmin);
    double s = 0.0, h = 0.0;
    if (d > 1e-9) {
        double denom = 1.0 - fabs(2.0 * l - 1.0);
        s = denom > 1e-9 ? d / denom : 0.0;
        if (cmax == r) { h = 60.0 * fmod((g - b) / d, 6.0); }
        else if (cmax == g) { h = 60.0 * (((b - r) / d) + 2.0); }
        else { h = 60.0 * (((r - g) / d) + 4.0); }
        if (h < 0.0) { h += 360.0; }
    }
    dt_w_t whsl = { out->hsl_css, sizeof(out->hsl_css) - 1u, 0u };
    dt_lit(&whsl, "hsl("); dt_u64(&whsl, (uint32_t)(h + 0.5) % 360u); dt_lit(&whsl, "deg ");
    dt_u64(&whsl, (uint32_t)(dt_clamp01(s) * 100.0 + 0.5)); dt_lit(&whsl, "% ");
    dt_u64(&whsl, (uint32_t)(dt_clamp01(l) * 100.0 + 0.5)); dt_lit(&whsl, "%)");
    out->hsl_css[whsl.pos] = '\0'; out->hsl_len = whsl.pos;

    const double lr = dt_lin(r), lg = dt_lin(g), lb = dt_lin(b);
    const double lc = cbrt(0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb);
    const double mc = cbrt(0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb);
    const double sc = cbrt(0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb);
    const double okL = dt_clamp01(0.2104542553 * lc + 0.7936177850 * mc - 0.0040720468 * sc);
    const double oka = 1.9779984951 * lc - 2.4285922050 * mc + 0.4505937099 * sc;
    const double okb = 0.0259040371 * lc + 0.7827717662 * mc - 0.8086757660 * sc;
    double okC = sqrt(oka * oka + okb * okb);
    double okH = (okC < 1e-5) ? 0.0 : atan2(okb, oka) * (180.0 / 3.14159265358979323846);
    if (okC < 1e-5) { okC = 0.0; } else if (okH < 0.0) { okH += 360.0; }

    dt_w_t wok = { out->oklch_css, sizeof(out->oklch_css) - 1u, 0u };
    dt_lit(&wok, "oklch("); dt_fixed(&wok, okL * 100.0, 2u); dt_lit(&wok, "% ");
    dt_fixed(&wok, okC, 4u); dt_ch(&wok, ' '); dt_fixed(&wok, okH, 2u); dt_ch(&wok, ')');
    out->oklch_css[wok.pos] = '\0'; out->oklch_len = wok.pos;

    const double er = a < 1.0 ? (r * a + br * (1.0 - a)) : r;
    const double eg = a < 1.0 ? (g * a + bg * (1.0 - a)) : g;
    const double eb = a < 1.0 ? (b * a + bb * (1.0 - a)) : b;
    const double fl = 0.2126 * dt_lin(er) + 0.7152 * dt_lin(eg) + 0.0722 * dt_lin(eb);
    const double bl = 0.2126 * dt_lin(br) + 0.7152 * dt_lin(bg) + 0.0722 * dt_lin(bb);
    const double ratio = (fmax(fl, bl) + 0.05) / (fmin(fl, bl) + 0.05);

    out->contrast_ratio = ratio;
    out->pass_aa_normal = (ratio >= 4.5);
    out->pass_aaa_normal = (ratio >= 7.0);
    out->pass_aa_large = (ratio >= 3.0);
    return PW_OK;
}

pw_status_t core_devtools_normalize_font_face(
    pw_str_view_t family,
    pw_str_view_t weight,
    pw_str_view_t style,
    pw_str_view_t status,
    pw_str_view_t source_hint,
    core_devtools_font_face_t *out_face
) {
    if (out_face == NULL) { return PW_ERR_INVALID_ARG; }
    memset(out_face, 0, sizeof(*out_face));
    if (family.data != NULL && family.len > 0u) {
        size_t s = 0u, e = family.len;
        while (s < e && (family.data[s] == '"' || family.data[s] == '\'' || family.data[s] == ' ')) { s++; }
        while (e > s && (family.data[e - 1u] == '"' || family.data[e - 1u] == '\'' || family.data[e - 1u] == ' ')) { e--; }
        size_t n = (e - s) < sizeof(out_face->family) ? (e - s) : (sizeof(out_face->family) - 1u);
        memcpy(out_face->family, family.data + s, n);
        out_face->family_len = n;
    }

    uint32_t wn = 400u;
    if (weight.data != NULL && weight.len > 0u) {
        if (weight.len == 4u && dt_lower(weight.data[0]) == 'b') { wn = 700u; }
        else {
            uint32_t acc = 0u;
            for (size_t i = 0u; i < weight.len && weight.data[i] >= '0' && weight.data[i] <= '9'; i++) {
                acc = acc * 10u + (uint32_t)(weight.data[i] - '0');
            }
            if (acc >= 100u && acc <= 900u) { wn = acc; }
        }
    }
    out_face->weight_numeric = wn;
    const char *wname = (wn <= 350u) ? "Light" : (wn <= 450u ? "Regular" : (wn <= 550u ? "Medium" : (wn <= 650u ? "SemiBold" : "Bold")));
    dt_w_t wl = { out_face->weight_label, sizeof(out_face->weight_label) - 1u, 0u };
    dt_u64(&wl, wn); dt_ch(&wl, ' '); dt_lit(&wl, wname);
    out_face->weight_label[wl.pos] = '\0'; out_face->weight_label_len = wl.pos;

    if (style.data != NULL && style.len > 0u) {
        size_t n = style.len < sizeof(out_face->style) ? style.len : (sizeof(out_face->style) - 1u);
        memcpy(out_face->style, style.data, n);
        out_face->style_len = n;
    } else {
        memcpy(out_face->style, "normal", 6u);
        out_face->style_len = 6u;
    }
    out_face->is_loaded = (status.data != NULL && status.len == 6u && dt_lower(status.data[0]) == 'l');

    out_face->source_type = 0u;
    if (source_hint.data != NULL && source_hint.len >= 3u) {
        for (size_t i = 0u; i + 5u <= source_hint.len; i++) {
            if (dt_lower(source_hint.data[i]) == 'w' && dt_lower(source_hint.data[i + 4u]) == '2') { out_face->source_type = 1u; break; }
        }
        if (out_face->source_type == 0u) {
            for (size_t i = 0u; i + 4u <= source_hint.len; i++) {
                if (dt_lower(source_hint.data[i]) == 'w' && dt_lower(source_hint.data[i + 3u]) == 'f') { out_face->source_type = 2u; break; }
            }
        }
        if (out_face->source_type == 0u) {
            for (size_t i = 0u; i + 3u <= source_hint.len; i++) {
                if (dt_lower(source_hint.data[i]) == 't' && dt_lower(source_hint.data[i + 1u]) == 't' && dt_lower(source_hint.data[i + 2u]) == 'f') { out_face->source_type = 3u; break; }
            }
        }
    }
    return PW_OK;
}
