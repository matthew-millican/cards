import Domain
import Grading
public import SwiftUI

/// Every setting, in four tabs. On the Mac it is the app's Settings window; on the iPad it is shown in a sheet.
public struct SettingsView: View {
    @State private var model: SettingsViewModel
    @Bindable private var ambient: AmbientViewModel
    @Bindable private var sync: SyncMonitor
    @State private var isShowingDiagnostics = false
    private let environment: AppEnvironment
    private let appearance: AppearanceModel
    private let changes: ChangeTracker

    public init(
        environment: AppEnvironment, ambient: AmbientViewModel, appearance: AppearanceModel, changes: ChangeTracker,
        sync: SyncMonitor
    ) {
        self.environment = environment
        self.appearance = appearance
        self.changes = changes
        _model = State(initialValue: SettingsViewModel(environment: environment))
        self.ambient = ambient
        self.sync = sync
    }

    public var body: some View {
        TabView {
            tab("General", systemImage: "gearshape") {
                appearanceSection
                themeSection
            }
            tab("Study", systemImage: "rectangle.stack") {
                StudyRulesSections(model: model)
                ambientSection
            }
            tab("AI", systemImage: "sparkles") {
                keySection
                modelSection
                generationModelSection
                spendingSection
                privacySection
            }
            tab("Data", systemImage: "externaldrive") {
                if sync.state != .throwaway { ICloudSection(sync: sync) }
                if model.snapshots != nil { dataSection }
                LibraryFileSection(environment: environment, changes: changes)
                diagnosticsSection
            }
        }
        #if os(macOS)
            .scaledFrame(minWidth: 520, idealWidth: 580, minHeight: 420, idealHeight: 600)
        #endif
        .sheet(isPresented: $isShowingDiagnostics) { DiagnosticsView(environment: environment).themedSheet() }
        .task {
            await model.load()
            await ambient.loadChoices()
        }
        // The study rules decide what deck pages show, so they reload once the settings are put away.
        .onDisappear { changes.didChange() }
        .errorAlert($model.errorMessage)
    }

    private func tab(_ title: String, systemImage: String, @ViewBuilder content: () -> some View) -> some View {
        Form { content() }
            .formStyle(.grouped)
            .background(.pageBackground)
            .tabItem { Label(title, systemImage: systemImage) }
    }

    private var themeSection: some View {
        ScaledSection {
            ThemeRow(name: "Match this device", swatches: [], isSelected: appearance.theme == nil) {
                appearance.theme = nil
            }
            ForEach(Theme.all) { theme in
                ThemeRow(name: theme.name, swatches: theme.swatches, isSelected: appearance.theme == theme) {
                    appearance.theme = theme
                }
            }
        } header: {
            Text("Colour theme")
        } footer: {
            Text(
                """
                Match this device uses Light or Dark to follow the device. Colours are adjusted where needed to stay \
                readable.
                """)
        }
    }

    private var appearanceSection: some View {
        let textSize = Binding(
            get: { Double(appearance.textSize.rawValue) },
            set: { appearance.textSize = TextSize(rawValue: Int($0.rounded())) ?? .standard })
        return ScaledSection {
            HStack {
                Image(systemName: "textformat.size.smaller").scaledFont(.title3).accessibilityHidden(true)
                Slider(value: textSize, in: 0...Double(TextSize.allCases.count - 1), step: 1)
                    .accessibilityLabel("Text size")
                    .accessibilityValue(appearance.textSize.percent)
                Image(systemName: "textformat.size.larger").scaledFont(.title3).accessibilityHidden(true)
            }
            Text("The quick brown fox jumps over the lazy dog.").foregroundStyle(.secondaryText)
            Button("Reset to Standard") { appearance.textSize = .standard }
                .disabled(appearance.textSize == .standard)
        } header: {
            Text("Text size")
        } footer: {
            Text("Changes the size of text throughout the app. Now \(appearance.textSize.percent).")
        }
    }

    private var dataSection: some View {
        let snapshots = model.snapshots ?? []
        return ScaledSection {
            LabeledContent("Last backup") {
                Text(snapshots.first?.takenAt.formatted(date: .abbreviated, time: .shortened) ?? "None yet")
            }
            LabeledContent("Backups kept", value: "\(snapshots.count)")
            FittingStack {
                Button("Back Up Now") { Task { await model.backUpNow() } }
                #if os(macOS)
                    if let folder = model.snapshotFolder {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                    }
                #endif
            }
        } header: {
            Text("Automatic backups")
        } footer: {
            Text(
                """
                A copy of your whole library, with review history, is saved once a day on this device, and the \
                latest \(BackupSnapshots.keepCount) are kept. To go back to one, use Import Library below.
                """)
        }
    }

    private var privacySection: some View {
        ScaledSection {
            ForEach(PrivacyDisclosure.points, id: \.self) { Text($0) }
        } header: {
            Text(PrivacyDisclosure.title)
        }
    }

    private var diagnosticsSection: some View {
        ScaledSection {
            Button("Show Diagnostics…") { isShowingDiagnostics = true }
        } header: {
            Text("Support")
        } footer: {
            Text("Counts and settings you can copy into a bug report. They never include card text, answers or keys.")
        }
    }

    private var keySection: some View {
        ScaledSection {
            Label(
                model.hasKey ? "A key is saved on this device" : "No key saved",
                systemImage: model.hasKey ? "checkmark.seal.fill" : "key"
            )
            .foregroundStyle(model.hasKey ? ThemeStyle.success : ThemeStyle.secondaryText)
            SecureField("API key", text: $model.keyDraft, prompt: Text("Paste your Anthropic API key"))
                .labelsHidden()
                .themedField()
                .accessibilityIdentifier("apiKeyField")
            FittingStack {
                Button("Check and Save") { Task { await model.saveKey() } }
                    .disabled(model.keyDraft.isBlank)
                    .accessibilityIdentifier("saveKeyButton")
                if model.hasKey {
                    Button("Remove Key", role: .destructive) { Task { await model.removeKey() } }
                }
            }
            if let notice = model.notice { Text(notice).foregroundStyle(.secondaryText) }
        } header: {
            Text("Anthropic API key")
        } footer: {
            Text(
                """
                Written answers are graded by Anthropic's AI. The key stays in this device's Keychain and is sent \
                only to Anthropic. Create a key just for this app at console.anthropic.com, and set a spend limit \
                there as a safety net.
                """)
        }
    }

    private var ambientSection: some View {
        ScaledSection {
            Stepper(
                "A card every \(ambient.config.intervalMinutes) minutes", value: $ambient.config.intervalMinutes,
                in: 5...120, step: 5)
            MenuPicker(
                title: "From", selection: $ambient.config.activeFromHour,
                options: (0..<ambient.config.activeUntilHour).map {
                    PickerOption(value: $0, title: AmbientConfig.hourName($0))
                })
            MenuPicker(
                title: "Until", selection: $ambient.config.activeUntilHour,
                options: ((ambient.config.activeFromHour + 1)...24).map {
                    PickerOption(value: $0, title: AmbientConfig.hourName($0))
                })
            Stepper(
                "At most \(ambient.config.dailyCap.counted("card")) a day", value: $ambient.config.dailyCap, in: 1...100
            )
            ScopePicker(scope: $ambient.config.scope, decks: ambient.availableDecks)
            #if os(macOS)
                LaunchAtLoginToggle()
            #endif
            if ambient.isPaused {
                Button("Resume Now") { ambient.resume() }
            } else {
                FittingStack {
                    Button("Pause for 1 Hour") { ambient.pause(hours: 1) }
                    Button("4 Hours") { ambient.pause(hours: 4) }
                    Button("24 Hours") { ambient.pause(hours: 24) }
                }
            }
        } header: {
            Text("Ambient mode")
        } footer: {
            Text(
                """
                In Ambient mode a multiple-choice card appears now and then, and a quick answer keeps its schedule up \
                to date. Cards you are about to forget come first.
                """)
        }
    }

    private var modelSection: some View {
        ScaledSection {
            MenuPicker(
                title: "Model", selection: $model.model,
                options: GradingModel.allCases.map { PickerOption(value: $0, title: $0.displayName) })
            LabeledContent("Price") { Text(model.model.priceDescription).foregroundStyle(.secondaryText) }
        } header: {
            Text("Grading model")
        } footer: {
            Text("Grading an answer costs a fraction of a cent. A more capable model can judge subtle answers better.")
        }
    }

    private var spendingSection: some View {
        ScaledSection {
            ProgressView(value: min(model.spentThisMonth, model.monthlyCap), total: model.monthlyCap)
            let dollars = FloatingPointFormatStyle<Double>.Currency(code: "USD")
            Text("\(model.spentThisMonth, format: dollars) of \(model.monthlyCap, format: dollars) used this month")
            Stepper("Monthly limit: \(model.monthlyCap, format: dollars)", value: $model.monthlyCap, in: 1...100)
        } header: {
            Text("Spending")
        } footer: {
            Text(
                """
                The limit covers every AI feature. When it is reached, answers are no longer graded and you can mark \
                them yourself, and cards cannot be made from PDFs until next month. This total is counted on this \
                device; the limit you set at Anthropic is the one that cannot be bypassed.
                """)
        }
    }
}

extension SettingsView {
    fileprivate var generationModelSection: some View {
        ScaledSection {
            MenuPicker(
                title: "Model", selection: $model.generationModel,
                options: GradingModel.allCases.map { PickerOption(value: $0, title: $0.displayName) })
            LabeledContent("Price") { Text(model.generationModel.priceDescription).foregroundStyle(.secondaryText) }
        } header: {
            Text("Making cards from PDFs")
        } footer: {
            Text(
                """
                Making cards is worth a capable model: it decides what is worth learning and writes the questions. \
                About 20 pages cost $0.15 to $0.25, and you see the estimate before anything is made.
                """)
        }
    }
}
