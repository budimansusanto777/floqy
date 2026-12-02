// Copyright (C) 2026 budimansusanto777
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// Root SwiftUI container hosted inside NotchPanel, rendering the flat hardware-matched shell and state views.
struct NotchRootView: View {
    @ObservedObject var manager: NotchManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExpandedContentVisible: Bool = false
    @State private var isIdleContentVisible: Bool = true

    private var effectiveHomeSubView: HomeSubView {
        manager.isShowingInlineSettings ? .overview : manager.homeSubView
    }

    private var shellSize: CGSize {
        manager.geometry.shellSize(
            for: manager.mode,
            homeSubView: effectiveHomeSubView,
            activeTab: manager.activeTab,
            idleAppearance: manager.idleAppearance
        )
    }

    private var idleSize: CGSize {
        manager.geometry.shellSize(
            for: .idle,
            idleAppearance: manager.idleAppearance
        )
    }

    private var expandedSize: CGSize {
        manager.geometry.shellSize(
            for: .expanded,
            homeSubView: effectiveHomeSubView,
            activeTab: manager.activeTab,
            idleAppearance: manager.idleAppearance
        )
    }

    private var earRadius: CGFloat {
        if case .idle = manager.mode {
            let needsEars = manager.idleAppearance.isSideWing
                || (manager.idleAppearance.usesBottomChin && manager.idleWidth == .full)
            return needsEars ? NotchGeometry.earWidth : 0
        }
        return NotchGeometry.earWidth
    }

    private var taperedChinInset: CGFloat {
        manager.geometry.taperedChinInset(
            for: manager.mode,
            idleAppearance: manager.idleAppearance,
            idleWidth: manager.idleWidth
        )
    }

    private var leftLeadingInset: CGFloat {
        manager.geometry.leftLeadingInset(
            for: manager.mode,
            idleAppearance: manager.idleAppearance
        )
    }

    private var cameraHeight: CGFloat {
        manager.geometry.notchSafeTopHeight
    }

    private var totalWidth: CGFloat {
        shellSize.width + manager.geometry.earPadding(
            for: manager.mode,
            idleAppearance: manager.idleAppearance,
            idleWidth: manager.idleWidth
        )
    }

    private var bottomRadius: CGFloat {
        manager.geometry.bottomRadius(
            for: manager.mode,
            idleAppearance: manager.idleAppearance,
            idleWidth: manager.idleWidth
        )
    }

    private var shellShape: NotchShellShape {
        NotchShellShape(
            topEarRadius: earRadius,
            bottomCornerRadius: bottomRadius,
            taperedChinInset: taperedChinInset,
            leftLeadingInset: leftLeadingInset,
            cameraHeight: cameraHeight
        )
    }

    private var centeredShellShape: CenteredNotchShellShape {
        CenteredNotchShellShape(
            shellWidth: totalWidth,
            shellHeight: shellSize.height,
            shell: shellShape
        )
    }

    private var shellAnimation: Animation {
        let expanding = manager.mode.isExpanded || manager.mode.isAlert
        if reduceMotion {
            return .easeInOut(duration: expanding ? 0.16 : 0.14)
        }
        return expanding
            ? .spring(response: 0.26, dampingFraction: 0.94)
            : .spring(response: 0.22, dampingFraction: 0.98)
    }

    var body: some View {
        let activeTheme = manager.effectiveThemePreset
        let palette = NotchColors.palette(for: activeTheme)
        let animKey = ShellAnimationKey(
            totalWidth: totalWidth,
            shellHeight: shellSize.height,
            earRadius: earRadius,
            bottomRadius: bottomRadius,
            taperedChinInset: taperedChinInset,
            leftLeadingInset: leftLeadingInset,
            activeTheme: activeTheme,
            isDragTargeted: manager.isDragTargeted
        )

        ZStack(alignment: .top) {
            // 1. Background layer (animates shell geometry and theme color together in one transaction).
            centeredShellShape
                .fill(palette.notchBackground)
                .animation(shellAnimation, value: animKey)

            // 2. Content layer (synchronous teardown on frame 0 so outgoing mode views never overlap).
            Group {
                switch manager.mode {
                case .idle:
                    NotchIdleView(
                        manager: manager,
                        productivity: manager.productivity,
                        hardware: manager.hardware
                    )
                    .frame(width: idleSize.width, height: idleSize.height)
                    .opacity(reduceMotion || isIdleContentVisible ? 1 : 0)
                case .compact(let activity):
                    let activityCompactSize = manager.geometry.shellSize(for: .compact(activity))
                    NotchCompactView(
                        manager: manager,
                        music: manager.music,
                        productivity: manager.productivity,
                        system: manager.system,
                        ai: manager.ai,
                        caffeine: manager.caffeine,
                        activity: activity
                    )
                    .frame(width: activityCompactSize.width, height: activityCompactSize.height)
                case .alert(let alert):
                    let alertSize = manager.geometry.shellSize(for: .alert(alert))
                    NotchAlertView(manager: manager, alert: alert)
                        .frame(width: alertSize.width, height: alertSize.height)
                case .expanded:
                    NotchExpandedView(manager: manager)
                        .frame(width: expandedSize.width, height: expandedSize.height)
                        .opacity(reduceMotion || isExpandedContentVisible ? 1 : 0)
                        .scaleEffect(reduceMotion || isExpandedContentVisible ? 1 : 0.97, anchor: .top)
                        .offset(y: reduceMotion || isExpandedContentVisible ? 0 : -6)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .mask {
                centeredShellShape
                    .animation(shellAnimation, value: animKey)
            }

            // 3. Border stroke layer.
            centeredShellShape
                .stroke(
                    manager.isDragTargeted ? palette.accentPrimary : palette.shellBorder,
                    lineWidth: manager.isDragTargeted ? 1.5 : (activeTheme == .obsidian ? 0 : 1)
                )
                .allowsHitTesting(false)
                .animation(shellAnimation, value: animKey)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.notchThemePreset, activeTheme)
        .environment(\.isDisplayAsleep, manager.isDisplayAsleep)
        .preferredColorScheme(manager.themePreset.isLight ? .light : .dark)
        .onAppear {
            isExpandedContentVisible = manager.mode.isExpanded
            isIdleContentVisible = !manager.mode.isExpanded
        }
        .onChange(of: manager.mode) { oldMode, newMode in
            if newMode.isExpanded {
                isIdleContentVisible = false
                if reduceMotion {
                    isExpandedContentVisible = true
                } else {
                    isExpandedContentVisible = false
                    withAnimation(.easeOut(duration: 0.16).delay(0.04)) {
                        isExpandedContentVisible = true
                    }
                }
            } else {
                isExpandedContentVisible = false
                if case .idle = newMode {
                    if reduceMotion || !(oldMode.isExpanded || oldMode.isAlert) {
                        isIdleContentVisible = true
                    } else {
                        isIdleContentVisible = false
                        withAnimation(.easeOut(duration: 0.12).delay(0.11)) {
                            isIdleContentVisible = true
                        }
                    }
                } else {
                    isIdleContentVisible = false
                }
            }
        }
    }
}

private struct ShellAnimationKey: Equatable {
    let totalWidth: CGFloat
    let shellHeight: CGFloat
    let earRadius: CGFloat
    let bottomRadius: CGFloat
    let taperedChinInset: CGFloat
    let leftLeadingInset: CGFloat
    let activeTheme: NotchThemePreset
    let isDragTargeted: Bool
}
