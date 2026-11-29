/* SPDX-License-Identifier: MIT */

#include "bookmark_engine.h"

#include <stddef.h>
#include <stdint.h>
#include <string.h>

struct core_bookmark_index {
    core_bookmark_record_t records[CORE_BOOKMARK_MAX_ENTRIES];
    size_t                 count;
};

static char bm_lower(char c) {
    return (c >= 'A' && c <= 'Z') ? (char)(c + ('a' - 'A')) : c;
}

static bool bm_eq_ci(const char *a, size_t alen, const char *b, size_t blen) {
    if (alen != blen) { return false; }
    for (size_t i = 0u; i < alen; i++) {
        if (bm_lower(a[i]) != bm_lower(b[i])) { return false; }
    }
    return true;
}

size_t core_bookmark_index_size(void) {
    return sizeof(struct core_bookmark_index);
}

core_bookmark_index_t *core_bookmark_index_create(pw_arena_t *arena) {
    core_bookmark_index_t *idx = (core_bookmark_index_t *)pw_arena_alloc(arena, sizeof(struct core_bookmark_index), 16u);
    if (idx != NULL) {
        memset(idx, 0, sizeof(*idx));
    }
    return idx;
}

pw_status_t core_bookmark_index_upsert(core_bookmark_index_t *idx, const core_bookmark_record_t *rec) {
    if (idx == NULL || rec == NULL) {
        return PW_ERR_INVALID_ARG;
    }
    for (size_t i = 0u; i < idx->count; i++) {
        if (idx->records[i].id == rec->id) {
            idx->records[i] = *rec;
            return PW_OK;
        }
    }
    if (idx->count >= CORE_BOOKMARK_MAX_ENTRIES) {
        return PW_ERR_LIMIT_REACHED;
    }
    idx->records[idx->count++] = *rec;
    return PW_OK;
}

size_t core_bookmark_index_count(const core_bookmark_index_t *idx) {
    return idx != NULL ? idx->count : 0u;
}

bool core_bookmark_lookup_keyword(
    const core_bookmark_index_t *idx,
    pw_str_view_t keyword,
    core_bookmark_record_t *out_rec
) {
    if (idx == NULL || keyword.data == NULL || keyword.len == 0u || out_rec == NULL) {
        return false;
    }
    for (size_t i = 0u; i < idx->count; i++) {
        if (idx->records[i].keyword_len > 0u &&
            bm_eq_ci(idx->records[i].keyword, idx->records[i].keyword_len, keyword.data, keyword.len)) {
            *out_rec = idx->records[i];
            return true;
        }
    }
    return false;
}

pw_status_t core_bookmark_query_by_tag(
    const core_bookmark_index_t *idx,
    pw_str_view_t tag,
    uint64_t *out_ids,
    size_t max_out,
    size_t *out_count
) {
    if (idx == NULL || tag.data == NULL || out_count == NULL) {
        return PW_ERR_INVALID_ARG;
    }
    *out_count = 0u;
    if (out_ids == NULL || max_out == 0u) {
        return PW_OK;
    }
    size_t matched = 0u;
    for (size_t i = 0u; i < idx->count && matched < max_out; i++) {
        const core_bookmark_record_t *r = &idx->records[i];
        for (size_t t = 0u; t < r->tag_count && t < CORE_BOOKMARK_MAX_TAGS; t++) {
            if (bm_eq_ci(r->tags[t], r->tag_lens[t], tag.data, tag.len)) {
                out_ids[matched++] = r->id;
                break;
            }
        }
    }
    *out_count = matched;
    return PW_OK;
}
