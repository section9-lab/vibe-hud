//
//  AgentRingColorPicker.swift
//  VibeHUD
//
//  Ring colour swatch for a menu row plus the inline palette it opens.
//

import SwiftUI

/// Small colour dot shown to the left of a row's switch. It opens the inline palette.
struct AgentColorSwatchButton: View {
    let color: AgentRingColor
    let isEditing: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(color.color)
                .frame(width: 14, height: 14)
                .overlay(
                    Circle().strokeBorder(
                        Color.white.opacity(isEditing ? 0.9 : (isHovered ? 0.5 : 0.2)),
                        lineWidth: 1
                    )
                )
                .frame(width: 22, height: 22)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Ring colour")
        .accessibilityLabel("Ring colour")
        .accessibilityValue(color.displayName)
        .accessibilityAddTraits(isEditing ? .isSelected : [])
    }
}

/// Inline palette. Colours another agent already owns stay visible but disabled, so
/// the exclusivity rule is discoverable instead of silent.
struct AgentRingColorPicker: View {
    let source: SessionSource
    @ObservedObject var store: AgentRingColorStore
    let onDone: () -> Void

    private let columns = Array(repeating: GridItem(.fixed(24), spacing: 10), count: 5)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ring colour")
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.white.opacity(0.35))

            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                ForEach(AgentRingColor.allCases) { color in
                    swatch(for: color)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .padding(.leading, 16)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.white.opacity(0.03))
        )
    }

    @ViewBuilder
    private func swatch(for color: AgentRingColor) -> some View {
        let owner = store.owner(of: color, excluding: source)
        let isSelected = store.color(for: source) == color

        Button {
            guard store.set(color, for: source) else { return }
            onDone()
        } label: {
            ZStack {
                if isSelected {
                    Circle()
                        .strokeBorder(Color.white, lineWidth: 2)
                        .frame(width: 26, height: 26)
                }
                Circle()
                    .fill(color.color)
                    .frame(width: 18, height: 18)
                    .overlay(
                        Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                    )
            }
            .frame(width: 26, height: 26)
            .opacity(owner == nil ? 1 : 0.24)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(owner != nil)
        .help(helpText(for: color, owner: owner, isSelected: isSelected))
        .accessibilityLabel(color.displayName)
        .accessibilityValue(
            owner.map { "In use by \($0.displayName)" }
                ?? (isSelected ? "Selected" : "Available")
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func helpText(for color: AgentRingColor, owner: SessionSource?, isSelected: Bool) -> String {
        if let owner {
            return "\(color.displayName) — in use by \(owner.displayName)"
        }
        return isSelected ? "\(color.displayName) — selected" : color.displayName
    }
}
