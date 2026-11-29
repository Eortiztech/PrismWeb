/* SPDX-License-Identifier: MIT */

#include "markdown_extractor.h"

#include <stddef.h>
#include <stdint.h>
#include <string.h>

typedef struct md_w {
    char  *buf;
    size_t cap;
    size_t pos;
} md_w_t;

static char md_lower(char c) {
    return (c >= 'A' && c <= 'Z') ? (char)(c + ('a' - 'A')) : c;
}

static void md_ch(md_w_t *w, char c) {
    if (w->buf != NULL && w->pos < w->cap) { w->buf[w->pos] = c; }
    w->pos++;
}

static void md_bytes(md_w_t *w, const char *s, size_t n) {
    if (s == NULL || n == 0u) { return; }
    if (w->buf != NULL && w->pos + n <= w->cap) { memcpy(w->buf + w->pos, s, n); }
    w->pos += n;
}

static void md_lit(md_w_t *w, const char *s) { md_bytes(w, s, strlen(s)); }

static void md_u64(md_w_t *w, uint64_t v) {
    char tmp[24];
    size_t n = 0u;
    if (v == 0u) { md_ch(w, '0'); return; }
    while (v > 0u && n < sizeof(tmp)) { tmp[n++] = (char)('0' + (char)(v % 10u)); v /= 10u; }
    while (n > 0u) { md_ch(w, tmp[--n]); }
}

static bool md_tag_eq(const char *s, size_t len, const char *lit) {
    size_t i = 0u;
    while (i < len && lit[i] != '\0') {
        if (md_lower(s[i]) != md_lower(lit[i])) { return false; }
        i++;
    }
    return i == len && lit[i] == '\0';
}

static bool md_is_skip_tag(const char *name, size_t len) {
    return md_tag_eq(name, len, "script") ||
           md_tag_eq(name, len, "style") ||
           md_tag_eq(name, len, "nav") ||
           md_tag_eq(name, len, "footer") ||
           md_tag_eq(name, len, "noscript");
}

/* Single-pass finite-state HTML-to-Markdown stripper:
 * skips entire <script>, <style>, <nav>, <footer>, and <noscript> subtrees,
 * emits Markdown headings for h1/h2/h3, and collapses whitespace deterministically. */
static void md_strip_html(md_w_t *w, pw_str_view_t html) {
    size_t skip_depth = 0u;
    bool prev_ws = true;
    size_t i = 0u;

    while (i < html.len) {
        char c = html.data[i];
        if (c == '<') {
            size_t tag_start = i + 1u;
            size_t tag_end = tag_start;
            while (tag_end < html.len && html.data[tag_end] != '>') {
                tag_end++;
            }
            bool is_closing = false;
            size_t p = tag_start;
            while (p < tag_end && (html.data[p] == ' ' || html.data[p] == '\t' || html.data[p] == '\n')) { p++; }
            if (p < tag_end && html.data[p] == '/') {
                is_closing = true;
                p++;
            }
            size_t name_start = p;
            while (p < tag_end &&
                   ((html.data[p] >= 'a' && html.data[p] <= 'z') ||
                    (html.data[p] >= 'A' && html.data[p] <= 'Z') ||
                    (html.data[p] >= '0' && html.data[p] <= '9'))) {
                p++;
            }
            const char *tname = html.data + name_start;
            size_t tlen = p - name_start;

            if (tlen > 0u && md_is_skip_tag(tname, tlen)) {
                if (!is_closing) {
                    skip_depth++;
                } else if (skip_depth > 0u) {
                    skip_depth--;
                }
            } else if (skip_depth == 0u && tlen > 0u) {
                if (!is_closing) {
                    if (md_tag_eq(tname, tlen, "h1")) { md_lit(w, "\n# "); prev_ws = true; }
                    else if (md_tag_eq(tname, tlen, "h2")) { md_lit(w, "\n## "); prev_ws = true; }
                    else if (md_tag_eq(tname, tlen, "h3")) { md_lit(w, "\n### "); prev_ws = true; }
                    else if (md_tag_eq(tname, tlen, "li")) { md_lit(w, "\n- "); prev_ws = true; }
                    else if (md_tag_eq(tname, tlen, "p") || md_tag_eq(tname, tlen, "br")) {
                        md_ch(w, '\n');
                        prev_ws = true;
                    }
                } else if (!prev_ws) {
                    md_ch(w, ' ');
                    prev_ws = true;
                }
            }
            i = (tag_end < html.len) ? (tag_end + 1u) : html.len;
            continue;
        }

        if (skip_depth > 0u) {
            i++;
            continue;
        }

        if (c == ' ' || c == '\n' || c == '\r' || c == '\t') {
            if (!prev_ws) { md_ch(w, ' '); prev_ws = true; }
        } else {
            md_ch(w, c);
            prev_ws = false;
        }
        i++;
    }
}

pw_status_t core_html_to_markdown(
    pw_arena_t *arena,
    pw_str_view_t html,
    pw_str_view_t title,
    pw_str_view_t source_url,
    pw_str_view_t captured_at_iso,
    core_markdown_result_t *out_result
) {
    if (arena == NULL || html.data == NULL || out_result == NULL) {
        return PW_ERR_INVALID_ARG;
    }
    memset(out_result, 0, sizeof(*out_result));

    md_w_t body_m = { NULL, 0u, 0u };
    md_strip_html(&body_m, html);
    size_t est_tokens = (body_m.pos + 3u) / 4u;

    /* Pass 1: Measure full YAML frontmatter + stripped body */
    md_w_t total_m = { NULL, 0u, 0u };
    md_lit(&total_m, "---\ntitle: \"");
    md_bytes(&total_m, title.data, title.len);
    md_lit(&total_m, "\"\nsource_url: \"");
    md_bytes(&total_m, source_url.data, source_url.len);
    md_lit(&total_m, "\"\ncaptured_at: \"");
    md_bytes(&total_m, captured_at_iso.data, captured_at_iso.len);
    md_lit(&total_m, "\"\nestimated_tokens: ");
    md_u64(&total_m, (uint64_t)est_tokens);
    md_lit(&total_m, "\n---\n\n");
    md_strip_html(&total_m, html);

    char *dst = (char *)pw_arena_alloc(arena, total_m.pos + 1u, 1u);
    if (dst == NULL) { return PW_ERR_OUT_OF_MEMORY; }

    md_w_t w = { dst, total_m.pos, 0u };
    md_lit(&w, "---\ntitle: \"");
    md_bytes(&w, title.data, title.len);
    md_lit(&w, "\"\nsource_url: \"");
    md_bytes(&w, source_url.data, source_url.len);
    md_lit(&w, "\"\ncaptured_at: \"");
    md_bytes(&w, captured_at_iso.data, captured_at_iso.len);
    md_lit(&w, "\"\nestimated_tokens: ");
    md_u64(&w, (uint64_t)est_tokens);
    md_lit(&w, "\n---\n\n");
    md_strip_html(&w, html);
    dst[w.pos] = '\0';

    out_result->markdown.data = dst;
    out_result->markdown.len = w.pos;
    out_result->estimated_tokens = est_tokens;
    return PW_OK;
}
