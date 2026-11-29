/* SPDX-License-Identifier: MIT */

#include "url_sanitizer.h"

#include <stddef.h>
#include <stdint.h>
#include <string.h>

static char us_lower(char c) {
    return (c >= 'A' && c <= 'Z') ? (char)(c + ('a' - 'A')) : c;
}

static bool us_eq_ci_lit(const char *s, size_t len, const char *lit) {
    size_t i = 0u;
    while (i < len && lit[i] != '\0') {
        if (us_lower(s[i]) != us_lower(lit[i])) { return false; }
        i++;
    }
    return i == len && lit[i] == '\0';
}

static bool us_starts_ci_lit(const char *s, size_t len, const char *pre) {
    size_t i = 0u;
    while (pre[i] != '\0') {
        if (i >= len || us_lower(s[i]) != us_lower(pre[i])) { return false; }
        i++;
    }
    return true;
}

static bool us_ends_ci_lit(const char *s, size_t len, const char *suf) {
    size_t slen = strlen(suf);
    return len >= slen && us_eq_ci_lit(s + (len - slen), slen, suf);
}

static bool us_is_tracker_key(const char *k, size_t len) {
    if (us_starts_ci_lit(k, len, "utm_") || us_starts_ci_lit(k, len, "_hs") || us_starts_ci_lit(k, len, "mc_")) {
        return true;
    }
    static const char *const kExact[] = {
        "fbclid", "gclid", "gbraid", "wbraid", "dclid", "msclkid",
        "ttclid", "twclid", "igshid", "igsh", "si", "yclid", "vero_id",
        "usqp", "amp_js_v", "amp_gsa"
    };
    for (size_t i = 0u; i < sizeof(kExact) / sizeof(kExact[0]); i++) {
        if (us_eq_ci_lit(k, len, kExact[i])) { return true; }
    }
    return false;
}

static pw_status_t us_copy_to_arena(pw_arena_t *arena, const char *src, size_t len, pw_str_view_t *out) {
    char *dst = (char *)pw_arena_alloc(arena, len + 1u, 1u);
    if (dst == NULL) { return PW_ERR_OUT_OF_MEMORY; }
    if (len > 0u) { memcpy(dst, src, len); }
    dst[len] = '\0';
    out->data = dst;
    out->len = len;
    return PW_OK;
}

pw_status_t core_sanitize_url(
    pw_arena_t *arena,
    pw_str_view_t raw_url,
    core_url_sanitize_result_t *out_result
) {
    if (arena == NULL || out_result == NULL || raw_url.data == NULL) {
        return PW_ERR_INVALID_ARG;
    }
    memset(out_result, 0, sizeof(*out_result));

    size_t q_pos = raw_url.len;
    size_t f_pos = raw_url.len;
    for (size_t i = 0u; i < raw_url.len; i++) {
        if (raw_url.data[i] == '?' && q_pos == raw_url.len) { q_pos = i; }
        else if (raw_url.data[i] == '#') { f_pos = i; break; }
    }
    if (q_pos >= f_pos) {
        return us_copy_to_arena(arena, raw_url.data, raw_url.len, &out_result->clean_url);
    }

    char *dst = (char *)pw_arena_alloc(arena, raw_url.len + 1u, 1u);
    if (dst == NULL) { return PW_ERR_OUT_OF_MEMORY; }

    size_t w = q_pos;
    memcpy(dst, raw_url.data, q_pos);
    bool wrote_q = false;
    size_t pos = q_pos + 1u;
    while (pos < f_pos) {
        size_t start = pos;
        while (pos < f_pos && raw_url.data[pos] != '&') { pos++; }
        size_t slen = pos - start;
        if (pos < f_pos && raw_url.data[pos] == '&') { pos++; }
        if (slen == 0u) { continue; }
        size_t eq = slen;
        for (size_t j = 0u; j < slen; j++) {
            if (raw_url.data[start + j] == '=') { eq = j; break; }
        }
        const char *key = raw_url.data + start;
        const char *val = (eq < slen) ? (key + eq + 1u) : "";
        size_t vlen = (eq < slen) ? (slen - eq - 1u) : 0u;
        bool is_amp_param = (us_eq_ci_lit(key, eq, "amp") && (vlen == 0u || us_eq_ci_lit(val, vlen, "1"))) ||
                            (us_eq_ci_lit(key, eq, "outputtype") && us_eq_ci_lit(val, vlen, "amp"));
        if (us_is_tracker_key(key, eq) || is_amp_param) {
            out_result->stripped_param_count++;
            if (is_amp_param) { out_result->was_deamped = true; }
            continue;
        }
        dst[w++] = wrote_q ? '&' : '?';
        wrote_q = true;
        memcpy(dst + w, key, slen);
        w += slen;
    }
    if (f_pos < raw_url.len) {
        size_t flen = raw_url.len - f_pos;
        memcpy(dst + w, raw_url.data + f_pos, flen);
        w += flen;
    }
    dst[w] = '\0';
    out_result->clean_url.data = dst;
    out_result->clean_url.len = w;
    return PW_OK;
}

pw_status_t core_deamp_url(
    pw_arena_t *arena,
    pw_str_view_t raw_url,
    core_url_sanitize_result_t *out_result
) {
    if (arena == NULL || out_result == NULL || raw_url.data == NULL) {
        return PW_ERR_INVALID_ARG;
    }
    memset(out_result, 0, sizeof(*out_result));

    pw_str_view_t work = raw_url;
    bool deamped = false;

    size_t scheme_end = 0u;
    if (us_starts_ci_lit(raw_url.data, raw_url.len, "https://")) { scheme_end = 8u; }
    else if (us_starts_ci_lit(raw_url.data, raw_url.len, "http://")) { scheme_end = 7u; }

    if (scheme_end > 0u) {
        size_t path_start = scheme_end;
        while (path_start < raw_url.len && raw_url.data[path_start] != '/' && raw_url.data[path_start] != '?') {
            path_start++;
        }
        const char *host = raw_url.data + scheme_end;
        size_t host_len = path_start - scheme_end;
        const char *path = raw_url.data + path_start;
        size_t path_len = raw_url.len - path_start;

        const char *rem = NULL;
        size_t rem_len = 0u;
        if (us_ends_ci_lit(host, host_len, ".cdn.ampproject.org") && us_starts_ci_lit(path, path_len, "/c/s/")) {
            rem = path + 5u;
            rem_len = path_len - 5u;
        } else if ((us_eq_ci_lit(host, host_len, "www.google.com") || us_eq_ci_lit(host, host_len, "google.com")) &&
                   us_starts_ci_lit(path, path_len, "/amp/s/")) {
            rem = path + 7u;
            rem_len = path_len - 7u;
        }

        if (rem != NULL && rem_len > 3u && !us_starts_ci_lit(rem, rem_len, "javascript:") && !us_starts_ci_lit(rem, rem_len, "data:")) {
            char *buf = (char *)pw_arena_alloc(arena, 8u + rem_len + 1u, 1u);
            if (buf == NULL) { return PW_ERR_OUT_OF_MEMORY; }
            memcpy(buf, "https://", 8u);
            memcpy(buf + 8u, rem, rem_len);
            buf[8u + rem_len] = '\0';
            work.data = buf;
            work.len = 8u + rem_len;
            deamped = true;
        }
    }

    pw_status_t st = core_sanitize_url(arena, work, out_result);
    if (st != PW_OK) { return st; }

    /* Strip trailing /amp or /amp/ on multi-segment publisher paths (preserving query/fragment) */
    const char *cu = out_result->clean_url.data;
    size_t clen = out_result->clean_url.len;
    size_t p_end = clen;
    for (size_t i = 0u; i < clen; i++) {
        if (cu[i] == '?' || cu[i] == '#') { p_end = i; break; }
    }
    size_t strip_n = 0u;
    if (p_end > 16u && us_ends_ci_lit(cu, p_end, "/amp/")) { strip_n = 5u; }
    else if (p_end > 15u && us_ends_ci_lit(cu, p_end, "/amp")) { strip_n = 4u; }
    if (strip_n > 0u) {
        size_t new_len = clen - strip_n;
        char *dst = (char *)pw_arena_alloc(arena, new_len + 1u, 1u);
        if (dst == NULL) { return PW_ERR_OUT_OF_MEMORY; }
        memcpy(dst, cu, p_end - strip_n);
        if (p_end < clen) {
            memcpy(dst + (p_end - strip_n), cu + p_end, clen - p_end);
        }
        dst[new_len] = '\0';
        out_result->clean_url.data = dst;
        out_result->clean_url.len = new_len;
        deamped = true;
    }

    out_result->was_deamped = out_result->was_deamped || deamped;
    return PW_OK;
}

pw_status_t core_upgrade_to_https(
    pw_arena_t *arena,
    pw_str_view_t raw_url,
    const pw_str_view_t *fallback_allowlist,
    size_t allowlist_count,
    core_https_upgrade_result_t *out_result
) {
    if (arena == NULL || out_result == NULL || raw_url.data == NULL) {
        return PW_ERR_INVALID_ARG;
    }
    memset(out_result, 0, sizeof(*out_result));
    if (!us_starts_ci_lit(raw_url.data, raw_url.len, "http://")) {
        return us_copy_to_arena(arena, raw_url.data, raw_url.len, &out_result->result_url);
    }

    size_t pos = 7u;
    while (pos < raw_url.len && raw_url.data[pos] != '/' && raw_url.data[pos] != '?' && raw_url.data[pos] != '#') {
        pos++;
    }
    const char *host = raw_url.data + 7u;
    size_t host_len = pos - 7u;
    if (host_len > 0u && host[0] != '[') {
        for (size_t i = 0u; i < host_len; i++) {
            if (host[i] == ':') { host_len = i; break; }
        }
    }

    if (core_is_private_or_local_host(host, host_len)) {
        out_result->bypassed_local = true;
        return us_copy_to_arena(arena, raw_url.data, raw_url.len, &out_result->result_url);
    }
    for (size_t i = 0u; i < allowlist_count && fallback_allowlist != NULL; i++) {
        if (fallback_allowlist[i].data != NULL && fallback_allowlist[i].len == host_len) {
            bool eq = true;
            for (size_t k = 0u; k < host_len; k++) {
                if (us_lower(host[k]) != us_lower(fallback_allowlist[i].data[k])) {
                    eq = false;
                    break;
                }
            }
            if (eq) {
                out_result->bypassed_allowlist = true;
                return us_copy_to_arena(arena, raw_url.data, raw_url.len, &out_result->result_url);
            }
        }
    }

    size_t rest = raw_url.len - 7u;
    char *dst = (char *)pw_arena_alloc(arena, 8u + rest + 1u, 1u);
    if (dst == NULL) { return PW_ERR_OUT_OF_MEMORY; }
    memcpy(dst, "https://", 8u);
    memcpy(dst + 8u, raw_url.data + 7u, rest);
    dst[8u + rest] = '\0';
    out_result->result_url.data = dst;
    out_result->result_url.len = 8u + rest;
    out_result->upgraded = true;
    return PW_OK;
}

static const char *const kBlockedCnameRoots[] = {
    "2o7.net", "adjust.com", "adobedc.net", "branch.io", "criteo.com",
    "eulerian.net", "iterable.com", "marketo.net", "omtrdc.net",
    "pardot.com", "segment.io"
};

bool core_cname_is_blocked(const char *canonical_host, size_t canonical_host_len) {
    if (canonical_host == NULL || canonical_host_len == 0u || canonical_host_len >= 256u) {
        return false;
    }
    while (canonical_host_len > 0u && canonical_host[canonical_host_len - 1u] == '.') {
        canonical_host_len--;
    }
    char norm[256];
    for (size_t i = 0u; i < canonical_host_len; i++) {
        norm[i] = us_lower(canonical_host[i]);
    }
    norm[canonical_host_len] = '\0';

    const size_t n = sizeof(kBlockedCnameRoots) / sizeof(kBlockedCnameRoots[0]);
    const char *cursor = norm;
    while (cursor != NULL && cursor[0] != '\0') {
        size_t lo = 0u, hi = n;
        while (lo < hi) {
            size_t mid = lo + (hi - lo) / 2u;
            int cmp = strcmp(cursor, kBlockedCnameRoots[mid]);
            if (cmp == 0) { return true; }
            if (cmp < 0) { hi = mid; } else { lo = mid + 1u; }
        }
        const char *dot = strchr(cursor, '.');
        if (dot == NULL || dot[1] == '\0') { break; }
        cursor = dot + 1;
    }
    return false;
}

pw_status_t core_extract_registrable_domain(
    pw_str_view_t input_host_or_url,
    char *out_buf,
    size_t out_cap,
    size_t *out_len
) {
    if (input_host_or_url.data == NULL || out_buf == NULL || out_cap == 0u || out_len == NULL) {
        return PW_ERR_INVALID_ARG;
    }
    *out_len = 0u;
    const char *p = input_host_or_url.data;
    size_t len = input_host_or_url.len;

    for (size_t i = 0u; i + 2u < len; i++) {
        if (p[i] == ':' && p[i + 1u] == '/' && p[i + 2u] == '/') {
            p += (i + 3u);
            len -= (i + 3u);
            break;
        }
    }
    size_t end = 0u;
    while (end < len && p[end] != '/' && p[end] != '?' && p[end] != '#' && p[end] != ':') {
        end++;
    }
    while (end > 0u && p[end - 1u] == '.') { end--; }
    if (end == 0u || end >= 256u) { return PW_ERR_INVALID_URL; }

    char host[256];
    for (size_t i = 0u; i < end; i++) { host[i] = us_lower(p[i]); }
    host[end] = '\0';

    /* Find last 2 (or 3 for multi-part ccTLDs like .co.uk, .com.au) labels */
    size_t dots[16];
    size_t dcount = 0u;
    for (size_t i = 0u; i < end && dcount < 16u; i++) {
        if (host[i] == '.') { dots[dcount++] = i; }
    }
    size_t start_idx = 0u;
    if (dcount >= 2u) {
        bool is_multipart = us_ends_ci_lit(host, end, ".co.uk") ||
                            us_ends_ci_lit(host, end, ".org.uk") ||
                            us_ends_ci_lit(host, end, ".com.au");
        size_t keep_dots = is_multipart ? 3u : 2u;
        if (dcount >= keep_dots) {
            start_idx = dots[dcount - keep_dots] + 1u;
        }
    }
    size_t rlen = end - start_idx;
    if (rlen + 1u > out_cap) { return PW_ERR_BUFFER_TOO_SMALL; }
    memcpy(out_buf, host + start_idx, rlen);
    out_buf[rlen] = '\0';
    *out_len = rlen;
    return PW_OK;
}
