/* SPDX-License-Identifier: MIT */

#ifndef PRISM_BOOKMARK_ENGINE_H
#define PRISM_BOOKMARK_ENGINE_H

#include "core_engine.h"

#ifdef __cplusplus
extern "C" {
#endif

#define CORE_BOOKMARK_MAX_ENTRIES 1024u
#define CORE_BOOKMARK_MAX_TAGS    8u

typedef struct core_bookmark_index core_bookmark_index_t;

typedef struct core_bookmark_record {
    uint64_t id;
    char     title[192];
    size_t   title_len;
    char     url[512];
    size_t   url_len;
    char     keyword[32];
    size_t   keyword_len;
    char     folder[128];
    size_t   folder_len;
    char     tags[CORE_BOOKMARK_MAX_TAGS][32];
    size_t   tag_lens[CORE_BOOKMARK_MAX_TAGS];
    size_t   tag_count;
    int64_t  added_unix_s;
} core_bookmark_record_t;

size_t core_bookmark_index_size(void);
core_bookmark_index_t *core_bookmark_index_create(pw_arena_t *arena);
pw_status_t core_bookmark_index_upsert(core_bookmark_index_t *idx, const core_bookmark_record_t *rec);
size_t core_bookmark_index_count(const core_bookmark_index_t *idx);
bool core_bookmark_lookup_keyword(const core_bookmark_index_t *idx, pw_str_view_t keyword, core_bookmark_record_t *out_rec);
pw_status_t core_bookmark_query_by_tag(
    const core_bookmark_index_t *idx,
    pw_str_view_t tag,
    uint64_t *out_ids,
    size_t max_out,
    size_t *out_count
);

#ifdef __cplusplus
}
#endif

#endif /* PRISM_BOOKMARK_ENGINE_H */
