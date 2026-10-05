import SwiftUI

/// A message where content would be: a symbol, a title, a line of explanation and any actions. The system's
/// `ContentUnavailableView` keeps its explanation at a fixed size on the Mac, so this draws its own.
struct EmptyState<Actions: View>: View {
    /// The symbol's size before the text size is applied.
    private static var symbolSize: CGFloat { 40 }

    private let title: String
    private let systemImage: String
    private let description: String?
    private let actions: Actions
    @Environment(\.textScale) private var textScale

    init(
        _ title: String, systemImage: String, description: String? = nil, @ViewBuilder actions: () -> Actions
    ) {
        self.title = title
        self.systemImage = systemImage
        self.description = description
        self.actions = actions()
    }

    var body: some View {
        ScaledVStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: Self.symbolSize * textScale))
                .foregroundStyle(.secondaryText)
                .accessibilityHidden(true)
            Text(title).scaledFont(.title2, weight: .bold).multilineTextAlignment(.center)
            if let description {
                Text(description).foregroundStyle(.secondaryText).multilineTextAlignment(.center)
            }
            actions
        }
        .scaledFont(.body)
        .scaledPadding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension EmptyState where Actions == EmptyView {
    init(_ title: String, systemImage: String, description: String? = nil) {
        self.init(title, systemImage: systemImage, description: description) { EmptyView() }
    }
}
