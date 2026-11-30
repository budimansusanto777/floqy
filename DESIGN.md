---
name: Floqy Web
description: Hardware-bezel dark graphite design system for Floqy's macOS landing page and release changelog.
colors:
  ground: "#090A0D"
  surface: "#111318"
  surface-elevated: "#171A21"
  bezel-black: "#020304"
  border-subtle: "#252932"
  border-control: "#4A5263"
  ink-primary: "#F5F7FA"
  ink-secondary: "#B5BDC9"
  ink-muted: "#9CA6B5"
  accent-sky: "#38BDF8"
  accent-sky-hover: "#7DD3FC"
  accent-ink: "#06131C"
  status-green: "#4ADE80"
  status-amber: "#FBBF24"
typography:
  display:
    fontFamily: "Bricolage Grotesque, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "clamp(2.35rem, 4.4vw, 3.85rem)"
    fontWeight: 800
    lineHeight: 1.03
    letterSpacing: "-0.035em"
  headline:
    fontFamily: "Bricolage Grotesque, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "clamp(1.75rem, 3vw, 2.4rem)"
    fontWeight: 700
    lineHeight: 1.1
    letterSpacing: "-0.03em"
  body:
    fontFamily: "Host Grotesk, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "1rem"
    fontWeight: 400
    lineHeight: 1.6
  mono:
    fontFamily: "Chivo Mono, ui-monospace, SFMono-Regular, Menlo, monospace"
    fontSize: "0.84rem"
    fontWeight: 500
    lineHeight: 1.5
rounded:
  sm: "6px"
  md: "12px"
  lg: "18px"
spacing:
  xs: "8px"
  sm: "12px"
  md: "24px"
  lg: "44px"
  xl: "72px"
components:
  button-primary:
    backgroundColor: "{colors.accent-sky}"
    textColor: "{colors.accent-ink}"
    rounded: "{rounded.sm}"
    padding: "12px 20px"
  button-primary-hover:
    backgroundColor: "{colors.accent-sky-hover}"
  button-secondary:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.ink-primary}"
    rounded: "{rounded.sm}"
    padding: "12px 18px"
  card-surface:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.ink-primary}"
    rounded: "{rounded.md}"
    padding: "22px 24px"
  input-search:
    backgroundColor: "{colors.ground}"
    textColor: "{colors.ink-primary}"
    rounded: "{rounded.sm}"
    padding: "10px 12px"
---

# Design System: Floqy Web

## Overview

**Creative North Star: "The Camera Bezel Bench"**

Floqy Web documents a native macOS hardware-notch utility using dark matte graphite grounds and a live top-edge MacBook bezel specimen. The system follows the Modern Mac Utility Standard (`canon`) calibrated alongside NotchNook, Alcove, and Raycast: restrained dark layers, crisp 1px structural boundaries, unmistakable Latest Release `.dmg` actions, and verifiable technical facts.

Every section exists for a concrete evaluation step before downloading an ad-hoc signed Mac utility: inspecting what sits inside the hardware notch, switching the six symmetrical wings, reading optional permission rules, and scanning chronological GitHub release logs.

**Key Characteristics:**
- Dark hardware graphite ground (`#090A0D`) anchoring the camera cutout in Obsidian black (`#020304`)
- Single calibrated sky-cyan accent (`#38BDF8`) reserved for Latest Release DMG downloads, active state borders, and live specimen indicators
- Symmetrical 2-column Left & Right Wing reference overview replacing duplicate tab rails or uniform bento grids
- Focused Latest Release card with direct `.dmg` download and SHA-256 copy

## Colors

One chromatic sky accent paired with deep graphite neutrals so the MacBook bezel and release download links carry immediate hierarchy.

### Primary
- **Signal Sky** (`#38BDF8`): Primary Download Latest `.dmg` button background (`#06131C` dark ink for `8.77:1` contrast), active workbench border, Latest Release indicator, and `:focus-visible` outlines.

### Neutral
- **Graphite Ground** (`#090A0D`): Base page canvas behind all sections (`18.44:1` contrast with primary ink).
- **Smoked Surface** (`#111318`): Header bar, interactive module workbench, install/permission panels, and changelog release cards.
- **Elevated Ink** (`#171A21`): Segmented filter controls, capability cells, and interactive specimen sub-panes.
- **Optical Bezel** (`#020304`): Default Obsidian hardware notch cutout silhouette.
- **Alabaster Ink** (`#F5F7FA`): Headings, release tags, and primary copy.
- **Slate Secondary Ink** (`#B5BDC9`): Body descriptions and feature copy (`10.45:1` on `#090A0D`).
- **Muted Metadata Ink** (`#9CA6B5`): Timestamps, SHA-256 footers, and search placeholders (`7.55:1` on `#111318`).

### Named Rules
**The One Accent Rule.** `#38BDF8` marks primary download actions and selected control states only. Feature lists and permission cells stay neutral unless selected.

## Typography

**Display Font:** Bricolage Grotesque (`-apple-system, BlinkMacSystemFont, sans-serif` fallback)
**Body Font:** Host Grotesk (`-apple-system, BlinkMacSystemFont, sans-serif` fallback)
**Label/Mono Font:** Chivo Mono (`ui-monospace, SFMono-Regular, Menlo, monospace` fallback)

**Character:** Tight geometric grotesque display headlines paired with highly legible sans body copy and crisp monospace metadata for version tags, macOS shortcuts, and SHA-256 digests.

### Hierarchy
- **Display** (`800`, `clamp(2.35rem, 4.4vw, 3.85rem)`, `1.03` line-height, `-0.035em` tracking): Hero H1 only.
- **Headline** (`700`, `clamp(1.75rem, 3vw, 2.4rem)`, `1.1` line-height, `-0.03em` tracking): Section H2 headings.
- **Body** (`400`, `1rem`, `1.6` line-height, `58ch` to `74ch` max measure): Feature descriptions, install steps, and release bullets.
- **Mono** (`500`, `0.84rem`, `tabular-nums`): Version tags, byte sizes, keyboard shortcuts (`⌘⇧Space`), and SHA-256 checksums.

## Layout

Max container width `1160px` (`min(100% - 2rem, 1160px)`). Desktop opens with an asymmetric 2-column hero split (`0.92fr / 1.08fr`), steps into a 2-column Left &amp; Right Wing specification overview, alternates into a `0.95fr / 1.05fr` Install/Privacy ledger, and closes with a focused Latest Release card.

Below `980px`, multi-column grids collapse into single-column stacks; below `720px`, desktop nav links hide behind a labeled `Menu` toggle button (closable via `Esc`), notch wing grids stack into single columns, and primary CTA buttons expand to full row width.

## Elevation & Depth

Tonal layering through subtle 1px borders (`#252932`, `#4A5263`) separates cards cleanly against `#090A0D`. Only the hardware specimen frame carries a grounded offset drop shadow (`0 22px 48px rgba(0, 0, 0, 0.55)`). Sticky navigation uses one intentional frosted backdrop (`rgba(9, 10, 13, 0.86)` with `blur(14px)`).

## Shapes

- Small controls, primary CTA buttons, and inputs use `6px` (`--radius-sm`).
- Panels, changelog cards, and inspector frames use `12px` (`--radius-md`).
- Outer hardware specimen stage uses `18px` (`--radius-lg`), while the simulated hardware notch silhouette mirrors macOS `0 0 18px 18px` bottom corners.

## Components

### Buttons
- **Shape:** `6px` border radius, minimum `44px` to `46px` height for touch accessibility.
- **Primary:** `#38BDF8` fill, `#06131C` text, `12px 20px` padding; lightens to `#7DD3FC` on `:hover`.
- **Secondary / Ghost:** `#111318` or transparent background, `#4A5263` border, `#F5F7FA` text.

### Navigation
- Sticky top bar with `36x36` real [AppIcon.png](file:///Users/budiman.susanto/Documents/Personal/floqy/Resources/AppIcon.png), section anchor links (`Specimen`, `Modules`, `Install & Privacy`, `Changelog`), GitHub link, right-aligned Download action, and mobile `Menu` drawer.

### Hardware Notch Specimen (Signature Component)
- Anchored flush at the top edge of `#mac-stage` (`#06070A`) with simulated camera cutout, theme switcher (`Obsidian`, `Midnight`, `Pure White`, `Sakura Blush`, `Rose Velvet`), 6-wing switcher, 5 cursor-reactive Idle Companions, Dual-Slot Compact preview, and 47s walkthrough video stream toggle.

## Do's and Don'ts

### Do:
- **Do** keep `44px` minimum interactive tap targets across every mobile control and copy button.
- **Do** preserve `tabular-nums` (`font-variant-numeric: tabular-nums`) on version tags, file sizes, and SHA-256 checksums.
- **Do** resolve the Latest Release `.dmg` link dynamically from GitHub Releases with verified fallback metadata.

### Don't:
- **Don't** place decorative eyebrow badges or pulsing status dots above headings.
- **Don't** invent telemetry counts, fake testimonials, or gradient text overlays.
- **Don't** allow em dashes (`—`) in UI prose or changelog copy.
