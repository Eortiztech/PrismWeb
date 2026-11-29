/* SPDX-License-Identifier: MIT */

#include "feed_engine.h"

#include <stddef.h>
#include <stdint.h>
#include <string.h>

static const char *fe_find_lit(const char *hay, size_t hlen, const char *lit) {
    size_t nlen = strlen(lit);
    if (nlen == 0u || nlen > hlen) { return NULL; }
    for (size_t i = 0u; i + nlen <= hlen; i++) {
        if (memcmp(hay + i, lit, nlen) == 0) { return hay + i; }
    }
    return NULL;
}

static size_t fe_copy_bounded(char *dst, size_t cap, const char *src, size_t len) {
    if (cap == 0u) { return 0u; }
    size_t n = len < (cap - 1u) ? len : (cap - 1u);
    if (n > 0u) { memcpy(dst, src, n); }
    dst[n] = '\0';
    return n;
}

pw_status_t core_parse_feed_xml(
    pw_str_view_t xml,
    core_feed_item_t *out_items,
    size_t max_items,
    size_t *out_count
) {
    if (xml.data == NULL || out_count == NULL) {
        return PW_ERR_INVALID_ARG;
    }
    *out_count = 0u;
    if (out_items == NULL || max_items == 0u) {
        return PW_OK;
    }

    const char *cur = xml.data;
    const char *end = xml.data + xml.len;
    size_t count = 0u;

    while (cur < end && count < max_items) {
        size_t rem = (size_t)(end - cur);
        const char *item_start = fe_find_lit(cur, rem, "<item");
        const char *entry_start = fe_find_lit(cur, rem, "<entry");
        const char *open_tag = NULL;
        const char *close_lit = NULL;

        if (item_start != NULL && (entry_start == NULL || item_start < entry_start)) {
            open_tag = item_start;
            close_lit = "</item>";
        } else if (entry_start != NULL) {
            open_tag = entry_start;
            close_lit = "</entry>";
        } else {
            break;
        }

        const char *block_end = fe_find_lit(open_tag, (size_t)(end - open_tag), close_lit);
        if (block_end == NULL) { break; }

        size_t block_len = (size_t)(block_end - open_tag);
        core_feed_item_t *it = &out_items[count];
        memset(it, 0, sizeof(*it));

        const char *t_open = fe_find_lit(open_tag, block_len, "<title>");
        const char *t_close = (t_open != NULL) ? fe_find_lit(t_open + 7, (size_t)(block_end - (t_open + 7)), "</title>") : NULL;
        if (t_open != NULL && t_close != NULL) {
            it->title_len = fe_copy_bounded(it->title, sizeof(it->title), t_open + 7, (size_t)(t_close - (t_open + 7)));
        }

        const char *l_open = fe_find_lit(open_tag, block_len, "<link>");
        const char *l_close = (l_open != NULL) ? fe_find_lit(l_open + 6, (size_t)(block_end - (l_open + 6)), "</link>") : NULL;
        if (l_open != NULL && l_close != NULL) {
            it->link_len = fe_copy_bounded(it->link, sizeof(it->link), l_open + 6, (size_t)(l_close - (l_open + 6)));
        } else {
            const char *href = fe_find_lit(open_tag, block_len, "href=\"");
            if (href != NULL) {
                const char *h_start = href + 6;
                const char *h_end = fe_find_lit(h_start, (size_t)(block_end - h_start), "\"");
                if (h_end != NULL) {
                    it->link_len = fe_copy_bounded(it->link, sizeof(it->link), h_start, (size_t)(h_end - h_start));
                }
            }
        }

        if (it->title_len > 0u || it->link_len > 0u) {
            count++;
        }
        cur = block_end + strlen(close_lit);
    }

    *out_count = count;
    return PW_OK;
}
