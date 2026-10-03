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
        .background(.quaternary, in: Capsule())
        .accessibilityElement(children: onRemove == nil ? .combine : .contain)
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

struct StatusBadge: View {
    let status: DeckStatus

    var body: some View {
        switch status {
        case .active:
            EmptyView()
        case .completed:
            Label("Completed", systemImage: "checkmark.seal.fill").foregroundStyle(.green).scaledFont(.caption)
        case .archived:
            Label("Archived", systemImage: "archivebox.fill").foregroundStyle(.secondary).scaledFont(.caption)
        }
    }
}

struct ExamBadge: View {
    let days: Int

    var body: some View {
        Label(text, systemImage: "calendar").scaledFont(.caption).foregroundStyle(color)
    }

    private var text: String {
        switch days {
        case ..<0: "Exam passed"
        case 0: "Exam today"
        case 1: "Exam tomorrow"
        default: "Exam in \(days) days"
        }
    }

    private var color: Color {
        switch days {
        case ..<0: .secondary
        case 0...7: .red
        case 8...21: .orange
        default: .secondary
        }
    }
}
