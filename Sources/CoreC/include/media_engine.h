/* SPDX-License-Identifier: MIT */

#ifndef PRISM_MEDIA_ENGINE_H
#define PRISM_MEDIA_ENGINE_H

#include "core_engine.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef enum core_media_route {
    CORE_MEDIA_ROUTE_NONE                = 0,
    CORE_MEDIA_ROUTE_DIRECT_NATIVE       = 1,
    CORE_MEDIA_ROUTE_MSE_HANDOFF         = 2,
    CORE_MEDIA_ROUTE_WEBKIT_DRM_FALLBACK = 3
} core_media_route_t;

typedef enum core_media_cmd_kind {
    CORE_MEDIA_CMD_PLAY_PAUSE     = 1,
    CORE_MEDIA_CMD_SEEK_REL       = 2,
    CORE_MEDIA_CMD_SET_SPEED      = 3,
    CORE_MEDIA_CMD_SET_SHADER     = 4,
    CORE_MEDIA_CMD_FRAME_STEP     = 5,
    CORE_MEDIA_CMD_CYCLE_SUBTITLE = 6,
    CORE_MEDIA_CMD_CYCLE_AUDIO    = 7,
    CORE_MEDIA_CMD_TOGGLE_MUTE    = 8
} core_media_cmd_kind_t;

typedef struct core_media_cmd {
    core_media_cmd_kind_t kind;
    double                scalar_value;
    int32_t               int_value;
} core_media_cmd_t;

typedef struct core_media_ring core_media_ring_t;

core_media_route_t core_classify_media_target(const char *url, size_t url_len, bool has_eme_drm);

size_t core_media_ring_size(void);
core_media_ring_t *core_media_ring_create(pw_arena_t *arena);
bool core_media_ring_push(core_media_ring_t *ring, const core_media_cmd_t *cmd);
bool core_media_ring_pop(core_media_ring_t *ring, core_media_cmd_t *out_cmd);

#ifdef __cplusplus
}
#endif

#endif /* PRISM_MEDIA_ENGINE_H */
