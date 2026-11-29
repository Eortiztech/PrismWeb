// SPDX-License-Identifier: MIT

#include <metal_stdlib>
#include "shader_types.h"
#include "overlay_types.h"

using namespace metal;

struct PWVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex PWVertexOut pw_fullscreen_vertex(uint vid [[vertex_id]]) {
    const float2 pos[3] = { float2(-1.0f, -1.0f), float2(3.0f, -1.0f), float2(-1.0f, 3.0f) };
    const float2 uv[3]  = { float2(0.0f, 1.0f),   float2(2.0f, 1.0f),  float2(0.0f, -1.0f) };
    PWVertexOut out;
    out.position = float4(pos[vid], 0.0f, 1.0f);
    out.uv = uv[vid];
    return out;
}

// 1. Smoked-Obsidian + Cyan-to-Magenta Optical Prism Backdrop Shader
fragment float4 pw_prism_backdrop_fragment(
    PWVertexOut in [[stage_in]],
    constant pw_prism_backdrop_uniforms_t &u [[buffer(PW_BUFFER_PRISM_BACKDROP)]]
) {
    const float2 uv = clamp(in.uv, 0.0f, 1.0f);
    const float2 centered = uv - float2(0.5f, 0.5f);
    const float radial = exp(-dot(centered, centered) * 3.2f);
    const float fan = smoothstep(0.35f, 0.95f, uv.x) * exp(-abs(uv.y - 0.5f) * 4.5f);
    const float3 spectrum = mix(u.cyan_stop.rgb, u.magenta_stop.rgb, clamp(uv.y * 1.4f - 0.2f, 0.0f, 1.0f));
    const float3 col = u.obsidian_base.rgb + spectrum * (fan * u.dispersion_intensity + radial * 0.06f);
    return float4(clamp(col, 0.0f, 1.0f), 1.0f);
}

// 2. Zero-Copy VideoToolbox Anime4K + Color Grading Compute Kernel
kernel void pw_media_video_compute_kernel(
    texture2d<float, access::read>  src_tex [[texture(0)]],
    texture2d<float, access::write> dst_tex [[texture(1)]],
    constant pw_media_video_uniforms_t &u   [[buffer(PW_BUFFER_MEDIA_VIDEO)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= dst_tex.get_width() || gid.y >= dst_tex.get_height()) { return; }
    const uint2 max_c = uint2(src_tex.get_width() - 1u, src_tex.get_height() - 1u);
    const uint2 c = min(gid, max_c);
    float4 px = src_tex.read(c);
    float3 rgb = px.rgb;

    if ((u.flags & PW_MEDIA_FLAG_ANIME4K) != 0u) {
        const float3 blur = 0.25f * (
            src_tex.read(uint2(c.x > 0u ? c.x - 1u : 0u, c.y)).rgb +
            src_tex.read(uint2(min(c.x + 1u, max_c.x), c.y)).rgb +
            src_tex.read(uint2(c.x, c.y > 0u ? c.y - 1u : 0u)).rgb +
            src_tex.read(uint2(c.x, min(c.y + 1u, max_c.y))).rgb
        );
        rgb = clamp(rgb + (rgb - blur) * clamp(u.detail_gain, 0.0f, 1.5f), 0.0f, 1.0f);
    }

    rgb = clamp((rgb - 0.5f) * max(u.grade_bcgs.y, 0.1f) + 0.5f + u.grade_bcgs.x, 0.0f, 1.0f);
    dst_tex.write(float4(rgb, px.a), gid);
}

// 3. DevTools Box-Model, CSS Grid & Flexbox Transparent Overlay Shader
static inline bool pw_in_rect(float2 p, float4 r) {
    return r.z > 0.0f && r.w > 0.0f && p.x >= r.x && p.x <= (r.x + r.z) && p.y >= r.y && p.y <= (r.y + r.w);
}

static inline bool pw_on_edge(float2 p, float4 r, float t) {
    if (!pw_in_rect(p, r)) { return false; }
    return (p.x - r.x) <= t || ((r.x + r.z) - p.x) <= t || (p.y - r.y) <= t || ((r.y + r.w) - p.y) <= t;
}

fragment float4 pw_devtools_overlay_fragment(
    PWVertexOut in [[stage_in]],
    constant pw_devtools_overlay_uniforms_t &u [[buffer(PW_BUFFER_DEVTOOLS_OVL)]]
) {
    if ((u.flags & PW_OVERLAY_FLAG_ENABLED) == 0u) { return float4(0.0f); }
    const float2 p = in.position.xy / max(u.backing_scale, 1.0f);
    float4 col = float4(0.0f);

    if ((u.flags & PW_OVERLAY_FLAG_BOX_MODEL) != 0u) {
        if (pw_in_rect(p, u.content_rect)) {
            col = pw_on_edge(p, u.content_rect, 1.0f) ? float4(0.0f, 0.96f, 1.0f, 0.92f) : float4(0.0f, 0.86f, 1.0f, 0.28f);
        } else if (pw_in_rect(p, u.padding_rect)) {
            col = float4(0.28f, 0.84f, 0.48f, 0.28f);
        } else if (pw_in_rect(p, u.border_rect)) {
            col = float4(0.98f, 0.84f, 0.26f, 0.32f);
        } else if (pw_in_rect(p, u.margin_rect)) {
            col = float4(0.96f, 0.60f, 0.20f, 0.28f);
        }
    }

    if ((u.flags & PW_OVERLAY_FLAG_CSS_GRID) != 0u && pw_in_rect(p, u.container_rect)) {
        const float2 rel = p - u.container_rect.xy;
        const float cols = float(max(u.grid_cols, 1u));
        const float track = max(u.container_rect.z / cols, 4.0f);
        if ((fmod(rel.x, track) <= 1.0f && fmod(rel.y, 8.0f) < 4.0f) || pw_on_edge(p, u.container_rect, 1.25f)) {
            col = float4(0.64f, 0.36f, 1.0f, 0.88f);
        }
    }

    if ((u.flags & PW_OVERLAY_FLAG_CSS_FLEX) != 0u && pw_in_rect(p, u.container_rect)) {
        const float2 rel = p - u.container_rect.xy;
        if (pw_on_edge(p, u.container_rect, 1.5f) && fmod(rel.x + rel.y, 10.0f) < 5.0f) {
            col = float4(0.98f, 0.24f, 0.68f, 0.90f);
        }
    }
    return col;
}
