// How things inside the panel answer the pointer: every button gives under a press and springs back, highlights fade
// instead of switching, and what changes melts into what replaces it. Kept in one place so it all feels like one thing.

import SwiftUI

enum Move {
    /// Down is quick, so even a fast click is felt. Back up has a little life in it.
    static let press = Animation.spring(response: 0.15, dampingFraction: 1)
    static let release = Animation.spring(response: 0.34, dampingFraction: 0.6)
    static let hover = Animation.easeOut(duration: 0.15)
    /// Tabs, tiles and anything that travels.
    static let travel = Animation.spring(response: 0.36, dampingFraction: 0.86)
    /// One thing melting into another.
    static let melt = Animation.smooth(duration: 0.32)
}

/// Gives under the pointer. With Reduce Motion it only dims.
struct PressStyle: ButtonStyle {
    var scale = 0.9
    @Environment(\.accessibilityReduceMotion) private var still

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        configuration.label
            .scaleEffect(down && !still ? scale : 1)
            .opacity(down ? 0.72 : 1)
            .animation(down ? Move.press : Move.release, value: down)
    }
}

/// The soft disc behind a round button: grows in under the pointer.
struct HoverDisc: View {
    let on: Bool
    var body: some View {
        Circle().fill(.white.opacity(on ? 0.14 : 0)).scaleEffect(on ? 1 : 0.78).animation(on ? Move.hover : .easeOut(duration: 0.28), value: on)
    }
}

/// Swaps its content for the next one with a short blur, or a plain fade with Reduce Motion.
struct Melt: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        if still { content.transition(.opacity) } else { content.transition(.blurReplace) }
    }
}

extension View {
    func melts() -> some View { modifier(Melt()) }

    /// A small push in the direction of a skip, and back.
    func nudge(_ x: CGFloat, trigger: Int) -> some View {
        keyframeAnimator(initialValue: CGFloat(0), trigger: trigger) { v, dx in v.offset(x: dx) } keyframes: { _ in
            CubicKeyframe(x, duration: 0.09)
            SpringKeyframe(0, duration: 0.4, spring: SwiftUI.Spring(response: 0.32, dampingRatio: 0.55))
        }
    }
}
