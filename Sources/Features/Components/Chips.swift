import Domain
import SwiftUI

struct TagChip: View {
    let tag: String
    var onRemove: (() -> Void)?

    var body: some View {
        ScaledHStack(spacing: 4) {
            Text(tag)
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill").imageScale(.small)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove tag \(tag)")
            }
        }
        .scaledFont(.caption)
        .scaledPadding(.horizontal, 8)
        .scaledPadding(.vertical, 3)
        .background(.chip, in: Capsule())
        .accessibilityElement(children: onRemove == nil ? .combine : .contain)
    }
}

/// A tag to choose, as a filter or to choose what it tags; filled with the accent when chosen.
struct TagButton: View {
    let tag: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(tag)
                .scaledFont(.caption)
                .scaledPadding(.horizontal, 8)
                .scaledPadding(.vertical, 3)
                .background(isSelected ? ThemeStyle.accentFill : ThemeStyle.chip, in: Capsule())
                .foregroundStyle(isSelected ? ThemeStyle.onAccent : ThemeStyle.primaryText)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct TagList: View {
    let tags: [String]

    var body: some View {
        FlowLayout {
            ForEach(tags, id: \.self) { TagChip(tag: $0) }
        }
    }
}

extension DeckStatus {
    var title: String { rawValue.capitalized }
}

/// A completed or archived deck's status. It takes the font around it.
struct StatusBadge: View {
    let status: DeckStatus

    var body: some View {
        switch status {
        case .active:
            EmptyView()
        case .completed:
            Label("Completed", systemImage: "checkmark.seal.fill").foregroundStyle(.success)
        case .archived:
            Label("Archived", systemImage: "archivebox.fill").foregroundStyle(.secondaryText)
        }
    }
}

/// How long until the exam. It takes the font around it.
struct ExamBadge: View {
    let days: Int
    /// True when the badge sits on the accent colour, where the usual colours may not be readable.
    var isOnAccent = false

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "calendar").foregroundStyle(color)
        }
        .foregroundStyle(color)
    }

    private var text: String {
        switch days {
        case ..<0: "Exam passed"
        case 0: "Exam today"
        case 1: "Exam tomorrow"
        default: "Exam in \(days) days"
        }
    }

    private var color: ThemeStyle {
        if isOnAccent { return .onAccent }
        return switch days {
        case ..<0: .secondaryText
        case 0...7: .danger
        case 8...21: .warning
        default: .secondaryText
        }
    }
}
