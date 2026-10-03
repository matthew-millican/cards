import SwiftUI

/// A toolbar button whose title follows the text size. The system draws toolbar titles at a fixed size on the Mac.
struct ToolbarButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) { Text(title).scaledFont(.body) }
    }
}
