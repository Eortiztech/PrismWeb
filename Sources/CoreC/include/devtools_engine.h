/* SPDX-License-Identifier: MIT */

#ifndef PRISM_DEVTOOLS_ENGINE_H
#define PRISM_DEVTOOLS_ENGINE_H

#include "core_engine.h"

#ifdef __cplusplus
extern "C" {
#endif

#define CORE_DEVTOOLS_NET_RING_CAP      1024u
#define CORE_DEVTOOLS_CONSOLE_RING_CAP  512u
#define CORE_DEVTOOLS_MAX_FONT_FACES    128u

typedef enum core_devtools_resource_type {
    CORE_DT_RES_ALL       = 0,
    CORE_DT_RES_FETCH_XHR = 1,
    CORE_DT_RES_JS        = 2,
    CORE_DT_RES_CSS       = 3,
    CORE_DT_RES_IMG       = 4,
    CORE_DT_RES_MEDIA     = 5,
    CORE_DT_RES_BLOCKED   = 9
} core_devtools_resource_type_t;

typedef struct core_devtools_net_entry {
    uint64_t                      id;
    char                          method[16];
    size_t                        method_len;
    char                          url[512];
    size_t                        url_len;
    char                          mime_type[96];
    size_t                        mime_len;
    int32_t                       status_code;
    uint64_t                      encoded_bytes;
    uint64_t                      decoded_bytes;
    int64_t                       start_epoch_ms;
    double                        duration_ms;
    core_devtools_resource_type_t resource_type;
    bool                          blocked_by_shield;
    bool                          is_cname_cloaked;
} core_devtools_net_entry_t;

typedef enum core_devtools_console_level {
    CORE_DT_CONSOLE_LOG         = 0,
    CORE_DT_CONSOLE_INFO        = 1,
    CORE_DT_CONSOLE_WARN        = 2,
    CORE_DT_CONSOLE_ERROR       = 3,
    CORE_DT_CONSOLE_EVAL_RESULT = 4
} core_devtools_console_level_t;

typedef struct core_devtools_console_entry {
    uint64_t                      id;
    core_devtools_console_level_t level;
    int64_t                       timestamp_ms;
    uint32_t                      line_number;
    char                          source_file[128];
    size_t                        source_len;
    char                          message[512];
    size_t                        message_len;
} core_devtools_console_entry_t;

typedef struct core_devtools_color_input {
    double fg_r, fg_g, fg_b, fg_a;
    double bg_r, bg_g, bg_b;
} core_devtools_color_input_t;

typedef struct core_devtools_color_analysis {
    char   hex[16];
    size_t hex_len;
    char   rgb_css[48];
    size_t rgb_len;
    char   hsl_css[48];
    size_t hsl_len;
    char   oklch_css[64];
    size_t oklch_len;
    double contrast_ratio;
    bool   pass_aa_normal;
    bool   pass_aaa_normal;
    bool   pass_aa_large;
} core_devtools_color_analysis_t;

typedef struct core_devtools_font_face {
    char     family[128];
    size_t   family_len;
    uint32_t weight_numeric;
    char     weight_label[32];
    size_t   weight_label_len;
    char     style[24];
    size_t   style_len;
    bool     is_loaded;
    uint32_t source_type; /* 0=system, 1=woff2, 2=woff, 3=ttf */
} core_devtools_font_face_t;

typedef struct core_devtools_tab core_devtools_tab_t;

size_t core_devtools_tab_size(void);
core_devtools_tab_t *core_devtools_tab_create(pw_arena_t *arena);
pw_status_t core_devtools_record_request(core_devtools_tab_t *tab, const core_devtools_net_entry_t *entry, uint64_t *out_id);
size_t core_devtools_request_count(const core_devtools_tab_t *tab);
pw_status_t core_devtools_get_request(const core_devtools_tab_t *tab, size_t chrono_idx, core_devtools_net_entry_t *out_entry);
pw_status_t core_devtools_export_har(const core_devtools_tab_t *tab, pw_arena_t *arena, pw_str_view_t page_title, pw_str_view_t *out_json);
pw_status_t core_devtools_format_curl(const core_devtools_net_entry_t *entry, pw_arena_t *arena, pw_str_view_t *out_curl);
pw_status_t core_devtools_record_console(core_devtools_tab_t *tab, core_devtools_console_level_t level, int64_t ts_ms, pw_str_view_t source, uint32_t line, pw_str_view_t msg, uint64_t *out_id);
size_t core_devtools_console_count(const core_devtools_tab_t *tab);
pw_status_t core_devtools_get_console(const core_devtools_tab_t *tab, size_t chrono_idx, core_devtools_console_entry_t *out_entry);
void core_devtools_tab_scrub_all(core_devtools_tab_t *tab);

pw_status_t core_devtools_analyze_color(const core_devtools_color_input_t *input, core_devtools_color_analysis_t *out_analysis);
pw_status_t core_devtools_normalize_font_face(pw_str_view_t family, pw_str_view_t weight, pw_str_view_t style, pw_str_view_t status, pw_str_view_t source_hint, core_devtools_font_face_t *out_face);

#ifdef __cplusplus
}
#endif

#endif /* PRISM_DEVTOOLS_ENGINE_H */
