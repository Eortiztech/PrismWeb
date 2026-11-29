/* SPDX-License-Identifier: MIT */

#ifndef PRISM_FEED_ENGINE_H
#define PRISM_FEED_ENGINE_H

#include "core_engine.h"

#ifdef __cplusplus
extern "C" {
#endif

#define CORE_FEED_MAX_ITEMS 64u

typedef struct core_feed_item {
    char   title[192];
    size_t title_len;
    char   link[512];
    size_t link_len;
} core_feed_item_t;

/**
 * Zero-allocation RSS 2.0, Atom, and OPML XML parser extracting item/entry/outline
 * titles and URLs into caller-supplied `out_items`.
 */
pw_status_t core_parse_feed_xml(
    pw_str_view_t xml,
    core_feed_item_t *out_items,
    size_t max_items,
    size_t *out_count
);

#ifdef __cplusplus
}
#endif

#endif /* PRISM_FEED_ENGINE_H */
