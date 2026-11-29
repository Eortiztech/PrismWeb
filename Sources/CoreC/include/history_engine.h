/* SPDX-License-Identifier: MIT */

#ifndef PRISM_HISTORY_ENGINE_H
#define PRISM_HISTORY_ENGINE_H

#include "core_engine.h"

#ifdef __cplusplus
extern "C" {
#endif

#define CORE_HISTORY_MAX_RECORDS 1024u

typedef struct core_history_engine core_history_engine_t;

typedef struct core_history_entry {
    uint64_t id;
    char     clean_url[512];
    size_t   url_len;
    char     title[192];
    size_t   title_len;
    char     host[128];
    size_t   host_len;
    uint32_t visit_count;
    int64_t  last_visited_unix_s;
} core_history_entry_t;

typedef struct core_history_hit {
    core_history_entry_t entry;
    int32_t              frecency_score;
} core_history_hit_t;

size_t core_history_engine_size(void);
core_history_engine_t *core_history_engine_create(pw_arena_t *arena);

/** Records visit (strictly returns PW_OK & recorded=false when is_relay_session is true). */
pw_status_t core_history_record_visit(
    core_history_engine_t *eng,
    pw_arena_t *scratch_arena,
    pw_str_view_t raw_url,
    pw_str_view_t title,
    int64_t visited_unix_s,
    bool is_relay_session,
    bool *out_recorded
);

size_t core_history_count(const core_history_engine_t *eng);

pw_status_t core_history_query(
    const core_history_engine_t *eng,
    pw_str_view_t query,
    int64_t now_unix_s,
    core_history_hit_t *out_hits,
    size_t max_out,
    size_t *out_count
);

/** In-place compacts survivors and scrubs vacated slots via core_secure_zero. */
pw_status_t core_history_purge_domain(
    core_history_engine_t *eng,
    pw_str_view_t host_or_url,
    size_t *out_removed
);

void core_history_purge_all(core_history_engine_t *eng);

#ifdef __cplusplus
}
#endif

#endif /* PRISM_HISTORY_ENGINE_H */
