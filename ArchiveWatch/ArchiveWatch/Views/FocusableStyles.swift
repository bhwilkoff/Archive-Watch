#if os(tvOS)
import SwiftUI

// ButtonStyles for tvOS 26. Each uses Liquid Glass where the tvOS 26
// HIG prescribes it (chips, CTAs, icon buttons, sidebar rows), reads
// @Environment(\.isFocused) for a custom focus treatment, and pairs
// with .focusEffectDisabled() at call sites to suppress the default
// halo. Per docs/tvos-playbook.md §2.1: never .buttonStyle(.plain) —
// it silently breaks focusability on tvOS.

// MARK: - Chip / filter bubble

struct ChipButtonStyle: ButtonStyle {
    let isOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration, isOn: isOn)
    }

    struct StyleBody: View {
        @Environment(\.isFocused) private var isFocused
        let configuration: ButtonStyleConfiguration
            let isOn: Bool

        var body: some View {
            // §5.4: focus is the white fill, set is the checkmark, so pressing
            // a focused chip changes it where the viewer is looking.
            HStack(spacing: 10) {
                if isOn { Image(systemName: "checkmark").font(.caption.weight(.bold)) }
                configuration.label
            }
            .font(.callout.weight(.semibold))
            .foregroundStyle(isFocused ? Color.black : Color.white.opacity(isOn ? 1 : 0.85))
            .padding(.horizontal, 26)
            .padding(.vertical, 14)
            .background(Color.white.opacity(isFocused ? 1 : isOn ? 0.28 : 0.10), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(isOn && !isFocused ? 0.7 : 0), lineWidth: 2))
            .scaleEffect(isFocused ? Motion.focusScaleButton : 1.0)
            .animation(Motion.focus, value: isFocused)
        }
    }
}

/// Brand chrome (Decision 013).
enum Brand {
    static let primary = Color(hex: "#FF5C35") ?? .orange
}

// MARK: - The three buttons (tvOS-DESIGN §5.3)
//
// A call site says which button it is and what it says. Font, padding, color
// and size live here: when each site brought its own, Play's icon touched its
// edge, five icon circles had five diameters, and Play was blue on one page
// and the film's category color on another.

extension View {
    /// The one thing this page is for. Orange everywhere.
    func primaryButton() -> some View { buttonStyle(PrimaryCTAStyle()).focusEffectDisabled() }
    /// Any other button with words.
    func secondaryButton() -> some View { buttonStyle(BarButtonStyle()).focusEffectDisabled() }
    /// An action that is only a symbol. `isOn`: it is set (favorited, watched).
    func iconButton(isOn: Bool = false) -> some View {
        buttonStyle(CircleIconStyle(isOn: isOn)).focusEffectDisabled()
    }
}

struct PrimaryCTAStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { StyleBody(configuration: configuration) }

    struct StyleBody: View {
        @Environment(\.isFocused) private var isFocused
        @Environment(\.isEnabled) private var isEnabled
        let configuration: ButtonStyleConfiguration

        var body: some View {
            configuration.label
                .font(.title3.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(.white)
                .padding(.horizontal, 36)
                .frame(minHeight: CircleIconStyle.diameter)
                .background(Brand.primary, in: Capsule())
                .overlay(Capsule().strokeBorder(.white, lineWidth: isFocused ? 4 : 0))
                .opacity(isEnabled ? 1 : 0.4)
                .scaleEffect(isFocused ? Motion.focusScaleWide : 1.0)
                .shadow(color: .black.opacity(isFocused ? 0.5 : 0), radius: 18, y: 8)
                .animation(Motion.focus, value: isFocused)
        }
    }
}

struct CircleIconStyle: ButtonStyle {
    static let diameter: CGFloat = 84
    var isOn = false

    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration, isOn: isOn)
    }

    struct StyleBody: View {
        @Environment(\.isFocused) private var isFocused
        let configuration: ButtonStyleConfiguration
        let isOn: Bool

        var body: some View {
            configuration.label
                .labelStyle(.iconOnly)
                .font(.system(size: TVType.heading, weight: .medium))
                // On is the filled symbol on a lighter disc. Orange is Play's alone.
                .foregroundStyle(isFocused ? .black : .white)
                .frame(width: CircleIconStyle.diameter, height: CircleIconStyle.diameter)
                .background(Color.white.opacity(isFocused ? 1 : isOn ? 0.36 : 0.16), in: Circle())
                .scaleEffect(isFocused ? Motion.focusScaleButton : 1.0)
                .animation(Motion.focus, value: isFocused)
        }
    }
}

/// A round picture that can be opened: a ring and a lift, no fill of its own.
struct AvatarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { StyleBody(configuration: configuration) }

    struct StyleBody: View {
        @Environment(\.isFocused) private var isFocused
        let configuration: ButtonStyleConfiguration

        var body: some View {
            configuration.label
                .overlay(Circle().strokeBorder(.white, lineWidth: isFocused ? 4 : 0))
                .scaleEffect(isFocused ? Motion.focusScaleButton : 1.0)
                .animation(Motion.focus, value: isFocused)
        }
    }
}

// MARK: - Reading block
//
// For long-form text a viewer must be able to reach, scroll to and READ: a
// synopsis, a review. Focus changes NOTHING about the geometry — no padding
// swing, no line-limit swing, no scale. That rule is the whole point of this
// style: the previous synopsis block expanded from 6 lines to its full length
// while focused, so the page reflowed every time focus passed through it on
// the way down (owner, 2026-09-04: "the description text reflows multiple
// times as you scroll down the page"). A block that resizes as focus crosses
// it makes everything below it jump, repeatedly, while the viewer is trying
// to read.
//
// Focus is shown by a ring and a lift in contrast, both of which are free.
// Expanding is a deliberate Select, never a side effect of scrolling.
struct PanelRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { StyleBody(configuration: configuration) }

    struct StyleBody: View {
        @Environment(\.isFocused) private var isFocused
        let configuration: ButtonStyleConfiguration

        var body: some View {
            configuration.label
                .background(.white.opacity(isFocused ? 0.28 : 0.11), in: .rect(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white, lineWidth: isFocused ? 4 : 0))
                .animation(Motion.focus, value: isFocused)
        }
    }
}

struct ReadingCardStyle: ButtonStyle {
    var padded: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration, padded: padded)
    }

    struct StyleBody: View {
        @Environment(\.isFocused) private var isFocused
        let configuration: ButtonStyleConfiguration
        let padded: Bool

        var body: some View {
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
                // CONSTANT padding — not `isFocused ? 16 : 0`.
                .padding(padded ? 16 : 0)
                .background {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(.white.opacity(isFocused ? 0.10 : 0.0))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(.white.opacity(isFocused ? 0.55 : 0.0),
                                      lineWidth: 2)
                }
                // No scaleEffect either: a scaled block shifts the text under
                // the viewer's eye mid-sentence.
                .animation(Motion.focus, value: isFocused)
        }
    }
}

/// Secondary: white on a faint capsule, black on solid white when focused. The
/// system `.bordered` drew low-contrast accent text on these dark pages.
struct BarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration)
    }

    struct StyleBody: View {
        @Environment(\.isFocused) private var isFocused
        @Environment(\.isEnabled) private var isEnabled
        let configuration: ButtonStyleConfiguration

        var body: some View {
            configuration.label
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 28)
                .padding(.vertical, 14)
                .opacity(isEnabled ? 1 : 0.4)
                .foregroundStyle(isFocused ? Color.black : Color.white)
                .background(
                    isFocused ? AnyShapeStyle(Color.white)
                              : AnyShapeStyle(Color.white.opacity(0.16)),
                    in: Capsule()
                )
                .scaleEffect(isFocused ? Motion.focusScaleButton : 1.0)
                .animation(Motion.focus, value: isFocused)
        }
    }
}

#endif
