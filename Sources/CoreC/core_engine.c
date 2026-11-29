/* SPDX-License-Identifier: MIT */

#define __STDC_WANT_LIB_EXT1__ 1

#include "core_engine.h"

#include <stdatomic.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

struct pw_arena {
    uint8_t *base;
    size_t   capacity;
    size_t   offset;
};

struct core_shield_counters {
    _Atomic uint64_t ads_blocked;
    _Atomic uint64_t social_blocked;
    _Atomic uint64_t params_stripped;
    _Atomic uint64_t cname_blocked;
};

static char ce_lower(char c) {
    return (c >= 'A' && c <= 'Z') ? (char)(c + ('a' - 'A')) : c;
}

uint32_t pw_core_abi_version(void) {
    return PRISM_CORE_ABI_VERSION;
}

size_t pw_arena_header_size(void) {
    return (sizeof(struct pw_arena) + 15u) & ~((size_t)15u);
}

pw_arena_t *pw_arena_create_in_buffer(uint8_t *backing_buffer, size_t capacity_bytes) {
    size_t hdr = pw_arena_header_size();
    if (backing_buffer == NULL || capacity_bytes <= hdr) {
        return NULL;
    }
    pw_arena_t *arena = (pw_arena_t *)backing_buffer;
    arena->base = backing_buffer + hdr;
    arena->capacity = capacity_bytes - hdr;
    arena->offset = 0u;
    return arena;
}

void *pw_arena_alloc(pw_arena_t *arena, size_t size_bytes, size_t alignment) {
    if (arena == NULL || size_bytes == 0u) {
        return NULL;
    }
    if (alignment == 0u || (alignment & (alignment - 1u)) != 0u) {
        return NULL;
    }
    size_t mask = alignment - 1u;
    size_t aligned = (arena->offset + mask) & ~mask;
    if (aligned > arena->capacity || size_bytes > (arena->capacity - aligned)) {
        return NULL;
    }
    void *ptr = arena->base + aligned;
    arena->offset = aligned + size_bytes;
    return ptr;
}

void pw_arena_reset(pw_arena_t *arena) {
    if (arena != NULL) {
        arena->offset = 0u;
    }
}

size_t pw_arena_used_bytes(const pw_arena_t *arena) {
    return arena != NULL ? arena->offset : 0u;
}

void core_secure_zero(void *ptr, size_t len) {
    if (ptr == NULL || len == 0u) {
        return;
    }
#if defined(__STDC_LIB_EXT1__) || defined(__APPLE__)
    (void)memset_s(ptr, len, 0, len);
#endif
    volatile uint8_t *vp = (volatile uint8_t *)ptr;
    for (size_t i = 0u; i < len; i++) {
        vp[i] = 0u;
    }
}

static bool ce_eq_ci_lit(const char *s, size_t len, const char *lit) {
    size_t i = 0u;
    while (i < len && lit[i] != '\0') {
        if (ce_lower(s[i]) != ce_lower(lit[i])) {
            return false;
        }
        i++;
    }
    return i == len && lit[i] == '\0';
}

static bool ce_ends_with_ci_lit(const char *s, size_t len, const char *suf) {
    size_t slen = strlen(suf);
    if (len < slen) { return false; }
    return ce_eq_ci_lit(s + (len - slen), slen, suf);
}

static bool ce_parse_ipv4(const char *s, size_t len, uint8_t out[4]) {
    size_t idx = 0u;
    for (size_t part = 0u; part < 4u; part++) {
        if (idx >= len || s[idx] < '0' || s[idx] > '9') { return false; }
        uint32_t acc = 0u;
        size_t digits = 0u;
        while (idx < len && s[idx] >= '0' && s[idx] <= '9') {
            acc = acc * 10u + (uint32_t)(s[idx] - '0');
            if (acc > 255u) { return false; }
            idx++;
            digits++;
        }
        if (digits == 0u) { return false; }
        out[part] = (uint8_t)acc;
        if (part < 3u) {
            if (idx >= len || s[idx] != '.') { return false; }
            idx++;
        }
    }
    return idx == len;
}

bool core_is_private_or_local_host(const char *host, size_t len) {
    if (host == NULL || len == 0u) {
        return false;
    }
    while (len > 0u && host[len - 1u] == '.') {
        len--;
    }
    if (len >= 2u && host[0] == '[' && host[len - 1u] == ']') {
        host++;
        len -= 2u;
    }
    if (ce_eq_ci_lit(host, len, "localhost") ||
        ce_ends_with_ci_lit(host, len, ".localhost") ||
        ce_ends_with_ci_lit(host, len, ".local") ||
        ce_eq_ci_lit(host, len, "::1") ||
        ce_eq_ci_lit(host, len, "0:0:0:0:0:0:0:1")) {
        return true;
    }
    uint8_t ip[4];
    if (ce_parse_ipv4(host, len, ip)) {
        if (ip[0] == 127u || ip[0] == 10u || ip[0] == 0u) { return true; }
        if (ip[0] == 192u && ip[1] == 168u) { return true; }
        if (ip[0] == 172u && ip[1] >= 16u && ip[1] <= 31u) { return true; }
        if (ip[0] == 169u && ip[1] == 254u) { return true; }
        if (ip[0] == 100u && ip[1] >= 64u && ip[1] <= 127u) { return true; }
    }
    return false;
}

int32_t pw_fuzzy_score(pw_str_view_t query, pw_str_view_t candidate) {
    if (query.len == 0u) {
        return 0;
    }
    if (query.data == NULL || candidate.data == NULL || query.len > candidate.len) {
        return -1;
    }
    size_t qi = 0u;
    int32_t score = 0;
    int32_t streak = 0;
    for (size_t ci = 0u; ci < candidate.len && qi < query.len; ci++) {
        if (ce_lower(candidate.data[ci]) == ce_lower(query.data[qi])) {
            score += 10 + streak * 5;
            if (ci == 0u || candidate.data[ci - 1u] == ' ' || candidate.data[ci - 1u] == '/' || candidate.data[ci - 1u] == '.') {
                score += 15;
            }
            streak++;
            qi++;
        } else {
            streak = 0;
            score -= 1;
        }
    }
    return (qi == query.len) ? score : -1;
}

size_t core_shield_counters_size(void) {
    return sizeof(struct core_shield_counters);
}

core_shield_counters_t *core_shield_counters_create(pw_arena_t *arena) {
    core_shield_counters_t *c = (core_shield_counters_t *)pw_arena_alloc(arena, sizeof(struct core_shield_counters), 16u);
    if (c != NULL) {
        core_shield_counters_reset(c);
    }
    return c;
}

void core_shield_counters_add(core_shield_counters_t *c, uint64_t ads, uint64_t social, uint64_t params, uint64_t cname) {
    if (c == NULL) { return; }
    if (ads > 0u)    { atomic_fetch_add_explicit(&c->ads_blocked, ads, memory_order_relaxed); }
    if (social > 0u) { atomic_fetch_add_explicit(&c->social_blocked, social, memory_order_relaxed); }
    if (params > 0u) { atomic_fetch_add_explicit(&c->params_stripped, params, memory_order_relaxed); }
    if (cname > 0u)  { atomic_fetch_add_explicit(&c->cname_blocked, cname, memory_order_relaxed); }
}

void core_shield_counters_read(const core_shield_counters_t *c, core_shield_snapshot_t *out_snap) {
    if (out_snap == NULL) { return; }
    memset(out_snap, 0, sizeof(*out_snap));
    if (c == NULL) { return; }
    out_snap->ads_blocked = atomic_load_explicit(&c->ads_blocked, memory_order_relaxed);
    out_snap->social_blocked = atomic_load_explicit(&c->social_blocked, memory_order_relaxed);
    out_snap->params_stripped = atomic_load_explicit(&c->params_stripped, memory_order_relaxed);
    out_snap->cname_blocked = atomic_load_explicit(&c->cname_blocked, memory_order_relaxed);
}

void core_shield_counters_reset(core_shield_counters_t *c) {
    if (c == NULL) { return; }
    atomic_store_explicit(&c->ads_blocked, 0u, memory_order_relaxed);
    atomic_store_explicit(&c->social_blocked, 0u, memory_order_relaxed);
    atomic_store_explicit(&c->params_stripped, 0u, memory_order_relaxed);
    atomic_store_explicit(&c->cname_blocked, 0u, memory_order_relaxed);
}
