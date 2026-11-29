# PrismWeb Elgato Stream Deck Companion Guide

**Theme:** Smoked-Obsidian (`#14161D` → `#06070A`) + Cyan-to-Magenta Spectral Prism (`#00F5FF` → `#FF1E8A`)  
**Automation Surfaces:** `search-cmd://` Deep Links (`< 10 ms`) · `PrismWeb.sdef` AppleScript · `http://127.0.0.1:9420/status`

---

## 1. One-Click Icon Pack Installation

Generate the unified 144×144 vector icon pack, 3-page keymap JSON, and ISC license bundle with a single command:

```zsh
just export-deck
# Outputs to build/StreamDeck/:
#   - PrismWeb.streamDeckIconPack  (double-click to install into Elgato Stream Deck)
#   - LICENSE-LUCIDE.txt           (ISC License for Lucide vector glyphs)
#   - keymap.json                  (machine-readable 3-page + extended catalog)
#   - icons/*.svg                  (padded 144x144 Smoked-Obsidian keycap SVGs)
#   - STREAMDECK_CHEATSHEET.md     (quick-reference sheet)
```

1. Open `build/StreamDeck/` in Finder and **double-click `PrismWeb.streamDeckIconPack`**.
2. Elgato Stream Deck installs **PrismWeb Smoked-Obsidian & Spectral Prism Icons** directly into your **Icon Library**.
3. For each key below, drag **System → Website** (for `search-cmd://` deep links with **Open in Background** enabled for `< 10 ms` native execution) or **System → Hotkey** onto your 15-key (3×5) deck and assign its matching SVG icon.

---

## 2. Page 1 — Core Navigation, Tabs & AI Export (3×5 Grid)

```text
┌──────────────┬──────────────┬──────────────┬──────────────┬──────────────┐
│ [1] Back     │ [2] Forward  │ [3] Reload   │ [4] HideTabs │ [5] SplitView│
│  Cmd+[       │  Cmd+]       │  Cmd+R       │  Cmd+S       │  Opt+Cmd+N   │
├──────────────┼──────────────┼──────────────┼──────────────┼──────────────┤
│ [6] New Tab  │ [7] Find Tab │ [8] Prev Tab │ [9] Next Tab │ [10] Close   │
│  Cmd+T       │  Cmd+K       │ Shift+Cmd+[  │ Shift+Cmd+]  │  Cmd+W       │
├──────────────┼──────────────┼──────────────┼──────────────┼──────────────┤
│ [11] Zap DOM │ [12] Reader  │ [13] SiteDk  │ [14] ExportMD│ [15] CleanCp │
│ Shift+Cmd+H  │ Shift+Cmd+R  │Opt+Shf+Cmd+D │  Opt+Cmd+E   │Opt+Shf+Cmd+C │
└──────────────┴──────────────┴──────────────┴──────────────┴──────────────┘
```

| Slot | Label | Hotkey | `search-cmd://` Deep Link | Icon SVG |
| :---: | :--- | :--- | :--- | :--- |
| 1 | **Back** | `Cmd+[` | `search-cmd://nav/back` | `arrow-left.svg` |
| 2 | **Forward** | `Cmd+]` | `search-cmd://nav/forward` | `arrow-right.svg` |
| 3 | **Reload** | `Cmd+R` | `search-cmd://nav/reload` | `rotate-cw.svg` |
| 4 | **Hide Tabs** | `Cmd+S` | `search-cmd://ui/toggle-sidebar` | `panel-left-close.svg` |
| 5 | **Split View** | `Opt+Cmd+N` | `search-cmd://layout/split` | `columns-2.svg` |
| 6 | **New Tab** | `Cmd+T` | `search-cmd://tab/new` | `plus.svg` |
| 7 | **Find Tab** | `Cmd+K` | `search-cmd://ui/command-palette` | `layers.svg` |
| 8 | **Prev Tab** | `Shift+Cmd+[` | `search-cmd://tab/prev` | `chevron-up.svg` |
| 9 | **Next Tab** | `Shift+Cmd+]` | `search-cmd://tab/next` | `chevron-down.svg` |
| 10 | **Close Tab** | `Cmd+W` | `search-cmd://tab/close` | `x-square.svg` |
| 11 | **Zap Element** | `Shift+Cmd+H` | `search-cmd://page/zap` | `eraser.svg` |
| 12 | **Reader** | `Shift+Cmd+R` | `search-cmd://page/reader` | `book-open.svg` |
| 13 | **Site Dark** | `Opt+Shift+Cmd+D` | `search-cmd://page/dark-mode` | `moon.svg` |
| 14 | **Export MD** | `Opt+Cmd+E` | `search-cmd://page/export-ai-md` | `cpu.svg` |
| 15 | **Clean Copy** | `Opt+Shift+Cmd+C` | `search-cmd://url/clean-copy` | `shield-check.svg` |

---

## 3. Page 2 — Session Relay, Shield, Visual Mode & Bookmarks (3×5 Grid)

```text
┌──────────────┬──────────────┬──────────────┬──────────────┬──────────────┐
│ [1] RelayPnl │ [2] RelayTab │ [3] Disconn  │ [4] Dispatch │ [5] JS On/Off│
│Ctrl+Opt+Cmd+R│Opt+Shf+Cmd+N │Ctrl+Opt+Cmd+⌫│Ctrl+Opt+Cmd+D│Ctrl+Opt+Cmd+J│
├──────────────┼──────────────┼──────────────┼──────────────┼──────────────┤
│ [6] VisualMd │ [7] NightLUT │ [8] StashTab │ [9] Dashboard│ [10] SSO In  │
│ Shift+Cmd+M  │ Shift+Cmd+L  │  Opt+Cmd+S   │  Opt+Cmd+D   │  Opt+Cmd+G   │
├──────────────┼──────────────┼──────────────┼──────────────┼──────────────┤
│ [11] Space 1 │ [12] Space 2 │ [13] Bookmark│ [14] Library │ [15] Open Tag│
│  Ctrl+1      │  Ctrl+2      │  Cmd+D       │ Shift+Cmd+O  │  Opt+Cmd+B   │
└──────────────┴──────────────┴──────────────┴──────────────┴──────────────┘
```

| Slot | Label | Hotkey | `search-cmd://` Deep Link | Icon SVG |
| :---: | :--- | :--- | :--- | :--- |
| 1 | **Relay Panel** | `Ctrl+Opt+Cmd+R` | `search-cmd://relay/toggle` | `network.svg` |
| 2 | **Relay Tab** | `Opt+Shift+Cmd+N` | `search-cmd://relay/new-session` | `git-branch.svg` |
| 3 | **Disconnect** | `Ctrl+Opt+Cmd+Backspace` | `search-cmd://relay/disconnect` | `unplug.svg` |
| 4 | **Dispatch In** | `Ctrl+Opt+Cmd+D` | `search-cmd://security/dispatch-input` | `terminal.svg` |
| 5 | **JS On/Off** | `Ctrl+Opt+Cmd+J` | `search-cmd://security/toggle-js` | `shield-alert.svg` |
| 6 | **Visual Mode** | `Shift+Cmd+M` | `search-cmd://ui/toggle-visual-mode` | `image.svg` |
| 7 | **Night LUT** | `Shift+Cmd+L` | `search-cmd://display/toggle-lut` | `sun-moon.svg` |
| 8 | **Stash Tabs** | `Opt+Cmd+S` | `search-cmd://tab/stash-inactive` | `archive.svg` |
| 9 | **Dashboard** | `Opt+Cmd+D` | `search-cmd://open?url=tool://dashboard` | `layout-dashboard.svg` |
| 10 | **SSO Sign-In** | `Opt+Cmd+G` | `search-cmd://session/federated-signin` | `user-check.svg` |
| 11 | **Space 1** | `Ctrl+1` | `search-cmd://space/1` | `orbit.svg` |
| 12 | **Space 2** | `Ctrl+2` | `search-cmd://space/2` | `orbit.svg` |
| 13 | **Bookmark** | `Cmd+D` | `search-cmd://bookmark/quick-add` | `bookmark-plus.svg` |
| 14 | **Library** | `Shift+Cmd+O` | `search-cmd://bookmark/library` | `library.svg` |
| 15 | **Open Tag** | `Opt+Cmd+B` | `search-cmd://bookmark/open-tag?tag=workspace` | `tags.svg` |

---

## 4. Page 3 — IINA / `libmpv` Media Transport, Subtitles & Anime4K Shaders (3×5 Grid)

```text
┌──────────────┬──────────────┬──────────────┬──────────────┬──────────────┐
│ [1] Handoff  │ [2] Play/Pse │ [3] StepBack │ [4] StepFwd  │ [5] FloatPiP │
│  Opt+Cmd+V   │  Space       │  ,           │  .           │ Shift+Cmd+P  │
├──────────────┼──────────────┼──────────────┼──────────────┼──────────────┤
│ [6] Speed -  │ [7] Speed 1x │ [8] Speed +  │ [9] A-B Loop │ [10] Chapt + │
│  [           │  Backspace   │  ]           │  Opt+A       │  PageDown    │
├──────────────┼──────────────┼──────────────┼──────────────┼──────────────┤
│ [11] Subs    │ [12] AudioTr │ [13] Anime4K │ [14] FrameSht│ [15] Mute    │
│  S           │  A           │  Opt+Cmd+K   │Opt+Shf+Cmd+S │  M           │
└──────────────┴──────────────┴──────────────┴──────────────┴──────────────┘
```

| Slot | Label | Hotkey | `search-cmd://` Deep Link | Icon SVG |
| :---: | :--- | :--- | :--- | :--- |
| 1 | **Handoff mpv** | `Opt+Cmd+V` | `search-cmd://media/handoff` | `tv-minimal-play.svg` |
| 2 | **Play / Pause** | `Space` | `search-cmd://media/play-pause` | `play.svg` |
| 3 | **Step Back** | `,` | `search-cmd://media/step-back` | `skip-back.svg` |
| 4 | **Step Fwd** | `.` | `search-cmd://media/step-forward` | `skip-forward.svg` |
| 5 | **Float PiP** | `Shift+Cmd+P` | `search-cmd://media/pip` | `picture-in-picture-2.svg` |
| 6 | **Speed -** | `[` | `search-cmd://media/speed-down` | `rewind.svg` |
| 7 | **Speed 1.0x** | `Backspace` | `search-cmd://media/speed?rate=1.0` | `gauge.svg` |
| 8 | **Speed +** | `]` | `search-cmd://media/speed-up` | `fast-forward.svg` |
| 9 | **A-B Loop** | `Opt+A` | `search-cmd://media/ab-loop` | `repeat.svg` |
| 10 | **Chapter +** | `PageDown` | `search-cmd://media/next-chapter` | `list-ordered.svg` |
| 11 | **Subtitles** | `S` | `search-cmd://media/cycle-subtitles` | `subtitles.svg` |
| 12 | **Audio Track** | `A` | `search-cmd://media/cycle-audio` | `audio-lines.svg` |
| 13 | **Anime4K** | `Opt+Cmd+K` | `search-cmd://media/shader?preset=anime4k` | `wand-sparkles.svg` |
| 14 | **Frame Shot** | `Opt+Shift+Cmd+S` | `search-cmd://media/screenshot` | `camera.svg` |
| 15 | **Mute Audio** | `M` | `search-cmd://media/toggle-mute` | `volume-x.svg` |

---

## 5. Wiring `search-cmd://`, `PrismWeb.sdef` AppleScript & Live Status Telemetry

### A. Instant Deep Links (`search-cmd://`, `< 10 ms`)
Trigger any registered action from Stream Deck, Alfred, Raycast, Shortcuts, or zsh:

```zsh
open -g "search-cmd://history/forget-domain"
open -g "search-cmd://security/toggle-js"
open -g "search-cmd://security/reset-tab"
open -g "search-cmd://devtools/eyedropper"
open -g "search-cmd://media/handoff"
```

### B. `PrismWeb.sdef` AppleScript Automation
Use macOS `osascript` or Stream Deck's **AppleScript** plugin for return-value scripting:

```applescript
tell application "PrismWeb"
    open sanitized url "https://example.com/?utm_source=demo"
    toggle devtools
    pick color
    set wipeResult to forget site "tracker-heavy.example"
end tell
```

> **Relay Redaction Guarantee:** Querying `URL` or `name` via AppleScript while an isolated Session Relay tab (`isRelaySession == true`) is focused returns a redacted placeholder—never the active relay URL or page title.

### C. Loopback JSON Telemetry (`http://127.0.0.1:9420/status`)
Stream Deck dynamic-button plugins (e.g., **API Ninja** or **Script Deck**) can poll the strictly loopback-bound status endpoint to update live badge titles and colors:

```zsh
curl -s http://127.0.0.1:9420/status
```

The endpoint binds exclusively to `127.0.0.1` (unreachable from LAN/Wi-Fi) and reports non-sensitive operational status (active layout mode, scripts toggle, proxy tunnel state, and Shield counters) with zero Session Relay URL leakage.
