//
//  MenuSwitch.swift
//  VibeHUD
//
//  Capsule on/off switch used by the notch menu rows.
//

import SwiftUI

/// A 32×18 capsule switch. `MenuToggleRow` keeps the whole row as the hit target, so this
/// view is purely visual: it animates the knob between states and stays out of the
/// accessibility tree (the row carries the on/off value).
struct MenuSwitch: View {
    let isOn: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let width: CGFloat = 32
    private static let height: CGFloat = 18
    private static let inset: CGFloat = 2

    private var knobSize: CGFloat { Self.height - Self.inset * 2 }

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(isOn ? TerminalColors.green : Color.white.opacity(0.18))

            Circle()
                .fill(Color.white)
                .frame(width: knobSize, height: knobSize)
                .offset(x: isOn ? Self.width - knobSize - Self.inset : Self.inset)
        }
        .frame(width: Self.width, height: Self.height)
        .animation(
            reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.86),
            value: isOn
        )
        .accessibilityHidden(true)
    }
}

#Preview {
    VStack(spacing: 12) {
        MenuSwitch(isOn: true)
        MenuSwitch(isOn: false)
    }
    .padding(20)
    .background(.black)
}
