#!/usr/bin/env python3
"""
Exports all PrismWeb keyboard shortcuts, search-cmd:// deep links,
and a unified Smoked-Obsidian + Cyan-to-Magenta Spectral Prism theme for
Elgato Stream Deck (144x144 padded SVGs, 3-page 15-key keymap, and
double-clickable PrismWeb.streamDeckIconPack).

Standard library Python 3 only (zero third-party dependencies).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import urllib.error
import urllib.request
import zipfile
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import List


LUCIDE_CDN_TEMPLATE = "https://cdn.jsdelivr.net/npm/lucide-static@latest/icons/{icon}.svg"


@dataclass(frozen=True)
class StreamDeckAction:
    id: str
    category: str
    label: str
    shortcut: str
    deep_link: str
    lucide_icon: str
    deck_page: int
    deck_slot: int  # 0..14 for a 3x5 (15-key) Stream Deck; -1 for library-only
    notes: str


# Category spectral accent along the Cyan (#00F5FF) -> Magenta (#FF1E8A) fan
CATEGORY_ACCENTS: dict[str, tuple[str, str]] = {
    "Navigation": ("#00F5FF", "#38BDF8"),
    "Tabs": ("#00F5FF", "#3B82F6"),
    "Layout": ("#38BDF8", "#6366F1"),
    "Spaces": ("#3B82F6", "#8B5CF6"),
    "Bookmarks": ("#6366F1", "#A855F7"),
    "AI Tools": ("#6366F1", "#EC4899"),
    "Session Relay": ("#8B5CF6", "#D946EF"),
    "Security": ("#A855F7", "#FF1E8A"),
    "Privacy": ("#A855F7", "#FF1E8A"),
    "Visual Discovery": ("#EC4899", "#FF1E8A"),
    "Display": ("#D946EF", "#FF1E8A"),
    "Media Engine": ("#FF1E8A", "#F43F5E"),
    "Media Timing": ("#FF1E8A", "#EC4899"),
    "Media Tracks": ("#D946EF", "#FF1E8A"),
    "Media Shaders": ("#00F5FF", "#FF1E8A"),
    "Media Tools": ("#EC4899", "#FF1E8A"),
    "Distraction": ("#38BDF8", "#8B5CF6"),
    "URLs": ("#00F5FF", "#6366F1"),
    "Performance": ("#3B82F6", "#A855F7"),
    "Tools": ("#6366F1", "#EC4899"),
    "Identity": ("#8B5CF6", "#FF1E8A"),
    "Panels": ("#38BDF8", "#6366F1"),
    "System": ("#94A3B8", "#CBD5E1"),
}


# Complete PrismWeb Action Registry (Pages 1-3 + Extended Library)
ACTIONS: List[StreamDeckAction] = [
    # =========================================================================
    # PAGE 1: Core Navigation, Tabs & Power Controls (15-Key Primary Deck)
    # =========================================================================
    StreamDeckAction("nav-back", "Navigation", "Back", "Cmd+[", "search-cmd://nav/back", "arrow-left", 1, 0, "Navigate back"),
    StreamDeckAction("nav-forward", "Navigation", "Forward", "Cmd+]", "search-cmd://nav/forward", "arrow-right", 1, 1, "Navigate forward"),
    StreamDeckAction("nav-reload", "Navigation", "Reload", "Cmd+R", "search-cmd://nav/reload", "rotate-cw", 1, 2, "Reload active pane"),
    StreamDeckAction("sidebar-toggle", "Layout", "Hide Tabs", "Cmd+S", "search-cmd://ui/toggle-sidebar", "panel-left-close", 1, 3, "Fold/unfold tab sidebar"),
    StreamDeckAction("split-view", "Layout", "Split View", "Opt+Cmd+N", "search-cmd://layout/split", "columns-2", 1, 4, "Split active page side-by-side"),

    StreamDeckAction("tab-new", "Tabs", "New Tab", "Cmd+T", "search-cmd://tab/new", "plus", 1, 5, "Open new tab & focus command bar"),
    StreamDeckAction("cmd-palette", "Navigation", "Find Tab", "Cmd+K", "search-cmd://ui/command-palette", "layers", 1, 6, "Fuzzy switcher with live PID/RAM"),
    StreamDeckAction("tab-prev", "Tabs", "Prev Tab", "Shift+Cmd+[", "search-cmd://tab/prev", "chevron-up", 1, 7, "Select previous tab"),
    StreamDeckAction("tab-next", "Tabs", "Next Tab", "Shift+Cmd+]", "search-cmd://tab/next", "chevron-down", 1, 8, "Select next tab"),
    StreamDeckAction("tab-close", "Tabs", "Close Tab", "Cmd+W", "search-cmd://tab/close", "x-square", 1, 9, "Close focused pane or tab"),

    StreamDeckAction("dom-zap", "Distraction", "Zap Element", "Shift+Cmd+H", "search-cmd://page/zap", "eraser", 1, 10, "Click element to hide permanently"),
    StreamDeckAction("reader-mode", "Distraction", "Reader", "Shift+Cmd+R", "search-cmd://page/reader", "book-open", 1, 11, "Toggle clean Reading Mode"),
    StreamDeckAction("site-dark", "Distraction", "Site Dark", "Opt+Shift+Cmd+D", "search-cmd://page/dark-mode", "moon", 1, 12, "Toggle per-domain dark style"),
    StreamDeckAction("ai-export-md", "AI Tools", "Export MD", "Opt+Cmd+E", "search-cmd://page/export-ai-md", "cpu", 1, 13, "Extract page to YAML/Markdown for AI"),
    StreamDeckAction("clean-copy", "URLs", "Clean Copy", "Opt+Shift+Cmd+C", "search-cmd://url/clean-copy", "shield-check", 1, 14, "Copy URL with trackers stripped"),

    # =========================================================================
    # PAGE 2: Spaces, Session Relay, Visual Mode, Shield & Bookmarks (15-Key)
    # =========================================================================
    StreamDeckAction("relay-panel", "Session Relay", "Relay Panel", "Ctrl+Opt+Cmd+R", "search-cmd://relay/toggle", "network", 2, 0, "Toggle Session Relay & Endpoint Dispatcher"),
    StreamDeckAction("relay-tab", "Session Relay", "Relay Tab", "Opt+Shift+Cmd+N", "search-cmd://relay/new-session", "git-branch", 2, 1, "Open non-persistent proxy-routed session"),
    StreamDeckAction("relay-disconnect", "Session Relay", "Disconnect", "Ctrl+Opt+Cmd+Backspace", "search-cmd://relay/disconnect", "unplug", 2, 2, "Wipe in-memory relay buffers & return to Standby"),
    StreamDeckAction("dispatch-input", "Security", "Dispatch In", "Ctrl+Opt+Cmd+D", "search-cmd://security/dispatch-input", "terminal", 2, 3, "Manual origin-pinned input dispatch"),
    StreamDeckAction("js-killswitch", "Security", "JS On/Off", "Ctrl+Opt+Cmd+J", "search-cmd://security/toggle-js", "shield-alert", 2, 4, "Toggle WKWebpagePreferences JavaScript"),

    StreamDeckAction("visual-mode", "Visual Discovery", "Visual Mode", "Shift+Cmd+M", "search-cmd://ui/toggle-visual-mode", "image", 2, 5, "Toggle visual discovery mode"),
    StreamDeckAction("lut-toggle", "Display", "Night LUT", "Shift+Cmd+L", "search-cmd://display/toggle-lut", "sun-moon", 2, 6, "Toggle Metal 120Hz color/LUT overlay"),
    StreamDeckAction("stash-inactive", "Performance", "Stash Tabs", "Opt+Cmd+S", "search-cmd://tab/stash-inactive", "archive", 2, 7, "Hibernate LRU inactive tabs to Stash pool"),
    StreamDeckAction("tool-dashboard", "Tools", "Dashboard", "Opt+Cmd+D", "search-cmd://open?url=tool://dashboard", "layout-dashboard", 2, 8, "Open local tool:// RSS & Radio HUD"),
    StreamDeckAction("sso-signin", "Identity", "SSO Sign-In", "Opt+Cmd+G", "search-cmd://session/federated-signin", "user-check", 2, 9, "Open RAM-only federated sign-in"),

    StreamDeckAction("space-1", "Spaces", "Space 1", "Ctrl+1", "search-cmd://space/1", "orbit", 2, 10, "Switch to Space 1"),
    StreamDeckAction("space-2", "Spaces", "Space 2", "Ctrl+2", "search-cmd://space/2", "orbit", 2, 11, "Switch to Space 2"),
    StreamDeckAction("bookmark-quick", "Bookmarks", "Bookmark", "Cmd+D", "search-cmd://bookmark/quick-add", "bookmark-plus", 2, 12, "Open Quick Bookmark popover with folder, tags & keyword"),
    StreamDeckAction("bookmark-library", "Bookmarks", "Library", "Shift+Cmd+O", "search-cmd://bookmark/library", "library", 2, 13, "Open two-pane Firefox-style Bookmark Library"),
    StreamDeckAction("bookmark-tag-launch", "Bookmarks", "Open Tag", "Opt+Cmd+B", "search-cmd://bookmark/open-tag?tag=workspace", "tags", 2, 14, "Batch-open all bookmarks matching the configured tag"),

    # =========================================================================
    # PAGE 3: IINA / libmpv Media Transport, Subtitles & Anime4K Shaders (15-Key)
    # =========================================================================
    StreamDeckAction("media-handoff", "Media Engine", "Handoff mpv", "Opt+Cmd+V", "search-cmd://media/handoff", "tv-minimal-play", 3, 0, "Hand off active web stream to native libmpv/Metal player"),
    StreamDeckAction("media-play-pause", "Media Engine", "Play / Pause", "Space", "search-cmd://media/play-pause", "play", 3, 1, "Toggle native player or web media playback"),
    StreamDeckAction("media-step-back", "Media Engine", "Step Back", ",", "search-cmd://media/step-back", "skip-back", 3, 2, "Step backward exactly one video frame"),
    StreamDeckAction("media-step-forward", "Media Engine", "Step Fwd", ".", "search-cmd://media/step-forward", "skip-forward", 3, 3, "Step forward exactly one video frame"),
    StreamDeckAction("pip-float", "Media Engine", "Float PiP", "Shift+Cmd+P", "search-cmd://media/pip", "picture-in-picture-2", 3, 4, "Pop video into always-on-top floating PiP window"),

    StreamDeckAction("media-speed-down", "Media Timing", "Speed -", "[", "search-cmd://media/speed-down", "rewind", 3, 5, "Decrease playback rate by 0.25x"),
    StreamDeckAction("media-speed-reset", "Media Timing", "Speed 1.0x", "Backspace", "search-cmd://media/speed?rate=1.0", "gauge", 3, 6, "Reset playback speed to 1.0x"),
    StreamDeckAction("media-speed-up", "Media Timing", "Speed +", "]", "search-cmd://media/speed-up", "fast-forward", 3, 7, "Increase playback rate by 0.25x"),
    StreamDeckAction("media-ab-loop", "Media Timing", "A-B Loop", "Opt+A", "search-cmd://media/ab-loop", "repeat", 3, 8, "Cycle A-B loop points (Set A -> Set B -> Clear)"),
    StreamDeckAction("media-next-chapter", "Media Timing", "Chapter +", "PageDown", "search-cmd://media/next-chapter", "list-ordered", 3, 9, "Jump to next MKV/MP4/stream chapter marker"),

    StreamDeckAction("media-subtitles", "Media Tracks", "Subtitles", "S", "search-cmd://media/cycle-subtitles", "subtitles", 3, 10, "Cycle ASS/SSA/SRT subtitle tracks or toggle visibility"),
    StreamDeckAction("media-audio-track", "Media Tracks", "Audio Track", "A", "search-cmd://media/cycle-audio", "audio-lines", 3, 11, "Cycle multi-language / AC3 / DTS / FLAC audio tracks"),
    StreamDeckAction("media-anime4k", "Media Shaders", "Anime4K", "Opt+Cmd+K", "search-cmd://media/shader?preset=anime4k", "wand-sparkles", 3, 12, "Cycle Metal/GLSL Anime4K real-time upscaling presets"),
    StreamDeckAction("capture-shot", "Media Tools", "Frame Shot", "Opt+Shift+Cmd+S", "search-cmd://media/screenshot", "camera", 3, 13, "Capture lossless PNG video frame / page screenshot"),
    StreamDeckAction("tab-mute", "Media Tracks", "Mute Audio", "M", "search-cmd://media/toggle-mute", "volume-x", 3, 14, "Toggle audio mute on active player or tab"),

    # =========================================================================
    # Extended Library Actions (Page 0)
    # =========================================================================
    StreamDeckAction("history-forget-domain", "Privacy", "Forget Site", "Opt+Shift+Cmd+Backspace", "search-cmd://history/forget-domain", "trash-2", 0, -1, "Wipe all history, cookies, and storage for active domain"),
    StreamDeckAction("shield-forgetful", "Privacy", "Forgetful", "—", "search-cmd://shield/toggle-forgetful", "flame", 0, -1, "Toggle per-domain Forgetful Mode (auto-clear on tab close)"),
    StreamDeckAction("devtools-toggle", "Developer", "DevTools", "Opt+Cmd+I", "search-cmd://devtools/toggle", "code-2", 0, -1, "Toggle native 5-tab PrismDevTools drawer"),
    StreamDeckAction("devtools-pick", "Developer", "Inspect", "Shift+Cmd+C", "search-cmd://devtools/pick-element", "crosshair", 0, -1, "Toggle Metal Box-Model & Grid/Flex element picker"),
    StreamDeckAction("devtools-responsive", "Developer", "Responsive", "Opt+Cmd+M", "search-cmd://devtools/responsive", "smartphone", 0, -1, "Toggle Firefox-style Responsive Design Mode"),
    StreamDeckAction("devtools-export-har", "Developer", "Export HAR", "—", "search-cmd://devtools/export-har", "file-json", 0, -1, "Export active tab network waterfall as HAR 1.2"),
    StreamDeckAction("devtools-eyedropper", "Developer", "Eyedropper", "Opt+Shift+Cmd+P", "search-cmd://devtools/eyedropper", "pipette", 0, -1, "Sample screen pixel with WCAG 2.1 contrast & OKLCH"),
    StreamDeckAction("history-purge", "Privacy", "Purge History", "Shift+Cmd+Delete", "search-cmd://history/purge", "flame", 0, -1, "One-click purge of recent or all browsing history"),
    StreamDeckAction("bookmark-all-tabs", "Bookmarks", "Save All Tabs", "Shift+Cmd+D", "search-cmd://bookmark/save-all-tabs", "folder-plus", 0, -1, "Bookmark all open tabs in current Space into a folder"),
    StreamDeckAction("bookmark-toolbar-toggle", "Bookmarks", "BM Bar", "Shift+Cmd+B", "search-cmd://bookmark/toggle-toolbar", "panel-top-open", 0, -1, "Show or hide the horizontal Bookmarks Toolbar"),
    StreamDeckAction("bookmark-import", "Bookmarks", "Import BM", "Opt+Shift+Cmd+I", "search-cmd://bookmark/import", "folder-input", 0, -1, "Open Chrome / Safari / Netscape HTML bookmark importer"),
    StreamDeckAction("hard-reload", "Navigation", "Hard Reload", "Opt+Cmd+R", "search-cmd://nav/hard-reload", "refresh-ccw-dot", 0, -1, "Reload bypassing cache"),
    StreamDeckAction("find-page", "Navigation", "Find", "Cmd+F", "search-cmd://page/find", "text-search", 0, -1, "Find text in active page"),
    StreamDeckAction("focus-address", "Navigation", "URL / Cmd", "Cmd+L", "search-cmd://ui/focus-address", "search", 0, -1, "Focus unified address & command bar"),
    StreamDeckAction("dismiss-esc", "Navigation", "Dismiss", "Esc", "search-cmd://ui/dismiss", "x", 0, -1, "Close Peek preview or overlay"),
    StreamDeckAction("tab-duplicate", "Tabs", "Duplicate", "Opt+Cmd+D", "search-cmd://tab/duplicate", "copy-plus", 0, -1, "Duplicate current tab"),
    StreamDeckAction("tab-reopen", "Tabs", "Undo Close", "Shift+Cmd+T", "search-cmd://tab/reopen", "undo-2", 0, -1, "Reopen last closed standard tab"),
    StreamDeckAction("tab-mru", "Tabs", "Last Tab", "Ctrl+Tab", "search-cmd://tab/mru", "arrow-left-right", 0, -1, "Cycle most-recently-used tabs"),
    StreamDeckAction("bar-orientation", "Layout", "Top / Left", "Shift+Cmd+S", "search-cmd://ui/toggle-bar-orientation", "panel-top", 0, -1, "Switch tabs between sidebar and top row"),
    StreamDeckAction("pane-left", "Layout", "Pane Left", "Ctrl+Cmd+Left", "search-cmd://layout/focus-left", "arrow-left-to-line", 0, -1, "Focus left Split View pane"),
    StreamDeckAction("pane-right", "Layout", "Pane Right", "Ctrl+Cmd+Right", "search-cmd://layout/focus-right", "arrow-right-to-line", 0, -1, "Focus right Split View pane"),
    StreamDeckAction("dom-unhide", "Distraction", "Unhide", "Shift+Cmd+U", "search-cmd://page/unhide", "eye", 0, -1, "Inspect & restore hidden elements"),
    StreamDeckAction("copy-url", "URLs", "Copy URL", "Shift+Cmd+C", "search-cmd://url/copy", "link", 0, -1, "Copy plain page URL"),
    StreamDeckAction("paste-go", "URLs", "Paste & Go", "Shift+Cmd+V", "search-cmd://url/paste-go", "clipboard-paste", 0, -1, "Open clipboard URL immediately"),
    StreamDeckAction("history-panel", "Panels", "History", "Cmd+Y", "search-cmd://ui/history", "history", 0, -1, "Open searchable history"),
    StreamDeckAction("downloads-panel", "Panels", "Downloads", "Shift+Cmd+J", "search-cmd://ui/downloads", "download", 0, -1, "Open downloads manager"),
    StreamDeckAction("fulltext-search", "Navigation", "Full-Text", "Opt+Cmd+F", "search-cmd://ui/fulltext-search", "book-open-check", 0, -1, "Query offline CoreC page text index"),
    StreamDeckAction("settings-open", "System", "Settings", "Cmd+,", "search-cmd://ui/settings", "settings", 0, -1, "Open PrismWeb preferences"),
]


def extract_inner_glyph(raw_svg: str, glyph_color: str = "#FFFFFF") -> str:
    inner = re.sub(r"^.*?<svg[^>]*>", "", raw_svg, flags=re.DOTALL)
    inner = re.sub(r"</svg>\s*$", "", inner, flags=re.DOTALL).strip()
    return inner.replace("currentColor", glyph_color)


def fallback_inner_glyph(icon_name: str, glyph_color: str = "#FFFFFF") -> str:
    initials = "".join(part[0].upper() for part in icon_name.split("-")[:2]) or "PW"
    return (
        f'<rect x="3" y="3" width="18" height="18" rx="4" fill="none" stroke="{glyph_color}" stroke-width="2"/>'
        f'<text x="12" y="15.5" text-anchor="middle" font-family="SF Pro Display, Helvetica, sans-serif" '
        f'font-size="9" font-weight="700" fill="{glyph_color}" stroke="none">{initials}</text>'
    )


def render_prism_keycap_svg(
    icon_name: str,
    inner_glyph: str,
    category: str,
    glyph_color: str = "#FFFFFF",
) -> str:
    """
    Wraps a 24x24 vector glyph inside a 144x144 Smoked-Obsidian keycap tile
    with a category-coded spectral top accent, translucent titanium bevel,
    and a miniature bottom-right triangular prism casting a cyan-to-magenta
    spectral dispersion fan matching AppIcon.icns.
    """
    uid = hashlib.sha1(f"{icon_name}:{category}".encode("utf-8")).hexdigest()[:8]
    accent_a, accent_b = CATEGORY_ACCENTS.get(category, ("#00F5FF", "#FF1E8A"))

    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="144" height="144" viewBox="0 0 144 144">
  <defs>
    <!-- Smoked-Obsidian Radial Tile Fill -->
    <radialGradient id="obs_{uid}" cx="50%" cy="32%" r="72%">
      <stop offset="0%" stop-color="#191D29"/>
      <stop offset="58%" stop-color="#0C0E15"/>
      <stop offset="100%" stop-color="#06070B"/>
    </radialGradient>

    <!-- Category Top Spectral Accent Bar -->
    <linearGradient id="top_{uid}" x1="0%" y1="0%" x2="100%" y2="0%">
      <stop offset="0%" stop-color="{accent_a}" stop-opacity="0.0"/>
      <stop offset="25%" stop-color="{accent_a}" stop-opacity="0.95"/>
      <stop offset="75%" stop-color="{accent_b}" stop-opacity="0.95"/>
      <stop offset="100%" stop-color="{accent_b}" stop-opacity="0.0"/>
    </linearGradient>

    <!-- Cyan-to-Magenta Ambient Corner Glow -->
    <radialGradient id="glow_{uid}" cx="82%" cy="84%" r="36%">
      <stop offset="0%" stop-color="#FF1E8A" stop-opacity="0.34"/>
      <stop offset="55%" stop-color="#00F5FF" stop-opacity="0.18"/>
      <stop offset="100%" stop-color="#00F5FF" stop-opacity="0.0"/>
    </radialGradient>

    <!-- Miniature Prism Cyan-to-Magenta Spectral Fan -->
    <linearGradient id="fan_{uid}" x1="0%" y1="0%" x2="0%" y2="100%">
      <stop offset="0%" stop-color="#00F5FF" stop-opacity="0.95"/>
      <stop offset="35%" stop-color="#3B82F6" stop-opacity="0.90"/>
      <stop offset="68%" stop-color="#8B5CF6" stop-opacity="0.92"/>
      <stop offset="100%" stop-color="#FF1E8A" stop-opacity="0.96"/>
    </linearGradient>

    <!-- Miniature Flint-Glass Triangle Fill -->
    <linearGradient id="glass_{uid}" x1="0%" y1="0%" x2="100%" y2="100%">
      <stop offset="0%" stop-color="#3A435C" stop-opacity="0.88"/>
      <stop offset="100%" stop-color="#111521" stop-opacity="0.95"/>
    </linearGradient>

    <clipPath id="tile_clip_{uid}">
      <rect x="6" y="6" width="132" height="132" rx="24" ry="24"/>
    </clipPath>
  </defs>

  <g clip-path="url(#tile_clip_{uid})">
    <!-- Base Smoked-Obsidian Tile -->
    <rect x="6" y="6" width="132" height="132" rx="24" ry="24" fill="url(#obs_{uid})"/>

    <!-- Subtle Spectral Corner Bloom -->
    <rect x="6" y="6" width="132" height="132" fill="url(#glow_{uid})"/>

    <!-- Top Spectral Hairline Accent -->
    <rect x="26" y="7.5" width="92" height="2.2" rx="1.1" fill="url(#top_{uid})"/>

    <!-- Miniature Bottom-Right Crystal Prism & Cyan-to-Magenta Dispersion Fan -->
    <g opacity="0.95">
      <!-- Incident White Light Beam -->
      <line x1="90" y1="118" x2="106" y2="112" stroke="#FFFFFF" stroke-width="1.6" stroke-linecap="round" opacity="0.9"/>
      <!-- Refracted Cyan-to-Magenta Spectral Fan -->
      <polygon points="116,110 138,101 138,125 118,116" fill="url(#fan_{uid})"/>
      <!-- Triangular Crystal Prism -->
      <polygon points="111,99 122,121 100,121" fill="url(#glass_{uid})" stroke="#FFFFFF" stroke-opacity="0.48" stroke-width="1.1" stroke-linejoin="round"/>
    </g>

    <!-- Titanium Inner Bevel Border -->
    <rect x="7" y="7" width="130" height="130" rx="23" ry="23" fill="none" stroke="#FFFFFF" stroke-opacity="0.14" stroke-width="1.5"/>
  </g>

  <!-- Centered Crisp White Vector Glyph (24x24 scaled 2.65x -> ~64px inside 144px keycap) -->
  <g transform="translate(40, 38) scale(2.65)" fill="none" stroke="{glyph_color}" stroke-width="1.95" stroke-linecap="round" stroke-linejoin="round">
    {inner_glyph}
  </g>
</svg>
"""


def render_pack_emblem_svg() -> str:
    """Standalone PrismWeb emblem icon for the .streamDeckIconPack manifest."""
    return """<svg xmlns="http://www.w3.org/2000/svg" width="144" height="144" viewBox="0 0 144 144">
  <defs>
    <radialGradient id="emblem_obs" cx="50%" cy="35%" r="70%">
      <stop offset="0%" stop-color="#1B2030"/>
      <stop offset="100%" stop-color="#06070B"/>
    </radialGradient>
    <linearGradient id="emblem_fan" x1="0%" y1="0%" x2="0%" y2="100%">
      <stop offset="0%" stop-color="#00F5FF"/>
      <stop offset="35%" stop-color="#3B82F6"/>
      <stop offset="70%" stop-color="#8B5CF6"/>
      <stop offset="100%" stop-color="#FF1E8A"/>
    </linearGradient>
    <linearGradient id="emblem_glass" x1="0%" y1="0%" x2="0%" y2="100%">
      <stop offset="0%" stop-color="#3B445E" stop-opacity="0.85"/>
      <stop offset="100%" stop-color="#0E111B" stop-opacity="0.95"/>
    </linearGradient>
  </defs>
  <rect x="8" y="8" width="128" height="128" rx="28" fill="url(#emblem_obs)" stroke="#FFFFFF" stroke-opacity="0.16" stroke-width="2"/>
  <line x1="16" y1="84" x2="54" y2="70" stroke="#FFFFFF" stroke-width="3.2" stroke-linecap="round"/>
  <polygon points="84,66 130,48 130,98 90,80" fill="url(#emblem_fan)"/>
  <polygon points="70,36 102,102 38,102" fill="url(#emblem_glass)" stroke="#FFFFFF" stroke-opacity="0.55" stroke-width="2.2" stroke-linejoin="round"/>
</svg>
"""


def fetch_lucide_inner(icon_name: str, local_cache: Path | None, glyph_color: str) -> str:
    if local_cache:
        candidate = local_cache / f"{icon_name}.svg"
        if candidate.exists():
            return extract_inner_glyph(candidate.read_text(encoding="utf-8"), glyph_color)

    url = LUCIDE_CDN_TEMPLATE.format(icon=icon_name)
    req = urllib.request.Request(url, headers={"User-Agent": "PrismWeb-Exporter/2.0"})
    try:
        with urllib.request.urlopen(req, timeout=8) as resp:
            return extract_inner_glyph(resp.read().decode("utf-8"), glyph_color)
    except (urllib.error.URLError, TimeoutError) as exc:
        print(f"  [warn] Could not fetch '{icon_name}' ({exc}); using fallback glyph", file=sys.stderr)
        return fallback_inner_glyph(icon_name, glyph_color)


def build_icon_pack(
    out_dir: Path,
    svgs: dict[str, str],
) -> Path:
    pack_path = out_dir / "PrismWeb.streamDeckIconPack"

    manifest = {
        "Name": "PrismWeb Smoked-Obsidian & Spectral Prism Icons",
        "Version": "1.0.0",
        "Author": "Eric Ortiz",
        "Description": "Smoked-obsidian keycap tiles with miniature cyan-to-magenta spectral prisms and white vector glyphs mapped to PrismWeb hotkeys and search-cmd:// deep links.",
        "Icon": "icon.svg",
        "License": "LICENSE-LUCIDE.txt",
        "URL": "https://github.com/eortiztech/prismweb",
    }

    icons_meta = []
    seen_icons = set()
    for action in ACTIONS:
        if action.lucide_icon in seen_icons:
            continue
        seen_icons.add(action.lucide_icon)
        icons_meta.append(
            {
                "path": f"{action.lucide_icon}.svg",
                "name": f"{action.label} ({action.lucide_icon})",
                "tags": ["prismweb", "prism", "obsidian", "spectral", action.category.lower(), action.lucide_icon],
            }
        )

    lucide_license_text = (
        "ISC License (Lucide Icons)\n\n"
        "Copyright (c) for portions of Lucide are held by Cole Bemis 2013-2022 as part of Feather (MIT).\n"
        "All other copyright (c) for Lucide are held by Lucide Contributors 2022-2026.\n\n"
        "Permission to use, copy, modify, and/or distribute this software for any purpose with or without fee\n"
        "is hereby granted, provided that the above copyright notice and this permission notice appear in all copies.\n\n"
        "THE SOFTWARE IS PROVIDED \"AS IS\" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS SOFTWARE\n"
        "INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE\n"
        "FOR ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS\n"
        "OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING\n"
        "OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.\n\n"
        "PrismWeb Smoked-Obsidian Optical Keycap Theme: MIT License — Copyright (c) 2026 Eric Ortiz.\n"
    )

    # Bundle LICENSE-LUCIDE.txt alongside the icon pack AND inside the archive
    (out_dir / "LICENSE-LUCIDE.txt").write_text(lucide_license_text, encoding="utf-8")

    with zipfile.ZipFile(pack_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("manifest.json", json.dumps(manifest, indent=2))
        zf.writestr("icons.json", json.dumps(icons_meta, indent=2))
        zf.writestr("icon.svg", render_pack_emblem_svg())
        zf.writestr("LICENSE-LUCIDE.txt", lucide_license_text)
        zf.writestr("license.txt", lucide_license_text)
        for icon_name, svg_body in sorted(svgs.items()):
            zf.writestr(f"icons/{icon_name}.svg", svg_body)

    return pack_path


def write_cheatsheet(out_dir: Path) -> Path:
    md_path = out_dir / "STREAMDECK_CHEATSHEET.md"
    page_titles = {
        1: "15-Key (3x5) Page 1 — Primary Navigation, Tabs & AI Export",
        2: "15-Key (3x5) Page 2 — Session Relay, Security Shield, Visual Mode & Bookmarks",
        3: "15-Key (3x5) Page 3 — IINA / libmpv Media Transport, Subtitles & Anime4K",
    }

    lines = [
        "# PrismWeb Elgato Stream Deck Reference (Smoked-Obsidian & Spectral Prism Theme)",
        "",
        "Double-click `PrismWeb.streamDeckIconPack` to install all Smoked-Obsidian + Cyan-to-Magenta Spectral Prism vector icons into the Stream Deck Icon Library.",
        "Bind actions via **System > Website / Open** (`search-cmd://...` for <10 ms execution) or **System > Hotkey**.",
        "",
    ]

    for page_num in (1, 2, 3):
        lines.extend(
            [
                f"## {page_titles[page_num]}",
                "",
                "| Slot | Label | Hotkey | Deep Link (`search-cmd://`) | SVG Icon |",
                "| :--- | :--- | :--- | :--- | :--- |",
            ]
        )
        for a in sorted([x for x in ACTIONS if x.deck_page == page_num], key=lambda x: x.deck_slot):
            lines.append(f"| {a.deck_slot + 1} | **{a.label}** | `{a.shortcut}` | `{a.deep_link}` | `icons/{a.lucide_icon}.svg` |")
        lines.append("")

    lines.extend(
        [
            "## Extended Library Actions",
            "",
            "| Category | Label | Hotkey | Deep Link (`search-cmd://`) | SVG Icon |",
            "| :--- | :--- | :--- | :--- | :--- |",
        ]
    )
    for a in [x for x in ACTIONS if x.deck_page == 0]:
        lines.append(f"| {a.category} | **{a.label}** | `{a.shortcut}` | `{a.deep_link}` | `icons/{a.lucide_icon}.svg` |")

    md_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return md_path


def main() -> int:
    parser = argparse.ArgumentParser(description="Export PrismWeb Smoked-Obsidian Stream Deck icons and 3-page keymap.")
    parser.add_argument(
        "--out",
        type=Path,
        default=Path("build/StreamDeck"),
        help="Output directory (default: build/StreamDeck)",
    )
    parser.add_argument(
        "--lucide-dir",
        type=Path,
        default=None,
        help="Optional local directory of raw Lucide .svg files for offline export",
    )
    parser.add_argument(
        "--color",
        type=str,
        default="#FFFFFF",
        help="Hex stroke color for central glyphs (default: #FFFFFF)",
    )
    args = parser.parse_args()

    icons_dir = args.out / "icons"
    icons_dir.mkdir(parents=True, exist_ok=True)

    # Map each unique Lucide icon to its primary category for spectral top-bar tinting
    icon_category_map: dict[str, str] = {}
    for action in ACTIONS:
        icon_category_map.setdefault(action.lucide_icon, action.category)

    unique_icons = sorted(icon_category_map.keys())
    print(f"Rendering {len(unique_icons)} Smoked-Obsidian & Spectral Prism SVGs into {icons_dir}...")

    formatted_svgs: dict[str, str] = {}
    for icon_name in unique_icons:
        inner = fetch_lucide_inner(icon_name, args.lucide_dir, args.color)
        styled = render_prism_keycap_svg(
            icon_name=icon_name,
            inner_glyph=inner,
            category=icon_category_map[icon_name],
            glyph_color=args.color,
        )
        formatted_svgs[icon_name] = styled
        (icons_dir / f"{icon_name}.svg").write_text(styled, encoding="utf-8")

    keymap_path = args.out / "keymap.json"
    keymap_payload = {
        "app": "PrismWeb",
        "theme": "SmokedObsidianSpectralPrism",
        "bundle_id": "com.prismweb.browser",
        "url_scheme": "search-cmd",
        "telemetry_endpoint": "http://127.0.0.1:9420/status",
        "pages": 3,
        "actions": [asdict(a) for a in ACTIONS],
    }
    keymap_path.write_text(json.dumps(keymap_payload, indent=2) + "\n", encoding="utf-8")

    pack_path = build_icon_pack(args.out, formatted_svgs)
    cheatsheet_path = write_cheatsheet(args.out)

    print(f"  [ok] Icon Pack:  {pack_path} (double-click to install in Stream Deck)")
    print(f"  [ok] Keymap:     {keymap_path} (Pages 1-3 + Extended)")
    print(f"  [ok] Cheatsheet: {cheatsheet_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
