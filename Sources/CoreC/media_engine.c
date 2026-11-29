/* SPDX-License-Identifier: MIT */

#include "media_engine.h"

#include <stdatomic.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#define CORE_MEDIA_RING_CAP 64u

struct core_media_ring {
    core_media_cmd_t slots[CORE_MEDIA_RING_CAP];
    _Atomic size_t   head;
    _Atomic size_t   tail;
};

static char me_lower(char c) {
    return (c >= 'A' && c <= 'Z') ? (char)(c + ('a' - 'A')) : c;
}

static bool me_contains_ci(const char *s, size_t len, const char *lit) {
    size_t n = strlen(lit);
    if (n == 0u || n > len) { return false; }
    for (size_t i = 0u; i + n <= len; i++) {
        bool ok = true;
        for (size_t j = 0u; j < n; j++) {
            if (me_lower(s[i + j]) != me_lower(lit[j])) { ok = false; break; }
        }
        if (ok) { return true; }
    }
    return false;
}

core_media_route_t core_classify_media_target(const char *url, size_t url_len, bool has_eme_drm) {
    if (url == NULL || url_len == 0u) {
        return CORE_MEDIA_ROUTE_NONE;
    }
    if (has_eme_drm ||
        me_contains_ci(url, url_len, "netflix.com") ||
        me_contains_ci(url, url_len, "disneyplus.com") ||
        me_contains_ci(url, url_len, "tv.apple.com") ||
        me_contains_ci(url, url_len, "primevideo.com")) {
        return CORE_MEDIA_ROUTE_WEBKIT_DRM_FALLBACK;
    }
    if (me_contains_ci(url, url_len, ".mkv") ||
        me_contains_ci(url, url_len, ".mp4") ||
        me_contains_ci(url, url_len, ".m3u8") ||
        me_contains_ci(url, url_len, ".mpd") ||
        me_contains_ci(url, url_len, ".flac")) {
        return CORE_MEDIA_ROUTE_DIRECT_NATIVE;
    }
    if (me_contains_ci(url, url_len, "youtube.com/watch") ||
        me_contains_ci(url, url_len, "youtu.be/") ||
        me_contains_ci(url, url_len, "twitch.tv/") ||
        me_contains_ci(url, url_len, "vimeo.com/")) {
        return CORE_MEDIA_ROUTE_MSE_HANDOFF;
    }
    return CORE_MEDIA_ROUTE_NONE;
}

size_t core_media_ring_size(void) {
    return sizeof(struct core_media_ring);
}

core_media_ring_t *core_media_ring_create(pw_arena_t *arena) {
    core_media_ring_t *r = (core_media_ring_t *)pw_arena_alloc(arena, sizeof(struct core_media_ring), 16u);
    if (r != NULL) {
        memset(r->slots, 0, sizeof(r->slots));
        atomic_store_explicit(&r->head, 0u, memory_order_relaxed);
        atomic_store_explicit(&r->tail, 0u, memory_order_relaxed);
    }
    return r;
}

bool core_media_ring_push(core_media_ring_t *ring, const core_media_cmd_t *cmd) {
    if (ring == NULL || cmd == NULL) { return false; }
    size_t h = atomic_load_explicit(&ring->head, memory_order_relaxed);
    size_t next = (h + 1u) % CORE_MEDIA_RING_CAP;
    if (next == atomic_load_explicit(&ring->tail, memory_order_acquire)) {
        return false;
    }
    ring->slots[h] = *cmd;
    atomic_store_explicit(&ring->head, next, memory_order_release);
    return true;
}

bool core_media_ring_pop(core_media_ring_t *ring, core_media_cmd_t *out_cmd) {
    if (ring == NULL || out_cmd == NULL) { return false; }
    size_t t = atomic_load_explicit(&ring->tail, memory_order_relaxed);
    if (t == atomic_load_explicit(&ring->head, memory_order_acquire)) {
        return false;
    }
    *out_cmd = ring->slots[t];
    atomic_store_explicit(&ring->tail, (t + 1u) % CORE_MEDIA_RING_CAP, memory_order_release);
    return true;
}
