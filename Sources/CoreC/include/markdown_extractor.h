/* SPDX-License-Identifier: MIT */

#ifndef PRISM_MARKDOWN_EXTRACTOR_H
#define PRISM_MARKDOWN_EXTRACTOR_H

#include "core_engine.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct core_markdown_result {
    pw_str_view_t markdown;
    size_t        estimated_tokens;
} core_markdown_result_t;

/**
 * Arena-backed streaming HTML-to-Markdown converter with deterministic YAML
 * ingestion frontmatter (`title`, `source_url`, `captured_at`, `estimated_tokens`).
 */
pw_status_t core_html_to_markdown(
    pw_arena_t *arena,
    pw_str_view_t html,
    pw_str_view_t title,
    pw_str_view_t source_url,
    pw_str_view_t captured_at_iso,
    core_markdown_result_t *out_result
);

#ifdef __cplusplus
}
#endif

#endif /* PRISM_MARKDOWN_EXTRACTOR_H */
