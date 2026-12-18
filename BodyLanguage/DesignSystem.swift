//
//  DesignSystem.swift
//  Reused from the Dog Translator app (SuperTranslator6), minus the brand
//  serif font, which this app does not ship.
//
//  A small, shared design system for the iOS 26 / HIG redesign. Everything
//  here is reused across screens so spacing, type, color, buttons, and the
//  standard empty / loading / error states stay consistent.
//
//  Conventions:
//   • Spacing uses a 4-pt grid (DS.Space).
//   • Brand color is reserved for the core object, the primary action, and
//     success moments - not app chrome.
//   • System typography (with Dynamic Type) is used everywhere.
//   • Primary action = filled brand capsule. Secondary = Liquid Glass capsule.
//

import SwiftUI

// MARK: - Brand palette

enum Brand {
    /// Core brand navy - used for text on light surfaces and the secondary action.
    static let navy = Color(red: 0.043, green: 0.145, blue: 0.271)
    /// Core brand amber - reserved for the primary action and success accents.
    static let amber = Color(red: 0.95, green: 0.68, blue: 0.18)
}

// MARK: - Spacing (4-pt grid)

enum DS {
    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }
}

// MARK: - Buttons

/// A filled capsule call-to-action. The app's standard button shape, used for
/// the home actions (amber) and the Correct / Wrong feedback buttons (green /
/// red). Full-width; press feedback via scale + opacity.
struct FilledCapsuleButtonStyle: ButtonStyle {
    var fill: Color
    var foreground: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .fontWeight(.semibold)
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(fill, in: Capsule())
            .opacity(configuration.isPressed ? 0.88 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// Quiet capsule: system Liquid Glass with NO tint fill. The label supplies its
/// own colors (a small colored icon + muted neutral text), so the button stays
/// low-emphasis and the content above it keeps the focus. Used for the
/// Correct / Wrong feedback buttons.
struct GlassCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline)
            // Regular weight (not bold) so these stay quiet and the
            // card above keeps the visual emphasis.
            .fontWeight(.regular)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .glassEffect(.regular.interactive(), in: .capsule)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// Primary call-to-action: the filled brand-amber capsule. One per screen.
struct PrimaryActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        FilledCapsuleButtonStyle(fill: Brand.amber).makeBody(configuration: configuration)
    }
}

/// Secondary action: a Liquid Glass capsule - lower emphasis than primary,
/// but still an important action. Uses system-provided glass.
struct SecondaryActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Brand.navy)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .glassEffect(.regular.interactive(), in: .capsule)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

// MARK: - Standard states

/// Centered loading state with a label.
struct LoadingStateView: View {
    var label: String

    var body: some View {
        VStack(spacing: DS.Space.l) {
            ProgressView()
                .controlSize(.large)
                .tint(Brand.navy)
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(DS.Space.xl)
    }
}

/// Inline error state with an optional retry action. Built on the native
/// `ContentUnavailableView` so it matches system empty/error presentation.
struct ErrorStateView: View {
    var title: String
    var message: String
    var retry: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            if let retry {
                Button("Try Again", action: retry)
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.amber)
            }
        }
    }
}
