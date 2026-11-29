/* SPDX-License-Identifier: MIT */

#ifndef PRISM_COMPUTE_METAL_SHADER_TYPES_H
#define PRISM_COMPUTE_METAL_SHADER_TYPES_H

#ifdef __METAL_VERSION__
    #include <metal_stdlib>
    typedef metal::float4 pw_vec4_t;
    typedef metal::float2 pw_vec2_t;
    typedef uint32_t      pw_u32_t;
    #define PW_ALIGN16    alignas(16)
    #define PW_ALIGNOF(T) alignof(T)
    #define PW_STATIC_ASSERT(cond, msg) static_assert(cond, msg)
#else
    #include <stdalign.h>
    #include <stddef.h>
    #include <stdint.h>
    typedef struct pw_vec4 { _Alignas(16) float x; float y; float z; float w; } pw_vec4_t;
    typedef struct pw_vec2 { _Alignas(8)  float x; float y; } pw_vec2_t;
    typedef uint32_t pw_u32_t;
    #define PW_ALIGN16    _Alignas(16)
    #define PW_ALIGNOF(T) _Alignof(T)
    #define PW_STATIC_ASSERT(cond, msg) _Static_assert(cond, msg)
#endif

#ifdef __cplusplus
extern "C" {
#endif

#define PW_BUFFER_PRISM_BACKDROP 0u
#define PW_BUFFER_MEDIA_VIDEO    1u
#define PW_BUFFER_DEVTOOLS_OVL   2u

#define PW_MEDIA_FLAG_ANIME4K    (1u << 0)
#define PW_MEDIA_FLAG_CUBE_LUT   (1u << 1)

/** Smoked-Obsidian + Cyan-to-Magenta Optical Prism Backdrop Uniforms (64 bytes, 16B aligned). */
typedef struct pw_prism_backdrop_uniforms {
    PW_ALIGN16 pw_vec4_t obsidian_base;
    pw_vec4_t            cyan_stop;
    pw_vec4_t            magenta_stop;
    float                time_seconds;
    float                dispersion_intensity;
    float                grain_amplitude;
    float                reserved;
} pw_prism_backdrop_uniforms_t;

PW_STATIC_ASSERT(sizeof(pw_prism_backdrop_uniforms_t) == 64, "pw_prism_backdrop_uniforms_t must be 64 bytes");
PW_STATIC_ASSERT(PW_ALIGNOF(pw_prism_backdrop_uniforms_t) == 16, "pw_prism_backdrop_uniforms_t must be 16B aligned");

/** Zero-Copy VideoToolbox / Anime4K / 3D LUT Media Uniforms (48 bytes, 16B aligned). */
typedef struct pw_media_video_uniforms {
    PW_ALIGN16 pw_vec4_t grade_bcgs;   /* brightness, contrast, gamma, saturation */
    pw_vec2_t            source_px;
    pw_vec2_t            viewport_px;
    float                detail_gain;
    float                lut_intensity;
    pw_u32_t             flags;
    pw_u32_t             reserved;
} pw_media_video_uniforms_t;

PW_STATIC_ASSERT(sizeof(pw_media_video_uniforms_t) == 48, "pw_media_video_uniforms_t must be 48 bytes");
PW_STATIC_ASSERT(PW_ALIGNOF(pw_media_video_uniforms_t) == 16, "pw_media_video_uniforms_t must be 16B aligned");

#ifdef __cplusplus
}
#endif

#endif /* PRISM_COMPUTE_METAL_SHADER_TYPES_H */
