//
//  ProcessingSpinner.swift
//  VibeHUD
//
//  Animated symbol spinner for processing state
//

import SwiftUI

struct ProcessingSpinner: View {
    var color: Color = ProcessingSpinner.defaultColor

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let defaultColor = Color(red: 0.85, green: 0.47, blue: 0.34) // Claude orange
    static let frameInterval: TimeInterval = 0.15
    private static let symbols = ["·", "✢", "✳", "∗", "✻", "✽"]

    /// Driven by `TimelineView` rather than `Timer.publish` + `@State`.
    /// A timer publisher updated state 6.7 times a second, which invalidated the
    /// whole enclosing row (session rings, notch shape, token labels). The timeline
    /// only re-evaluates this glyph, and takes the frame from the clock so every
    /// spinner stays on the same phase.
    var body: some View {
        TimelineView(.animation(minimumInterval: Self.frameInterval, paused: reduceMotion)) { context in
            glyph(at: context.date)
        }
        .frame(width: 12, alignment: .center)
        .accessibilityHidden(true)
    }

    private func glyph(at date: Date) -> some View {
        Text(Self.symbols[Self.frame(at: date)])
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(color)
    }

    private static func frame(at date: Date) -> Int {
        Int(date.timeIntervalSinceReferenceDate / frameInterval) % symbols.count
    }
}

#Preview {
    ProcessingSpinner()
        .frame(width: 30, height: 30)
        .background(.black)
}
