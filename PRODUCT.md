# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

## Stack

Plain static HTML, CSS, and vanilla JS for GitHub Pages (`docs/`), with zero build tools or external runtime dependencies.

## Users

MacBook Pro and MacBook Air users (Apple Silicon and Intel) running macOS 14.0 (Sonoma) or newer, including developers and knowledge workers who want quick access to playback, calendar meetings, clipboard history, files, terminal activity, and system metrics from the hardware notch or top bezel.

## Product Purpose

Deliver a clear product landing page and latest release summary for **Floqy**, explaining what Floqy puts inside the macOS hardware notch, letting visitors test the current `v1.5.4` notch components and verify system requirements and permissions honestly, read what is new in the latest release, and download the latest `.dmg` (`Floqy-*.dmg`) directly from GitHub Releases.

## Positioning

Floqy is a 100% local, zero-dependency, GPLv3-licensed native Swift/SwiftUI/AppKit notch hub. Unlike subscription utilities or telemetry-backed menu bar suites, it requires zero Accessibility permissions for cursor tracking, skips concealed/1Password clipboard entries automatically, supports external monitors without a camera bezel, and ships as a single Universal Binary (`arm64` + `x86_64`) for Apple Silicon and Intel Macs.

## Operating Context

- Distributed via GitHub Releases (`budimansusanto777/floqy`) as an ad-hoc signed `.dmg` bundle (`Floqy-x.y.z.dmg`).
- Target audience evaluates desktop utility software quickly: checking macOS version (`14.0+`), Apple Silicon/Intel compatibility, privacy/permissions (AppleEvents, EventKit, Security-Scoped folders; zero telemetry), and first-launch Gatekeeper (`Open Anyway`) behavior before downloading.
- Landing page copy and changelog are in **English** to match `README.md` and GitHub Releases.

## Capabilities and Constraints

- **Six Symmetrical Modules:**
  - **Left wing:** Home (Spotify & Apple Music controls, EventKit Calendar with 1-click Join and Add Account shortcut, Pomodoro & Todo overview), Shelf (Drag-and-Drop Tray, AirDrop, image/PDF compression & WebP conversion, offline Vision OCR, low-memory ImageIO thumbnails), Focus (Pomodoro timer, 4-round session counter, persistent Todo & local/Obsidian Markdown notes).
  - **Right wing:** Board (searchable clipboard history `⌘⇧V`, auto-type badges, pinning, sensitive pasteboard skip), Code (`Terminal.app` window/tab manager, AI agent hooks via `floqy://`, token summary), System (Memory Pressure, top RAM consumers, 1-click Quit/Purge, local dev ports).
  - **Settings (`⚙`):** Theme selector, idle companion switcher, hardware alert toggles, AI agent hook setup, multi-display targeting (`Built-in Notch Display`, `Primary Display`, `Follow Cursor`), Launch at Login (`SMAppService`).
- **Five Idle Companions + Off:** Eyes, Wave, Horizon, Dog (Floqy Poodle), Cat (Calico).
- **Compact Live Activities:** Music hover controls, Pomodoro countdown, Meeting alerts (`in 3m`, `Starting now` + `Join`), AI Agent status celebrations, Memory warnings, Headphones / Charging ETA / Low Battery.
- **Five Themes:** Obsidian, Midnight, Pure White, Sakura Blush, Rose Velvet (seamless Obsidian black when closed).
- **Shortcuts:** `⌘⇧Space` (toggle), `⌘⇧V` (Board), `⌘1`–`⌘6` (tabs), `Esc` (collapse).
- **Changelog & Download Requirement:** Must provide a prominent Latest Release `.dmg` download action (dynamically resolved via GitHub Releases API for `budimansusanto777/floqy` with honest verified fallback to the latest tagged release) alongside a dedicated changelog section.

## Brand Commitments

- Name: **Floqy**
- Primary app icon asset: `Resources/AppIcon.png`
- Real demo walkthrough video: `https://github.com/user-attachments/assets/98cdbd38-3984-4a02-bd0a-90da5fab0cf4`
- Open-source license: **GNU General Public License v3.0 (GPLv3)**
- Copy language: English (no fabricated stats, testimonials, badges, or compliance claims).
- Quality bar reference (canon direction): **Modern Mac Utility Standard** sitting alongside **NotchNook**, **Alcove**, and **Raycast** (dark macOS notch & launcher utilities with interactive hardware previews, full convention craft, no irony).

## Evidence on Hand

- `README.md`: feature matrix, shortcuts, optional permissions table, FAQ, and installation instructions.
- `Resources/AppIcon.png`: official Floqy application icon (`872KB` PNG).
- `https://api.github.com/repos/budimansusanto777/floqy/releases`: real release history (`v1.5.4` down through `v1.0.0`) with verified `.dmg` sizes and SHA-256 digests (`v1.5.4`: `3.7M` / `3915501` bytes).
- **Absences (do not fabricate):** zero customer testimonials, zero download/user-count marketing stats (unless fetched live from GitHub Releases asset metadata or omitted), zero paid pricing tiers.

## Product Principles

1. **Honest desktop software:** explain permissions, ad-hoc signing (`Open Anyway`), and local-only boundaries plainly so macOS users trust the `.dmg` before installing.
2. **Direct release access:** keep the Latest Release `.dmg` download one click away across the landing experience and changelog without burying users in dead marketing steps.
3. **Interactive proof over slogans:** let visitors inspect what Floqy actually houses in its six modules, five idle companions, and live states rather than making vague claims.
4. **Live-synced release log:** keep changelog notes structured directly from GitHub Releases so every release (`v1.5.4`, `v1.5.3`, etc.) reads cleanly and offers direct `.dmg` access.
