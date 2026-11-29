/* SPDX-License-Identifier: MIT */

#ifndef PRISM_URL_SANITIZER_H
#define PRISM_URL_SANITIZER_H

#include "core_engine.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct core_url_sanitize_result {
    pw_str_view_t clean_url;
    uint32_t      stripped_param_count;
    bool          was_deamped;
} core_url_sanitize_result_t;

typedef struct core_https_upgrade_result {
    pw_str_view_t result_url;
    bool          upgraded;
    bool          bypassed_local;
    bool          bypassed_allowlist;
} core_https_upgrade_result_t;

pw_status_t core_sanitize_url(
    pw_arena_t *arena,
    pw_str_view_t raw_url,
    core_url_sanitize_result_t *out_result
);

pw_status_t core_deamp_url(
    pw_arena_t *arena,
    pw_str_view_t raw_url,
    core_url_sanitize_result_t *out_result
);

pw_status_t core_upgrade_to_https(
    pw_arena_t *arena,
    pw_str_view_t raw_url,
    const pw_str_view_t *fallback_allowlist,
    size_t allowlist_count,
    core_https_upgrade_result_t *out_result
);

bool core_cname_is_blocked(const char *canonical_host, size_t canonical_host_len);

pw_status_t core_extract_registrable_domain(
    pw_str_view_t input_host_or_url,
    char *out_buf,
    size_t out_cap,
    size_t *out_len
);

#ifdef __cplusplus
}
#endif

#endif /* PRISM_URL_SANITIZER_H */
