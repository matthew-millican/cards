#if os(macOS)
    import AppKit
    import Features
    import SwiftUI

    /// A card window that floats above other apps without taking over from the one being used. Clicking it lets the
    /// number keys answer.
    private final class FloatingPanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    /// Shows the ambient card in a floating panel whenever there is one, and hides it when there is not.
    @MainActor
    final class AmbientPanelController {
        private static let screenMargin: CGFloat = 20

        private let model: AmbientViewModel
        private let panel: FloatingPanel
        private let hostingView: NSHostingView<AmbientCardView>

        init(model: AmbientViewModel, appearance: AppearanceModel) {
            self.model = model
            hostingView = NSHostingView(rootView: AmbientCardView(model: model, appearance: appearance))
            panel = FloatingPanel(
                contentRect: .zero, styleMask: [.nonactivatingPanel, .fullSizeContentView], backing: .buffered,
                defer: true)
            panel.contentView = hostingView
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.isMovableByWindowBackground = true
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.hasShadow = true
            panel.isOpaque = false
            panel.backgroundColor = .clear
            observe()
        }

        /// Runs again each time the card changes.
        private func observe() {
            withObservationTracking {
                update(isShowing: model.phase != .idle)
            } onChange: {
                Task { @MainActor in self.observe() }
            }
        }

        /// The panel never takes the keyboard from the app in use, so VoiceOver is told that a question has appeared.
        private func announce(_ prompt: String) {
            NSAccessibility.post(
                element: NSApp as Any, notification: .announcementRequested,
                userInfo: [
                    .announcement: "Quick question. \(prompt)",
                    .priority: NSAccessibilityPriorityLevel.high.rawValue,
                ])
        }

        /// Fits the panel to the card. It opens at the top right and keeps its top edge as the card changes size.
        private func update(isShowing: Bool) {
            guard isShowing else { return panel.orderOut(nil) }
            if !panel.isVisible, case .asking(let question) = model.phase { announce(question.prompt) }
            hostingView.layoutSubtreeIfNeeded()
            let size = hostingView.fittingSize
            var origin = NSPoint(x: panel.frame.minX, y: panel.frame.maxY - size.height)
            if !panel.isVisible, let area = NSScreen.main?.visibleFrame {
                origin = NSPoint(
                    x: area.maxX - size.width - Self.screenMargin, y: area.maxY - size.height - Self.screenMargin)
            }
            panel.setFrame(NSRect(origin: origin, size: size), display: true)
            panel.orderFrontRegardless()
        }
    }
#endif
