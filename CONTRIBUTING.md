# Contributing to Floqy

Thank you for contributing to Floqy. We welcome bug fixes, performance improvements, and focused UX refinements.

## Prerequisites

- macOS 14.0+
- Swift 5.9+ / Swift 6 (Xcode Command Line Tools or Xcode)
- Zero external Swift packages or third-party dependencies

## Build and Test

1. Build the release app bundle:

```bash
./scripts/build-app.sh release
```

2. Run `CoreSelfCheck` before submitting any pull request:

```bash
swiftc Tests/CoreSelfCheck.swift \
  Sources/Floqy/Core/AIActivityLogic.swift \
  Sources/Floqy/Core/DailyFlowLogic.swift \
  Sources/Floqy/Core/HardwareStatusLogic.swift \
  Sources/Floqy/Core/NotchGeometry.swift \
  Sources/Floqy/Core/NotchShape.swift \
  Sources/Floqy/Core/NotchState.swift \
  Sources/Floqy/Core/ProductivityToolsLogic.swift \
  Sources/Floqy/Core/SystemLogic.swift \
  -o /tmp/floqy-self-check && /tmp/floqy-self-check && rm -f /tmp/floqy-self-check
```

## Pull Request Guidelines

- Keep changes focused and minimal without adding external dependencies.
- Match existing Swift, SwiftUI, and AppKit conventions in `Sources/Floqy/`.
- Add the project license header to any new `.swift` file under `Sources/`:

```swift
// Copyright (C) 2026 budimansusanto777
// SPDX-License-Identifier: GPL-3.0-only
```

- All contributions are licensed under the [GNU General Public License v3.0](LICENSE).
