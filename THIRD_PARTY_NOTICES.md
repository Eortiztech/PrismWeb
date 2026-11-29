# Third-Party Notices & Clean-Room Compliance Boundaries

**PrismWeb** (`com.prismweb.browser`) is a clean-room native macOS application authored by **Eric Ortiz** with **zero third-party Swift or C package dependencies** (`Package.swift` declares `dependencies: []`). All C17 core engines, Metal shaders, Swift 6.2 actors, SwiftUI/AppKit views, and procedural `CoreGraphics` icon geometry in `Sources/` and `tools/generate_prism_icon.swift` are original works released under the [MIT License](LICENSE).

This document records the exact system SDKs, optional external runtime tools/dynamic libraries, and build-time vector icon assets referenced by PrismWeb, along with their license boundaries.

---

## 1. Apple macOS System Frameworks & SDKs
- **Components:** `AppKit`, `SwiftUI`, `WebKit`, `Metal`, `MetalKit`, `CoreGraphics`, `ImageIO`, `UniformTypeIdentifiers`, `AVFoundation`, `VideoToolbox`, `Network`, `Security`, `CryptoKit`, `CommonCrypto`, `Observation`, `Foundation`.
- **Linkage:** Dynamic system framework linkage provided by macOS (`>= 14.0`). No Apple proprietary source code is copied or redistributed.
- **License:** Apple Xcode and Apple SDKs Agreement.

## 2. Optional Runtime Media Engine (`libmpv` & `yt-dlp`)
- **`libmpv` (mpv project):**
  - **License:** GNU Lesser General Public License v2.1 or later (`LGPL-2.1-or-later`) / `GPL-2.0-or-later` depending on user's Homebrew build flags.
  - **Compliance Boundary:** PrismWeb does **not** vendor, embed, copy, or statically link `libmpv` source or binaries. When a user optionally installs `mpv` locally via Homebrew (`brew install mpv`), `PrismWeb` interacts only via dynamic runtime resolution (`@rpath` / user-installed shared library) per [docs/adr/0002-native-libmpv-media-pipeline.md](docs/adr/0002-native-libmpv-media-pipeline.md). Users remain free to replace or upgrade their dynamic `libmpv` installation independently.
- **`yt-dlp` (optional external CLI):**
  - **License:** The Unlicense (Public Domain).
  - **Compliance Boundary:** Never bundled inside `PrismWeb.app`; optionally invoked out-of-process if present on the user's system to resolve direct media stream URLs.

## 3. Lucide Icons (Optional Build-Time Stream Deck Companion Pack)
- **Component:** Vector stroke paths fetched optionally by `tools/export_streamdeck_profile.py` when generating `build/StreamDeck/PrismWeb.streamDeckIconPack`.
- **License:** **ISC License** (portions derived from Feather Icons under the **MIT License**).
  - Copyright (c) for portions of Lucide are held by Cole Bemis 2013–2022 as part of Feather (MIT).
  - All other copyright (c) for Lucide are held by Lucide Contributors 2022–2026.
- **Compliance Boundary:** Lucide icons are **never** bundled into `PrismWeb.app` (which uses Apple SF Symbols and 100% original procedural `CoreGraphics` geometry). Whenever `tools/export_streamdeck_profile.py` generates `PrismWeb.streamDeckIconPack`, it automatically writes and bundles the complete ISC `LICENSE-LUCIDE.txt` both alongside the pack and inside the archive.
