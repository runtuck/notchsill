// How the notch moves: one shape that swells, grows and shrinks from the notch, on springs that can change their mind
// halfway without a jump. Pure maths, so it's unit tested; Islands.swift applies it to layers once per screen refresh.

import CoreGraphics
import Foundation

/// How opening and closing feel.
enum Feel: String, Codable, CaseIterable, Sendable {
    case smooth, snappy, bouncy

    var title: String {
        switch self {
        case .smooth: "Smooth"
        case .snappy: "Snappy"
        case .bouncy: "Bouncy"
        }
    }

    var opening: Spring {
        switch self {
        case .smooth: Spring(response: 0.46, damping: 0.82)
        case .snappy: Spring(response: 0.27, damping: 0.92)
        case .bouncy: Spring(response: 0.44, damping: 0.68)
        }
    }

    var closing: Spring {
        switch self {
        case .smooth: Spring(response: 0.38, damping: 1)
        case .snappy: Spring(response: 0.24, damping: 1)
        case .bouncy: Spring(response: 0.38, damping: 0.88)
        }
    }

    /// The small swell under the pointer, and the wings beside the notch.
    var small: Spring {
        switch self {
        case .smooth: Spring(response: 0.32, damping: 0.74)
        case .snappy: Spring(response: 0.20, damping: 0.9)
        case .bouncy: Spring(response: 0.32, damping: 0.6)
        }
    }
}

/// `response` is about how long it takes, in seconds. `damping` below 1 overshoots a little, 1 doesn't.
struct Spring: Equatable, Sendable {
    var response: Double
    var damping: Double

    /// The exact position and speed after `dt`, so the motion is the same at 60 and 120 frames per second.
    func step(offset x: Double, velocity v: Double, dt: Double) -> (Double, Double) {
        let w = 2 * Double.pi / response, z = min(damping, 1)
        if z >= 0.999 {
            let e = exp(-w * dt), k = v + w * x
            return (e * (x + k * dt), e * (v - w * k * dt))
        }
        let d = w * (1 - z * z).squareRoot(), e = exp(-z * w * dt), c = cos(d * dt), s = sin(d * dt)
        return (e * (x * c + (v + z * w * x) / d * s), e * (v * c - (z * w * v + w * w * x) / d * s))
    }
}

struct Sprung: Sendable {
    var value: Double
    var velocity = 0.0
    var target: Double
    var spring = Spring(response: 0.3, damping: 1)

    init(_ v: Double) { value = v; target = v }

    /// Returns true once it has arrived.
    mutating func step(_ dt: Double, within e: Double) -> Bool {
        let (x, v) = spring.step(offset: value - target, velocity: velocity, dt: dt)
        if abs(x) < e && abs(v) < e * 12 { jump(); return true }
        (value, velocity) = (target + x, v)
        return false
    }

    mutating func jump() { value = target; velocity = 0 }
}

/// Everything about the notch's look that moves.
struct Pose: Equatable, Sendable {
    var width: Double
    var height: Double
    var flare: Double
    var radius: Double
    /// Nothing to show: the shape fades away as it reaches this size.
    var idle = false
    /// How far the open panel has come out of the notch, 0 to 1, and how visible its content is.
    var out: Double = 0
    var content: Double = 0
    /// What sits beside the closed notch.
    var beside: Double = 0
    /// The line of light under the pointer.
    var light: Double = 0
}

struct NotchMotion: Sendable {
    private var width, height, flare, radius, out, content, beside, light: Sprung
    private(set) var target: Pose
    private(set) var moving = false

    init(_ p: Pose) {
        target = p
        (width, height, flare, radius) = (Sprung(p.width), Sprung(p.height), Sprung(p.flare), Sprung(p.radius))
        (out, content, beside, light) = (Sprung(p.out), Sprung(p.content), Sprung(p.beside), Sprung(p.light))
    }

    mutating func jump(to p: Pose) { self = NotchMotion(p) }

    /// Heads for a new pose from wherever it is, at the speed it has. With Reduce Motion the shape is simply there and only
    /// its content fades.
    mutating func aim(at p: Pose, feel: Feel, reduceMotion: Bool = false, following: Bool = false) {
        let opening = p.out > target.out, closing = p.out < target.out
        // A swell or a wing while the panel is still on its way in keeps the panel's spring.
        // Under your fingers it keeps up with them.
        let base = following ? Spring(response: 0.14, damping: 1) : p.out > 0.5 ? feel.opening : closing || out.value > 0.2 ? feel.closing : feel.small
        target = p
        var tall = base
        // Out sideways first and then down; in again the other way around.
        if opening { tall.response *= 1.12 }
        if closing { tall.response *= 0.92 }
        func set(_ s: inout Sprung, _ t: Double, _ spring: Spring) { s.target = t; s.spring = spring }
        set(&width, p.width, base)
        set(&height, p.height, tall)
        set(&flare, p.flare, Spring(response: base.response, damping: 1))
        set(&radius, p.radius, Spring(response: base.response, damping: 1))
        set(&out, p.out, base)
        set(&content, p.content, Spring(response: p.content > content.value ? base.response * 0.95 : base.response * 0.42, damping: 1))
        set(&beside, p.beside, Spring(response: p.beside > beside.value ? base.response : base.response * 0.5, damping: 1))
        set(&light, p.light, Spring(response: 0.22, damping: 1))
        if reduceMotion {
            width.jump(); height.jump(); flare.jump(); radius.jump(); out.jump(); light.jump()
        }
        moving = true
    }

    /// Moves on by `dt` seconds. A long pause counts as one slow frame, so a busy Mac never makes it skip ahead.
    mutating func step(_ dt: Double) {
        guard moving else { return }
        let t = min(max(dt, 0), 1 / 30)
        var still = width.step(t, within: 0.05)
        still = height.step(t, within: 0.05) && still
        still = flare.step(t, within: 0.05) && still
        still = radius.step(t, within: 0.05) && still
        still = out.step(t, within: 0.002) && still
        still = content.step(t, within: 0.004) && still
        still = beside.step(t, within: 0.004) && still
        still = light.step(t, within: 0.004) && still
        if still { moving = false }
    }

    mutating func finish() { jump(to: target) }

    /// Where it is now. Sizes never go below nothing, however hard a spring swings.
    var pose: Pose {
        func unit(_ v: Double) -> Double { min(max(v, 0), 1) }
        return Pose(width: max(width.value, 1), height: max(height.value, 1), flare: max(flare.value, 0), radius: max(radius.value, 0), idle: target.idle,
                    out: out.value, content: unit(content.value), beside: unit(beside.value), light: unit(light.value))
    }

    /// How solid the black is. At rest with nothing to show it is almost clear (just enough for macOS to notice the pointer).
    var shade: Double {
        guard target.idle else { return 1 }
        let p = pose
        return max(0.011, min(1, max((p.height - target.height) / 4, (p.width - target.width) / 8)))
    }

    /// The panel's content appears once the shape has made room for it.
    var contentOpacity: Double {
        let k = min(max((pose.content - 0.22) / 0.68, 0), 1)
        return k * k * (3 - 2 * k)
    }

    /// What sits beside the notch waits until the panel is nearly gone, so it never floats on a big empty shape.
    var besideOpacity: Double { pose.beside * min(max(1 - out.value / 0.25, 0), 1) }

    /// With glass: the black of the notch turns into glass as the panel leaves it, and back.
    var glassiness: Double {
        let k = min(max((out.value - 0.04) / 0.5, 0), 1)
        return k * k * (3 - 2 * k)
    }

    /// How out of focus the content is while it arrives or leaves, in points.
    var contentBlur: Double {
        let k = 1 - pose.content
        return k < 0.03 ? 0 : 14 * k
    }

    /// The content comes out of the notch with the shape.
    var contentScale: Double { 0.72 + 0.28 * out.value }
}
