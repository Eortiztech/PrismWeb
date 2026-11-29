/* SPDX-License-Identifier: MIT */

#ifndef PRISM_COMPUTE_METAL_OVERLAY_TYPES_H
#define PRISM_COMPUTE_METAL_OVERLAY_TYPES_H

#include "shader_types.h"

#ifdef __cplusplus
extern "C" {
#endif

#define PW_OVERLAY_FLAG_ENABLED   (1u << 0)
#define PW_OVERLAY_FLAG_BOX_MODEL (1u << 1)
#define PW_OVERLAY_FLAG_CSS_GRID  (1u << 2)
#define PW_OVERLAY_FLAG_CSS_FLEX  (1u << 3)

/** DevTools Box-Model, CSS Grid & Flexbox Overlay Uniforms (112 bytes, 16B aligned). */
typedef struct pw_devtools_overlay_uniforms {
    PW_ALIGN16 pw_vec4_t content_rect;
    pw_vec4_t            padding_rect;
    pw_vec4_t            border_rect;
    pw_vec4_t            margin_rect;
    pw_vec4_t            container_rect;
    pw_vec2_t            viewport_size_px;
    pw_vec2_t            grid_gap_px;
    pw_u32_t             grid_cols;
    pw_u32_t             grid_rows;
    pw_u32_t             flags;
    float                backing_scale;
} pw_devtools_overlay_uniforms_t;

PW_STATIC_ASSERT(sizeof(pw_devtools_overlay_uniforms_t) == 112, "pw_devtools_overlay_uniforms_t must be 112 bytes");
PW_STATIC_ASSERT(PW_ALIGNOF(pw_devtools_overlay_uniforms_t) == 16, "pw_devtools_overlay_uniforms_t must be 16B aligned");
#ifndef __METAL_VERSION__
PW_STATIC_ASSERT(offsetof(pw_devtools_overlay_uniforms_t, flags) == 104, "flags offset must be 104");
#endif

#ifdef __cplusplus
}
#endif

#endif /* PRISM_COMPUTE_METAL_OVERLAY_TYPES_H */
