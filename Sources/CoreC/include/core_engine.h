/* SPDX-License-Identifier: MIT */

#ifndef PRISM_CORE_ENGINE_H
#define PRISM_CORE_ENGINE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define PRISM_CORE_ABI_VERSION 1u

typedef enum pw_status {
    PW_OK                   = 0,
    PW_ERR_INVALID_ARG      = 1,
    PW_ERR_OUT_OF_MEMORY    = 2,
    PW_ERR_BUFFER_TOO_SMALL = 3,
    PW_ERR_NOT_FOUND        = 4,
    PW_ERR_LIMIT_REACHED    = 5,
    PW_ERR_INVALID_URL      = 6
} pw_status_t;

typedef struct pw_str_view {
    const char *data;
    size_t      len;
} pw_str_view_t;

typedef struct pw_arena pw_arena_t;

uint32_t pw_core_abi_version(void);
size_t pw_arena_header_size(void);
pw_arena_t *pw_arena_create_in_buffer(uint8_t *backing_buffer, size_t capacity_bytes);
void *pw_arena_alloc(pw_arena_t *arena, size_t size_bytes, size_t alignment);
void pw_arena_reset(pw_arena_t *arena);
size_t pw_arena_used_bytes(const pw_arena_t *arena);

/** Deterministic memory scrubbing using volatile barrier / Annex K memset_s. */
void core_secure_zero(void *ptr, size_t len);

/** Returns true for localhost, 127.0.0.0/8, ::1, *.local, and RFC 1918 private IPs. */
bool core_is_private_or_local_host(const char *host, size_t len);

/** Zero-allocation fuzzy match score (returns < 0 on non-match). */
int32_t pw_fuzzy_score(pw_str_view_t query, pw_str_view_t candidate);

/* C11 <stdatomic.h> Per-Tab Telemetry Shield Counters */
typedef struct core_shield_counters core_shield_counters_t;
typedef struct core_shield_snapshot {
    uint64_t ads_blocked;
    uint64_t social_blocked;
    uint64_t params_stripped;
    uint64_t cname_blocked;
} core_shield_snapshot_t;

size_t core_shield_counters_size(void);
core_shield_counters_t *core_shield_counters_create(pw_arena_t *arena);
void core_shield_counters_add(core_shield_counters_t *c, uint64_t ads, uint64_t social, uint64_t params, uint64_t cname);
void core_shield_counters_read(const core_shield_counters_t *c, core_shield_snapshot_t *out_snap);
void core_shield_counters_reset(core_shield_counters_t *c);

#ifdef __cplusplus
}
#endif

#endif /* PRISM_CORE_ENGINE_H */
