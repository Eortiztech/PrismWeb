/* SPDX-License-Identifier: MIT */

#include "history_engine.h"
#include "url_sanitizer.h"

#include <stddef.h>
#include <stdint.h>
#include <string.h>

struct core_history_engine {
    core_history_entry_t entries[CORE_HISTORY_MAX_RECORDS];
    size_t               count;
    uint64_t             next_id;
};

static char he_lower(char c) {
    return (c >= 'A' && c <= 'Z') ? (char)(c + ('a' - 'A')) : c;
}

static bool he_contains_ci(const char *hay, size_t hlen, const char *ndl, size_t nlen) {
    if (nlen == 0u) { return true; }
    if (nlen > hlen) { return false; }
    for (size_t i = 0u; i <= hlen - nlen; i++) {
        bool ok = true;
        for (size_t j = 0u; j < nlen; j++) {
            if (he_lower(hay[i + j]) != he_lower(ndl[j])) { ok = false; break; }
        }
        if (ok) { return true; }
    }
    return false;
}

size_t core_history_engine_size(void) {
    return sizeof(struct core_history_engine);
}

core_history_engine_t *core_history_engine_create(pw_arena_t *arena) {
    core_history_engine_t *eng = (core_history_engine_t *)pw_arena_alloc(arena, sizeof(struct core_history_engine), 16u);
    if (eng != NULL) {
        memset(eng, 0, sizeof(*eng));
        eng->next_id = 1u;
    }
    return eng;
}

pw_status_t core_history_record_visit(
    core_history_engine_t *eng,
    pw_arena_t *scratch_arena,
    pw_str_view_t raw_url,
    pw_str_view_t title,
    int64_t visited_unix_s,
    bool is_relay_session,
    bool *out_recorded
) {
    if (eng == NULL || scratch_arena == NULL || raw_url.data == NULL) {
        return PW_ERR_INVALID_ARG;
    }
    if (out_recorded != NULL) { *out_recorded = false; }
    if (is_relay_session) {
        return PW_OK;
    }

    core_url_sanitize_result_t san;
    pw_status_t st = core_deamp_url(scratch_arena, raw_url, &san);
    if (st != PW_OK) { return st; }

    for (size_t i = 0u; i < eng->count; i++) {
        if (eng->entries[i].url_len == san.clean_url.len &&
            memcmp(eng->entries[i].clean_url, san.clean_url.data, san.clean_url.len) == 0) {
            eng->entries[i].visit_count++;
            eng->entries[i].last_visited_unix_s = visited_unix_s;
            if (out_recorded != NULL) { *out_recorded = true; }
            return PW_OK;
        }
    }

    if (eng->count >= CORE_HISTORY_MAX_RECORDS) {
        return PW_ERR_LIMIT_REACHED;
    }
    core_history_entry_t *e = &eng->entries[eng->count++];
    memset(e, 0, sizeof(*e));
    e->id = eng->next_id++;
    e->url_len = san.clean_url.len < sizeof(e->clean_url) ? san.clean_url.len : (sizeof(e->clean_url) - 1u);
    memcpy(e->clean_url, san.clean_url.data, e->url_len);
    e->clean_url[e->url_len] = '\0';

    if (title.data != NULL && title.len > 0u) {
        e->title_len = title.len < sizeof(e->title) ? title.len : (sizeof(e->title) - 1u);
        memcpy(e->title, title.data, e->title_len);
        e->title[e->title_len] = '\0';
    }
    (void)core_extract_registrable_domain(san.clean_url, e->host, sizeof(e->host), &e->host_len);
    e->visit_count = 1u;
    e->last_visited_unix_s = visited_unix_s;

    if (out_recorded != NULL) { *out_recorded = true; }
    return PW_OK;
}

size_t core_history_count(const core_history_engine_t *eng) {
    return eng != NULL ? eng->count : 0u;
}

pw_status_t core_history_query(
    const core_history_engine_t *eng,
    pw_str_view_t query,
    int64_t now_unix_s,
    core_history_hit_t *out_hits,
    size_t max_out,
    size_t *out_count
) {
    if (eng == NULL || out_count == NULL) { return PW_ERR_INVALID_ARG; }
    *out_count = 0u;
    if (out_hits == NULL || max_out == 0u) { return PW_OK; }

    size_t matched = 0u;
    for (size_t i = 0u; i < eng->count && matched < max_out; i++) {
        const core_history_entry_t *e = &eng->entries[i];
        if (query.data != NULL && query.len > 0u) {
            if (!he_contains_ci(e->clean_url, e->url_len, query.data, query.len) &&
                !he_contains_ci(e->title, e->title_len, query.data, query.len)) {
                continue;
            }
        }
        int64_t age = now_unix_s > e->last_visited_unix_s ? (now_unix_s - e->last_visited_unix_s) : 0;
        int32_t recency = (age <= 14400) ? 100 : (age <= 86400 ? 70 : (age <= 604800 ? 40 : 15));
        int32_t freq = (int32_t)(e->visit_count > 100u ? 100u : e->visit_count) * 10;
        out_hits[matched].entry = *e;
        out_hits[matched].frecency_score = recency + freq;
        matched++;
    }
    *out_count = matched;
    return PW_OK;
}

pw_status_t core_history_purge_domain(
    core_history_engine_t *eng,
    pw_str_view_t host_or_url,
    size_t *out_removed
) {
    if (eng == NULL || host_or_url.data == NULL) { return PW_ERR_INVALID_ARG; }
    char target_dom[128] = { 0 };
    size_t target_len = 0u;
    if (core_extract_registrable_domain(host_or_url, target_dom, sizeof(target_dom), &target_len) != PW_OK) {
        return PW_ERR_INVALID_URL;
    }

    size_t write_idx = 0u;
    size_t removed = 0u;
    for (size_t i = 0u; i < eng->count; i++) {
        if (eng->entries[i].host_len == target_len &&
            memcmp(eng->entries[i].host, target_dom, target_len) == 0) {
            removed++;
            continue;
        }
        if (write_idx != i) {
            eng->entries[write_idx] = eng->entries[i];
        }
        write_idx++;
    }
    if (removed > 0u) {
        core_secure_zero(&eng->entries[write_idx], (eng->count - write_idx) * sizeof(core_history_entry_t));
        eng->count = write_idx;
    }
    if (out_removed != NULL) { *out_removed = removed; }
    return PW_OK;
}

void core_history_purge_all(core_history_engine_t *eng) {
    if (eng == NULL) { return; }
    core_secure_zero(eng->entries, sizeof(eng->entries));
    eng->count = 0u;
}
