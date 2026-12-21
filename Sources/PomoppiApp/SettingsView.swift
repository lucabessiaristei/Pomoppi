import AppKit
import SwiftUI
import UniformTypeIdentifiers
import PomoppiCore
import PomoppiSprites
import PomoppiStrings

// Content of the SwiftUI `Settings` scene. `Tab(_:systemImage:)` only
// becomes a preference toolbar of icons when it lives in that scene —
// not in a custom NSWindow.
struct SettingsView: View {
    @ObservedObject var viewModel: SettingsViewModel
    @StateObject private var systemAppearance = SystemAppearanceObserver()
    @AppStorage("pomoppi.settingsTab") private var selectedTab = "general"

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab(L.t("tab.general"), systemImage: "macwindow", value: "general") {
                GeneralTab(viewModel: viewModel)
                    .updateBanner(viewModel.updateChecker, openUpdates: { selectedTab = "pomoppi" })
            }
            Tab(L.t("tab.pomodoro"), systemImage: "timer", value: "rhythm") {
                PomodoroTab(viewModel: viewModel)
                    .updateBanner(viewModel.updateChecker, openUpdates: { selectedTab = "pomoppi" })
            }
            Tab(L.t("tab.appearance"), systemImage: "paintpalette", value: "appearance") {
                AppearanceTab(viewModel: viewModel)
                    .updateBanner(viewModel.updateChecker, openUpdates: { selectedTab = "pomoppi" })
            }
            Tab(L.t("tab.keys"), systemImage: "keyboard", value: "keys") {
                KeysTab(viewModel: viewModel)
                    .updateBanner(viewModel.updateChecker, openUpdates: { selectedTab = "pomoppi" })
            }
            Tab(L.t("tab.sound"), systemImage: "bell", value: "sound") {
                AlertsTab(viewModel: viewModel)
                    .updateBanner(viewModel.updateChecker, openUpdates: { selectedTab = "pomoppi" })
            }
            Tab(L.t("tab.diary"), systemImage: "book.closed", value: "diary") {
                DiaryTab(viewModel: viewModel)
                    .updateBanner(viewModel.updateChecker, openUpdates: { selectedTab = "pomoppi" })
            }
            Tab(value: "pomoppi") {
                PomoppiTab(viewModel: viewModel)
            } label: {
                Label {
                    Text(L.t("tab.pomoppi"))
                } icon: {
                    Image(nsImage: PomoppiTabIcon.image)
                }
            }
        }
        // No bottom padding: each tab's Form scrolls right to the window's
        // bottom edge, where settingsForm() fades it out, so cut-off content
        // reads as "scroll for more" instead of ending on a blank strip.
        .scenePadding([.horizontal, .top])
        .frame(minWidth: 520, idealWidth: 560, minHeight: 400, idealHeight: 560)
        .preferredColorScheme(Self.preferredColorScheme(for: viewModel.settings.colorScheme, systemIsDark: systemAppearance.isDark))
        .onAppear(perform: disableSettingsRestoration)
        .background(ResizableWindowAccessor())
    }

    // The Settings scene would otherwise restore itself at login; Pomoppi
    // only opens this window from the gear, tray, or shortcut.
    private func disableSettingsRestoration() {
        for window in NSApp.windows where window !== NSApp.mainWindow {
            if window.title.contains("Settings") || window.identifier?.rawValue.contains("Settings") == true {
                window.isRestorable = false
            }
        }
    }

    // Applied here rather than at SettingsRootView's call site (PomoppiApp.swift):
    // this view's own `viewModel` is an @ObservedObject, so a live picker change
    // re-renders this body and the window follows immediately.
    //
    // "auto" used to pass `nil` here (defer to the system) — but AppKit only
    // reliably repaints a window when `.preferredColorScheme` hands it a real
    // *different concrete* value; clearing it back to nil doesn't force the
    // same redraw. Confirmed live: Dark -> Auto while the system is Light left
    // the window dark, and the "fix" (explicit Light, then Auto again) only
    // ever worked because Light already matched the system, so no repaint was
    // actually needed to look right. Resolving "auto" to a concrete value
    // ourselves — same approach as Windows' resolveDarkMode() in
    // SettingsWindow.swift, which never lets isDarkMode go "system, unresolved"
    // either — sidesteps that: every scheme, including Auto tracking a live
    // system flip via systemAppearance below, is a genuine value change AppKit
    // redraws for.
    private static func preferredColorScheme(for setting: String, systemIsDark: Bool) -> ColorScheme? {
        switch setting {
        case "light": return .light
        case "dark": return .dark
        default: return systemIsDark ? .dark : .light
        }
    }
}

// The Settings scene's window has no `.resizable` (`.windowResizability(
// .contentMinSize)` doesn't add it), and SwiftUI strips it again shortly
// after any insert, so a one-time fix doesn't stick. KVO on styleMask puts it
// back only when it's actually removed (twice per open in practice), not on
// a timer. The minimum stays SwiftUI's (SettingsView's own frame).
private struct ResizableWindowAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { AccessorView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class AccessorView: NSView {
        private var observation: NSKeyValueObservation?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observation = nil
            guard let window else { return }
            Self.makeResizable(window)
            observation = window.observe(\.styleMask) { window, _ in
                DispatchQueue.main.async { Self.makeResizable(window) }
            }
        }

        private static func makeResizable(_ window: NSWindow) {
            guard !window.styleMask.contains(.resizable) else { return }
            window.styleMask.insert(.resizable)
        }
    }
}

// Mirrors the OS light/dark setting via KVO on NSApp.effectiveAppearance —
// the officially recommended way to observe app-wide appearance changes
// (WWDC 2018 "Dark Mode"), and safe here since nothing in this app ever sets
// NSApp.appearance itself, so effectiveAppearance always tracks the system.
// Backs SettingsView.preferredColorScheme(for:systemIsDark:) above.
private final class SystemAppearanceObserver: ObservableObject {
    @Published private(set) var isDark: Bool
    private var observation: NSKeyValueObservation?

    init() {
        isDark = Self.currentIsDark()
        observation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            self?.isDark = Self.currentIsDark()
        }
    }

    private static func currentIsDark() -> Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
}

extension SettingsViewModel {
    fileprivate func binding<T>(_ keyPath: WritableKeyPath<PomoppiSettings, T>) -> Binding<T> {
        Binding(
            get: { self.settings[keyPath: keyPath] },
            set: { newValue in self.update { $0[keyPath: keyPath] = newValue } })
    }

    fileprivate func colorBinding(_ keyPath: WritableKeyPath<PomoppiSettings, String>) -> Binding<Color> {
        Binding(
            get: { Color(hex: self.settings[keyPath: keyPath]) },
            set: { newColor in self.update { $0[keyPath: keyPath] = newColor.toHex() } })
    }
}

private extension View {
    // The bottom fade (see SettingsView's scenePadding) plus a matching
    // extra content margin, so fully scrolled content ends above the fade
    // instead of under it. The mask's trailing strip stays opaque so the
    // scrollbar is never faded.
    func settingsForm() -> some View {
        let fadeHeight: CGFloat = 32
        return self
            .formStyle(.grouped)
            .contentMargins(.bottom, fadeHeight, for: .scrollContent)
            // Keeps the scroller off the window's bottom edge now that the
            // scene has no bottom padding.
            .contentMargins(.bottom, 16, for: .scrollIndicators)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .mask {
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: fadeHeight)
                    }
                    Color.black.frame(width: 16)
                }
            }
    }
}

// MARK: - Pomodoro

private struct PomodoroTab: View {
    @ObservedObject var viewModel: SettingsViewModel

    var body: some View {
        Form {
            Section {
                Stepper(
                    L.t("pomodoro.focus.lengthStepper", Int(viewModel.settings.focusMinutes)),
                    value: viewModel.binding(\.focusMinutes), in: 1...180, step: 1)
                Stepper(
                    L.t("pomodoro.focus.sessionsStepper", viewModel.settings.longBreakEvery),
                    value: viewModel.binding(\.longBreakEvery), in: 2...10)
            } header: {
                Text(L.t("pomodoro.focus.header"))
            } footer: {
                Text(L.t("pomodoro.focus.footer"))
            }
            Section {
                Stepper(
                    L.t("pomodoro.breaks.shortStepper", Int(viewModel.settings.shortBreakMinutes)),
                    value: viewModel.binding(\.shortBreakMinutes), in: 1...180, step: 1)
                Stepper(
                    L.t("pomodoro.breaks.longStepper", Int(viewModel.settings.longBreakMinutes)),
                    value: viewModel.binding(\.longBreakMinutes), in: 1...180, step: 1)
            } header: {
                Text(L.t("pomodoro.breaks.header"))
            }
            Section {
                Toggle(L.t("pomodoro.autoStart.breaks"), isOn: viewModel.binding(\.autoStartBreaks))
                Toggle(L.t("pomodoro.autoStart.focus"), isOn: viewModel.binding(\.autoStartFocus))
            } header: {
                Text(L.t("pomodoro.autoStart.header"))
            }
        }
        .settingsForm()
    }
}

// MARK: - Appearance

private struct AppearanceTab: View {
    @ObservedObject var viewModel: SettingsViewModel

    var body: some View {
        Form {
            Section {
                CardPickerGrid(
                    items: PomoppiSettings.friendIDs,
                    selected: viewModel.settings.friend,
                    cardSize: CGSize(width: 48, height: 48),
                    alignment: .leading,
                    label: { $0.capitalized },
                    image: { friend in
                        // Filled with paper first: friend art is line art
                        // ('#' ink, '.' transparent, 'w' paper highlights),
                        // so with no background of its own a light ink
                        // colour would go nearly invisible against no fill.
                        PixelPreviews.friendIcon(
                            friendID: friend, inkColor: viewModel.settings.inkColor, paperColor: viewModel.settings.paperColor)
                    },
                    onSelect: { friend in viewModel.update { $0.friend = friend } })
            } header: {
                Text(L.t("appearance.roommate.header"))
            }

            Section(L.t("appearance.windowEdge.header")) {
                CardPickerGrid(
                    items: PomoppiSettings.frameStyles,
                    selected: viewModel.settings.frameStyle,
                    cardSize: CGSize(width: 55, height: 62),
                    label: { L.t("frameStyle.\($0)", fallback: $0.capitalized) },
                    image: { style in
                        PixelPreviews.frameEdgeCard(
                            frameStyle: style,
                            inkColor: viewModel.settings.inkColor, paperColor: viewModel.settings.paperColor)
                    },
                    onSelect: { style in viewModel.update { $0.frameStyle = style } })
            }

            Section(L.t("appearance.background.header")) {
                CardPickerGrid(
                    items: PomoppiSettings.backgroundIDs,
                    selected: viewModel.settings.background,
                    // Wider/shorter than the frame-edge cards above: this
                    // preview crops to the top half of the frame, full
                    // width (see PixelPreviews.backgroundPatternCard), so
                    // its aspect ratio is ~110:62 rather than ~55:62.
                    cardSize: CGSize(width: 74, height: 42),
                    label: { L.t("background.\($0)", fallback: $0.capitalized) },
                    image: { background in
                        PixelPreviews.backgroundPatternCard(
                            backgroundID: background, frameStyle: viewModel.settings.frameStyle,
                            inkColor: viewModel.settings.inkColor, paperColor: viewModel.settings.paperColor)
                    },
                    onSelect: { background in viewModel.update { $0.background = background } })
            }

            Section(L.t("appearance.theme.header")) {
                ThemePresetPicker(viewModel: viewModel)
                ColorPicker(L.t("appearance.theme.ink"), selection: viewModel.colorBinding(\.inkColor), supportsOpacity: false)
                ColorPicker(L.t("appearance.theme.paper"), selection: viewModel.colorBinding(\.paperColor), supportsOpacity: false)
            }

            Section {
                Picker(L.t("appearance.size.label"), selection: viewModel.binding(\.scale)) {
                    ForEach([1, 2, 3, 4], id: \.self) { size in
                        Text("\(size)×").tag(size)
                    }
                }
                .pickerStyle(.segmented)
                LabeledContent(L.t("appearance.size.opacity")) {
                    HStack(spacing: 8) {
                        Slider(value: viewModel.binding(\.opacity), in: 0.3...1.0, step: 0.1)
                        Text("\(Int((viewModel.settings.opacity * 100).rounded()))%")
                            .font(.body.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 40, alignment: .trailing)
                    }
                }
            } header: {
                Text(L.t("appearance.size.header"))
            }
        }
        .settingsForm()
    }
}

private struct CardPickerGrid<ID: Hashable>: View {
    let items: [ID]
    let selected: ID
    var cardSize: CGSize = CGSize(width: 55, height: 62)
    // Applies to both the grid's own column alignment and each button's
    // inner VStack — the two must move together. `.center` (the default):
    // each button's VStack is only as wide as its widest child, and the
    // label text below often outgrows the fixed-size image above it by a
    // different amount per item, so centering both the grid column and the
    // VStack keeps every image on the same axis regardless of label width.
    // `.leading` pins both the grid column and the VStack's children to the
    // same edge instead, so image and label share one left edge per item —
    // mixing the two (grid `.leading` with VStack `.center`, or vice versa)
    // is what causes the zigzag, since the image would then be centred
    // inside a variable-width, edge-anchored button.
    var alignment: HorizontalAlignment = .center
    let label: (ID) -> String
    let image: (ID) -> NSImage?
    let onSelect: (ID) -> Void

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: max(cardSize.width, 56) + 8), spacing: 12)]
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: alignment, spacing: 12) {
            ForEach(items, id: \.self) { item in
                let isSelected = item == selected
                Button {
                    onSelect(item)
                } label: {
                    VStack(alignment: alignment, spacing: 6) {
                        cardPreview(for: item)
                            .frame(width: cardSize.width, height: cardSize.height)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: isSelected ? 2 : 1)
                            )
                        Text(label(item))
                            .font(.caption)
                            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func cardPreview(for item: ID) -> some View {
        if let nsImage = image(item) {
            Image(nsImage: nsImage)
                .interpolation(.none)
                .resizable()
                .aspectRatio(contentMode: .fit)
        } else {
            RoundedRectangle(cornerRadius: 6).fill(.quaternary)
        }
    }
}

private struct ThemePreset {
    let id: String
    let ink: String
    let paper: String
}

private let themePresets: [ThemePreset] = [
    ThemePreset(id: "bw", ink: "#000000", paper: "#FFFFFF"),
    ThemePreset(id: "cocoa", ink: "#2B1B12", paper: "#F4E9DC"),
    ThemePreset(id: "sakura", ink: "#5D2A42", paper: "#FFD6EC"),
    ThemePreset(id: "lavender", ink: "#372856", paper: "#E8DDFF"),
    ThemePreset(id: "mint", ink: "#1F473E", paper: "#D5F2E6"),
    ThemePreset(id: "peach", ink: "#683525", paper: "#FFE1CF"),
    ThemePreset(id: "pine", ink: "#E0FFC2", paper: "#064734"),
    ThemePreset(id: "midnight", ink: "#E2E8F0", paper: "#0F172A"),
    ThemePreset(id: "oled", ink: "#FFFFFF", paper: "#000000"),
    ThemePreset(id: "amber", ink: "#FFB000", paper: "#1A1100"),
    ThemePreset(id: "cherry", ink: "#FFE0E6", paper: "#6B1022"),
    ThemePreset(id: "lcdGreen", ink: "#276231", paper: "#80B391"),
]

private struct ThemePresetPicker: View {
    @ObservedObject var viewModel: SettingsViewModel

    // All 12 on one row (Windows wraps the same order into two rows of 6).
    // Tight at the window's minimum width, hence the smaller swatch and
    // names that shrink rather than truncate.
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: themePresets.count)

    var body: some View {
        // Same fix as CardPickerGrid: centre each item on its column so the
        // swatch aligns the same way regardless of preset-name width.
        LazyVGrid(columns: columns, alignment: .center, spacing: 10) {
            ForEach(themePresets, id: \.id) { preset in
                let isSelected = viewModel.settings.inkColor == preset.ink && viewModel.settings.paperColor == preset.paper
                Button {
                    viewModel.update {
                        $0.inkColor = preset.ink
                        $0.paperColor = preset.paper
                    }
                } label: {
                    VStack(spacing: 4) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color(hex: preset.paper))
                                .frame(width: 30, height: 30)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: isSelected ? 2 : 1)
                                )
                            Circle()
                                .fill(Color(hex: preset.ink))
                                .frame(width: 12, height: 12)
                        }
                        Text(L.t("theme.preset.\(preset.id)"))
                            .font(.caption2)
                            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - General

private struct GeneralTab: View {
    @ObservedObject var viewModel: SettingsViewModel

    var body: some View {
        Form {
            Section(L.t("general.widget.header")) {
                Toggle(L.t("general.widget.alwaysOnTop"), isOn: viewModel.binding(\.alwaysOnTop))
            }
            Section {
                Toggle(L.t("general.trayIcon.reverseTrayClick"), isOn: viewModel.binding(\.reverseTrayClick))
            } header: {
                Text(L.t("general.trayIcon.header"))
            } footer: {
                Text(viewModel.settings.reverseTrayClick
                    ? L.t("general.trayIcon.footer.reversed")
                    : L.t("general.trayIcon.footer.normal"))
            }
            Section {
                Toggle(L.t("general.startup.launchAtLogin"), isOn: viewModel.binding(\.launchAtLogin))
                if viewModel.loginItemNeedsApproval {
                    LabeledContent {
                        Button(L.t("general.startup.openLoginItems"), action: LoginItem.openSystemSettings)
                    } label: {
                        Text(L.t("general.startup.needsApproval")).foregroundStyle(.secondary)
                    }
                }
                Toggle(L.t("general.startup.startHidden"), isOn: viewModel.binding(\.startHidden))
            } header: {
                Text(L.t("general.startup.header"))
            } footer: {
                Text(L.t("general.startup.footer"))
            }
            Section {
                Picker(L.t("general.colorScheme.mode"), selection: viewModel.binding(\.colorScheme)) {
                    Text(L.t("general.colorScheme.auto")).tag("auto")
                    Text(L.t("general.colorScheme.light")).tag("light")
                    Text(L.t("general.colorScheme.dark")).tag("dark")
                }
                .pickerStyle(.segmented)
            } header: {
                Text(L.t("general.colorScheme.header"))
            } footer: {
                Text(L.t("general.colorScheme.footer"))
            }
            Section {
                // Every L.t in this window re-evaluates when settings publish,
                // so the whole form relabels live.
                Picker(L.t("general.language.label"), selection: viewModel.binding(\.language)) {
                    Text(L.t("general.language.system", L.displayName(of: L.resolvedSystemLanguage))).tag("system")
                    ForEach(L.languageIDs, id: \.self) { id in
                        Text(L.displayName(of: id)).tag(id)
                    }
                }
            } header: {
                Text(L.t("general.language.header"))
            }
        }
        .settingsForm()
    }
}

// MARK: - Pomoppi

private struct PomoppiTab: View {
    @ObservedObject var viewModel: SettingsViewModel
    @State private var showingResetConfirmation = false

    var body: some View {
        Form {
            Section {
                LabeledContent(L.t("updates.version", pomoppiVersion)) {
                    Button(L.t("pomoppi.whatsNew")) {
                        NSWorkspace.shared.open(UpdateChecker.releasePageURL(for: pomoppiVersion))
                    }
                    .buttonStyle(.link)
                }
            }
            Section {
                Toggle(L.t("general.updates.checkForUpdates"), isOn: viewModel.binding(\.checkForUpdates))
                UpdateStatusRow(updateChecker: viewModel.updateChecker)
            } header: {
                Text(L.t("general.updates.header"))
            }
            Section {
                Button(L.t("transfer.open")) { viewModel.openTransfer() }
            } header: {
                Text(L.t("transfer.header"))
            } footer: {
                Text(L.t("transfer.footer"))
            }
            FeedbackSection()
            Section {
                Button(L.t("pomoppi.dataFolder.show")) {
                    NSWorkspace.shared.open(viewModel.storageDir)
                }
            } header: {
                Text(L.t("pomoppi.dataFolder.header"))
            } footer: {
                Text(L.t("pomoppi.dataFolder.footer"))
            }
            Section {
                Button(L.t("general.reset.button"), role: .destructive) {
                    showingResetConfirmation = true
                }
            } header: {
                Text(L.t("general.reset.header"))
            } footer: {
                Text(L.t("general.reset.footer"))
            }
        }
        .settingsForm()
        .confirmationDialog(
            L.t("general.reset.confirm.title"),
            isPresented: $showingResetConfirmation,
            titleVisibility: .visible
        ) {
            Button(L.t("general.reset.confirm.button"), role: .destructive) {
                viewModel.resetToDefaults()
            }
        } message: {
            Text(L.t("general.reset.confirm.message"))
        }
    }
}

// The Pomoppi tab's icon: the menu-bar Pomoppi (`trayFrames[0]`), a 16x16
// "0"/"1" grid, as a template image. SF Symbols are heavier than a
// 1px-stroke pixel sprite, so each set pixel is drawn `strokeGrowth`
// larger on every side (in points) to thicken the strokes. The sprite sits
// top-left in its grid, so it's centered on its drawn pixels instead.
private enum PomoppiTabIcon {
    static let pointSize: CGFloat = 16
    static let strokeGrowth: CGFloat = 0

    static let image: NSImage = {
        let grid = GeneratedSprites.trayFrames.first ?? []
        let cell = pointSize / 16
        let set = grid.enumerated().flatMap { y, row in
            row.enumerated().compactMap { x, char in char == "1" ? (x, y) : nil }
        }
        let minX = set.map(\.0).min() ?? 0, maxX = set.map(\.0).max() ?? 15
        let minY = set.map(\.1).min() ?? 0, maxY = set.map(\.1).max() ?? 15
        let offsetX = ((pointSize - CGFloat(maxX - minX + 1) * cell) / 2).rounded() - CGFloat(minX) * cell
        let offsetY = ((pointSize - CGFloat(maxY - minY + 1) * cell) / 2).rounded() - CGFloat(minY) * cell
        let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: true) { _ in
            // One path filled once: per-pixel fills leave antialiased seams
            // between neighbors when the toolbar scales the image.
            let path = NSBezierPath()
            path.windingRule = .nonZero
            for (x, y) in set {
                path.appendRect(NSRect(
                    x: offsetX + CGFloat(x) * cell - strokeGrowth,
                    y: offsetY + CGFloat(y) * cell - strokeGrowth,
                    width: cell + 2 * strokeGrowth,
                    height: cell + 2 * strokeGrowth
                ))
            }
            NSColor.black.setFill()
            path.fill()
            return true
        }
        image.isTemplate = true
        return image
    }()
}

// "Pomoppi vX is available" above every tab but Pomoppi's own, which has the
// Updates row. Update goes there, where the progress shows. Later hides it
// until the next launch.
private struct UpdateBanner: ViewModifier {
    @ObservedObject var updateChecker: AppUpdateChecker
    let openUpdates: () -> Void

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            if case .updateAvailable(let tag, let pageURL, _) = updateChecker.latestResult,
               updateChecker.installState == .idle, !updateChecker.bannerDismissed {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text(L.t("updates.alert.title", tag))
                    Button(L.t("pomoppi.whatsNew")) { NSWorkspace.shared.open(pageURL) }
                        .buttonStyle(.link)
                    Spacer()
                    Button(L.t("updates.alert.later")) { updateChecker.bannerDismissed = true }
                    Button(L.t("updates.update")) {
                        openUpdates()
                        updateChecker.requestUpdate()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 20)
                .padding(.bottom, 4)
            }
        }
    }
}

private extension View {
    func updateBanner(_ updateChecker: AppUpdateChecker, openUpdates: @escaping () -> Void) -> some View {
        modifier(UpdateBanner(updateChecker: updateChecker, openUpdates: openUpdates))
    }
}

// The Pomoppi tab's Updates section check-for-updates row.
// `@ObservedObject` on updateChecker itself, not just viewModel: a
// background check that resolves while the window is already open (or a
// manual check firing while this tab isn't the visible one) both need to
// redraw this without the user touching anything.
private struct UpdateStatusRow: View {
    @ObservedObject var updateChecker: AppUpdateChecker
    @State private var manualState: ManualCheckState = .idle
    @State private var resetToIdleTask: DispatchWorkItem?

    private enum ManualCheckState {
        case idle, checking, upToDate, failed
    }

    var body: some View {
        LabeledContent(L.t("updates.status")) {
            actionView
        }
    }

    // The in-app update (SPEC.md §15) takes over the row while it
    // runs; otherwise an update found in the background takes priority over
    // the manual-check state machine, except mid-check (so a click doesn't
    // flash straight past "Checking…").
    @ViewBuilder
    private var actionView: some View {
        switch updateChecker.installState {
        case .downloading(let received, let total):
            HStack(spacing: 8) {
                ProgressView(value: Double(received), total: Double(max(total, 1)))
                    .frame(width: 110)
                Text(L.t("updates.downloading", Self.bytes(received), Self.bytes(total)))
                    .font(.body.monospacedDigit())
                    .foregroundStyle(.secondary)
                Button(L.t("common.cancel")) { updateChecker.cancelUpdate() }
                    .buttonStyle(.link)
            }
        case .verifying:
            Text(L.t("updates.verifying")).foregroundStyle(.secondary)
        case .installerOpened:
            HStack(spacing: 8) {
                Text(L.t("updates.installerOpened")).foregroundStyle(.secondary)
                Button(L.t("updates.openAgain")) { updateChecker.reopenInstaller() }
                    .buttonStyle(.link)
            }
        case .failed(let failure):
            HStack(spacing: 8) {
                Text(L.t("updates.failed", L.t("updates.failure.\(failure)", fallback: failure.clause))).foregroundStyle(.secondary)
                Button(L.t("updates.tryAgain"), action: updateChecker.requestUpdate)
                    .buttonStyle(.link)
                if case .updateAvailable(_, let pageURL, _) = updateChecker.latestResult {
                    Button(L.t("updates.releasePage")) { NSWorkspace.shared.open(pageURL) }
                        .buttonStyle(.link)
                }
            }
        case .idle:
            checkView
        }
    }

    @ViewBuilder
    private var checkView: some View {
        if case .updateAvailable(let tag, let pageURL, _) = updateChecker.latestResult, manualState != .checking {
            HStack(spacing: 8) {
                Text(L.t("updates.available", tag)).foregroundStyle(.secondary)
                Button(L.t("updates.update"), action: updateChecker.requestUpdate)
                Button(L.t("updates.releaseNotes")) { NSWorkspace.shared.open(pageURL) }
                    .buttonStyle(.link)
            }
        } else {
            switch manualState {
            case .checking:
                Text(L.t("updates.checking")).foregroundStyle(.secondary)
            case .upToDate:
                Text(L.t("updates.upToDate")).foregroundStyle(.secondary)
            case .failed:
                Button(L.t("updates.checkFailed"), action: checkNow)
                    .buttonStyle(.link)
            case .idle:
                Button(L.t("updates.checkNow"), action: checkNow)
                    .buttonStyle(.link)
            }
        }
    }

    private static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    private func checkNow() {
        resetToIdleTask?.cancel()
        manualState = .checking
        updateChecker.checkExplicitly { result in
            switch result {
            case .success(.updateAvailable):
                manualState = .idle
            case .success(.noUpdate):
                manualState = .upToDate
                let task = DispatchWorkItem { manualState = .idle }
                resetToIdleTask = task
                DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: task)
            case .failure:
                manualState = .failed
            }
        }
    }
}

// MARK: - Alerts

// Everything that happens when a focus or break ends: the chime, the visual
// ring, and the widget coming forward.
private struct AlertsTab: View {
    @ObservedObject var viewModel: SettingsViewModel

    var body: some View {
        Form {
            Section {
                Toggle(L.t("sound.chime.enabled"), isOn: viewModel.binding(\.soundEnabled))
                LabeledContent(L.t("sound.chime")) {
                    Picker(L.t("sound.chime"), selection: viewModel.binding(\.chime)) {
                        ForEach(PomoppiSettings.chimeIDs, id: \.self) { id in
                            Text(L.t("chime.\(id)", fallback: id.capitalized)).tag(id)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    // Selecting a chime previews it immediately — "tap it,
                    // hear it". No separate Play/replay control: a
                    // segmented Picker's selection binding doesn't fire on
                    // a reselect of the already-selected segment, so
                    // re-hearing the current chime means picking another
                    // option and back, same as any other segmented control
                    // here.
                    .onChange(of: viewModel.settings.chime) {
                        viewModel.chimePlayer.play(chime: viewModel.settings.chime, focusEnd: true)
                    }
                }
                // Only used while the chime is on. The Ring section below
                // stays live either way: ringSeconds is visual (SPEC.md §4).
                // Dimmed explicitly too: a disabled segmented control keeps
                // its selected segment highlighted and barely reads as off.
                .disabled(!viewModel.settings.soundEnabled)
                .opacity(viewModel.settings.soundEnabled ? 1 : 0.4)
            } header: {
                Text(L.t("sound.chime"))
            } footer: {
                Text(L.t("sound.chime.footer"))
                    .opacity(viewModel.settings.soundEnabled ? 1 : 0.5)
            }
            Section {
                Stepper(
                    ringLabel,
                    value: viewModel.binding(\.ringSeconds), in: 0...60, step: 5)
            } header: {
                Text(L.t("sound.ring.header"))
            } footer: {
                Text(L.t("sound.ring.footer"))
            }
            Section(L.t("general.widget.header")) {
                Toggle(L.t("general.widget.raiseOnEnd"), isOn: viewModel.binding(\.raiseOnEnd))
            }
        }
        .settingsForm()
    }

    // ringSeconds governs the visual ring only, never audio (SPEC.md §4),
    // so this stays enabled regardless of soundEnabled.
    private var ringLabel: String {
        let seconds = Int(viewModel.settings.ringSeconds)
        return seconds == 0 ? L.t("sound.ring.dontRing") : L.t("sound.ring.keepRinging", seconds)
    }
}

// MARK: - Diary

// Merged Log into Diary (2026-09-20 redesign, SPEC.md §8/§8b): one tab,
// three sections top to bottom — Session history (moved verbatim from the
// old Log tab), Export (the complete log as one file, in a chosen format:
// Markdown/text/ODT/JSON — SPEC.md §8b), Sync to folder (one summarized
// file per day, idempotent, no cursor — Erase below no longer touches one
// either).
private struct DiaryTab: View {
    @ObservedObject var viewModel: SettingsViewModel
    @State private var historySizeBytes: Int64 = 0
    @State private var showingEraseConfirmation = false
    @State private var pomodoroCount = 0
    @State private var exportStatus: String?
    @State private var syncStatus: String?

    var body: some View {
        Form {
            Section {
                Toggle(L.t("diary.history.record"), isOn: viewModel.binding(\.loggingEnabled))
                // The title only ever ends up in the log, so it's asked
                // only while recording (SPEC.md §5).
                Toggle(L.t("diary.history.askForTitle"), isOn: viewModel.binding(\.askForTaskName))
                    .disabled(!viewModel.settings.loggingEnabled)
                LabeledContent(L.t("diary.history.pomodorosRecorded")) {
                    HStack {
                        Text(L.t("diary.history.countAndSize", pomodoroCount, Self.formattedSize(historySizeBytes)))
                        Button(L.t("diary.history.open")) { viewModel.openDiary() }
                    }
                }
                Button(L.t("diary.history.erase"), role: .destructive) {
                    showingEraseConfirmation = true
                }
            } header: {
                Text(L.t("diary.history.header"))
            } footer: {
                Text(L.t("diary.history.footer"))
            }
            Section {
                exportRow(title: L.t("diary.export.fullLog"), hint: L.t("diary.export.fullLogHint"), action: exportDiary)
                exportRow(title: L.t("diary.export.archive"), hint: L.t("diary.export.archiveHint"), action: exportArchive)
                if let exportStatus {
                    Text(exportStatus).foregroundStyle(.secondary)
                }
            } header: {
                Text(L.t("diary.export.header"))
            }
            Section {
                LabeledContent(L.t("diary.sync.folder")) {
                    HStack {
                        Text(folderDisplayPath)
                            .foregroundStyle(viewModel.settings.diaryFolderPath.isEmpty ? .secondary : .primary)
                            .lineLimit(1)
                            .truncationMode(.head)
                        Button(L.t("diary.sync.choose")) { chooseFolder() }
                    }
                }
                Button(L.t("diary.sync.now")) { syncNow() }
                    .disabled(viewModel.settings.diaryFolderPath.isEmpty)
                if let syncStatus {
                    Text(syncStatus).foregroundStyle(.secondary)
                }
            } header: {
                Text(L.t("diary.sync.header"))
            } footer: {
                Text(L.t("diary.sync.footer"))
            }
        }
        .settingsForm()
        .task {
            await refreshHistorySize()
            refreshCount()
        }
        .onChange(of: viewModel.historyRevision) {
            Task { await refreshHistorySize() }
            refreshCount()
        }
        .confirmationDialog(
            L.t("diary.history.eraseConfirm.title"),
            isPresented: $showingEraseConfirmation,
            titleVisibility: .visible
        ) {
            Button(L.t("diary.history.eraseConfirm.button"), role: .destructive) {
                Task {
                    await viewModel.sessionLogger.eraseAll()
                    // Also refreshes this tab, through historyRevision.
                    await MainActor.run { viewModel.onLogChanged() }
                }
            }
        } message: {
            Text(L.t("diary.history.eraseConfirm.message"))
        }
    }

    private func refreshHistorySize() async {
        historySizeBytes = viewModel.sessionLogger.fileSizeBytes()
    }

    private static func formattedSize(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private var folderDisplayPath: String {
        viewModel.settings.diaryFolderPath.isEmpty ? L.t("diary.sync.notSet") : viewModel.settings.diaryFolderPath
    }

    private func refreshCount() {
        pomodoroCount = DiaryExporter.pomodoros(viewModel.sessionLogger.allSessionsSync()).count
    }

    private var diaryText: DiaryText {
        DiaryText(locale: Locale(identifier: L.current), lookup: { key, args in L.t(key, args: args) })
    }

    private func exportDiary() {
        let panel = NSSavePanel()
        let accessory = DiaryFormatAccessory(initialFormat: .markdown)
        panel.accessoryView = accessory.view
        accessory.onChange = { format in
            panel.allowedContentTypes = [UTType(filenameExtension: format.fileExtension) ?? .data]
            panel.nameFieldStringValue = "Pomoppi Diary.\(format.fileExtension)"
        }
        panel.nameFieldStringValue = "Pomoppi Diary.md"
        panel.allowedContentTypes = [UTType(filenameExtension: DiaryFormat.markdown.fileExtension) ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let format = accessory.selectedFormat
        let data = DiaryExporter.export(sessions: viewModel.sessionLogger.allSessionsSync(), format: format, text: diaryText)
        do {
            try data.write(to: url, options: .atomic)
            exportStatus = L.t("diary.export.success", url.lastPathComponent)
        } catch {
            exportStatus = L.t("diary.export.failed")
        }
    }

    // What comes out on the left (with a one-line hint, like the Keys tab's
    // rows), the action on the right.
    private func exportRow(title: String, hint: String, action: @escaping () -> Void) -> some View {
        LabeledContent {
            Button(L.t("diary.export.action"), action: action)
                .disabled(pomodoroCount == 0)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func exportArchive() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Pomoppi Diary Archive.zip"
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let data = DiaryExporter.exportArchive(sessions: viewModel.sessionLogger.allSessionsSync(), text: diaryText)
        do {
            try data.write(to: url, options: .atomic)
            exportStatus = L.t("diary.export.success", url.lastPathComponent)
        } catch {
            exportStatus = L.t("diary.export.failed")
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        viewModel.update { $0.diaryFolderPath = url.path }
        syncStatus = nil
    }

    private func syncNow() {
        let allSessions = viewModel.sessionLogger.allSessionsSync()
        let folderURL = URL(fileURLWithPath: viewModel.settings.diaryFolderPath)
        do {
            let written = try DiaryExporter.syncToFolder(folderURL, sessions: allSessions, text: diaryText)
            if written == 0 {
                syncStatus = L.t("diary.sync.upToDate")
            } else {
                syncStatus = L.t(written == 1 ? "diary.sync.updated.one" : "diary.sync.updated.other", written)
            }
        } catch {
            syncStatus = L.t("diary.sync.failed")
        }
    }
}

// NSSavePanel's accessory view for the Export flow's format picker
// (SPEC.md §8b): a label plus a popup listing DiaryFormat.allCases. The
// popup needs a real NSObject target/action, so this small class holds
// both the view and the selection state, kept alive for the save panel's
// lifetime by its owner (exportDiary()'s local `accessory`).
private final class DiaryFormatAccessory: NSObject {
    let view: NSView
    var onChange: ((DiaryFormat) -> Void)?
    private(set) var selectedFormat: DiaryFormat

    init(initialFormat: DiaryFormat) {
        selectedFormat = initialFormat

        let label = NSTextField(labelWithString: L.t("diary.format.label"))
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        for format in DiaryFormat.allCases {
            popup.addItem(withTitle: L.t("diary.format.\(Self.key(for: format))"))
        }
        popup.selectItem(at: DiaryFormat.allCases.firstIndex(of: initialFormat) ?? 0)

        let stack = NSStackView(views: [label, popup])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 0, bottom: 12, right: 0)
        view = stack

        super.init()

        popup.target = self
        popup.action = #selector(popupChanged(_:))
        self.popup = popup
    }

    private var popup: NSPopUpButton?

    private static func key(for format: DiaryFormat) -> String {
        switch format {
        case .markdown: return "markdown"
        case .text: return "text"
        case .odt: return "odt"
        case .json: return "json"
        case .xlsx: return "xlsx"
        }
    }

    @objc private func popupChanged(_ sender: NSPopUpButton) {
        let format = DiaryFormat.allCases[sender.indexOfSelectedItem]
        selectedFormat = format
        onChange?(format)
    }
}

// MARK: - Keys

private struct KeysTab: View {
    @ObservedObject var viewModel: SettingsViewModel

    var body: some View {
        Form {
            Section {
                ForEach(Shortcuts.actions, id: \.id) { action in
                    ShortcutRow(action: action, viewModel: viewModel)
                }
            } header: {
                Text(L.t("keys.shortcuts.header"))
            } footer: {
                Text(L.t("keys.shortcuts.footer"))
            }
            Section {
                Button(L.t("keys.shortcuts.restoreDefaults")) {
                    viewModel.update { $0.shortcuts = Shortcuts.defaults }
                }
            }
            Section {
                ForEach(widgetKeyBindings) { binding in
                    LabeledContent(L.t(binding.actionKey)) {
                        Text(binding.keys)
                            .font(.body.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text(L.t("keys.widget.header"))
            }
        }
        .settingsForm()
    }
}

private struct WidgetKeyBinding: Identifiable {
    var id: String { keys }
    let keys: String
    // A localization key, not the English text itself — looked up with
    // L.t() at render time in KeysTab's ForEach.
    let actionKey: String
}

private let widgetKeyBindings: [WidgetKeyBinding] = [
    WidgetKeyBinding(keys: "Space / Return", actionKey: "shortcut.startPause.label"),
    WidgetKeyBinding(keys: "S", actionKey: "shortcut.skip.label"),
    WidgetKeyBinding(keys: "R", actionKey: "shortcut.reset.label"),
    WidgetKeyBinding(keys: "O", actionKey: "shortcut.toggleOnTop.label"),
    WidgetKeyBinding(keys: ", or ⌘,", actionKey: "shortcut.openSettings.label"),
    WidgetKeyBinding(keys: "Esc", actionKey: "keys.widget.dismissRing"),
    WidgetKeyBinding(keys: "↑ / ↓", actionKey: "keys.widget.adjustFocusLength"),
]

private struct ShortcutRow: View {
    let action: ShortcutAction
    @ObservedObject var viewModel: SettingsViewModel
    @State private var monitor: Any?

    private var isRecording: Bool { viewModel.recordingShortcutID == action.id }

    // Shortcuts.display's own "Not set" is Core's English; the shell owns the
    // localized one.
    private func shortcutDisplay(_ accel: String) -> String {
        accel.isEmpty ? L.t("keys.notSet") : Shortcuts.display(accel)
    }

    var body: some View {
        LabeledContent {
            Button(action: toggleRecording) {
                Text(isRecording ? L.t("keys.typeShortcut") : shortcutDisplay(viewModel.settings.shortcuts[action.id] ?? ""))
                    .frame(minWidth: 120)
            }
            .buttonStyle(.bordered)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(L.t("shortcut.\(action.id).label"))
                if !action.hint.isEmpty {
                    Text(L.t("shortcut.\(action.id).hint"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        // Another row took over (only one records at a time).
        .onChange(of: isRecording) { if !isRecording { removeMonitor() } }
        .onDisappear(perform: stopRecording)
        // Clicking away or closing the window: without this the hotkeys
        // would stay off with nothing left to end the recording.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stopRecording() }
    }

    private func toggleRecording() {
        if isRecording { stopRecording() } else { startRecording() }
    }

    private func startRecording() {
        viewModel.setRecordingShortcut(action.id)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            defer { stopRecording() }
            // Escape alone cancels without changing the binding.
            if event.keyCode == 53, event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
                return nil
            }
            // Delete or Forward Delete alone turns the shortcut off.
            if [51, 117].contains(event.keyCode), event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
                viewModel.update { $0.shortcuts[action.id] = "" }
                return nil
            }
            if let combo = Self.combo(for: event),
               let shortcuts = Shortcuts.assigning(combo, to: action.id, in: viewModel.settings.shortcuts) {
                viewModel.update { $0.shortcuts = shortcuts }
            }
            return nil // swallow so a captured key never types/beeps elsewhere
        }
    }

    private func stopRecording() {
        removeMonitor()
        if isRecording { viewModel.setRecordingShortcut(nil) }
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private static let functionKeyCodes: [UInt16: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]

    // Builds a raw accelerator string from a captured key event —
    // PomoppiSettings runs every write through Shortcuts.validate(), which
    // normalizes and resolves conflicts, so this only needs to produce
    // something Shortcuts.normalize() can parse, not a fully-canonical form.
    private static func combo(for event: NSEvent) -> String? {
        var mods: [String] = []
        if event.modifierFlags.contains(.command) { mods.append("Command") }
        if event.modifierFlags.contains(.control) { mods.append("Control") }
        if event.modifierFlags.contains(.option) { mods.append("Alt") }
        if event.modifierFlags.contains(.shift) { mods.append("Shift") }
        guard !mods.isEmpty else { return nil } // a bare key would be refused anyway

        if let name = functionKeyCodes[event.keyCode] {
            return (mods + [name]).joined(separator: "+")
        }
        if let special = event.specialKey {
            let name: String?
            switch special {
            case .upArrow: name = "Up"
            case .downArrow: name = "Down"
            case .leftArrow: name = "Left"
            case .rightArrow: name = "Right"
            case .carriageReturn, .enter: name = "Return"
            case .tab: name = "Tab"
            case .delete: name = "Backspace"
            case .deleteForward: name = "Delete"
            case .home: name = "Home"
            case .end: name = "End"
            case .pageUp: name = "PageUp"
            case .pageDown: name = "PageDown"
            default: name = nil
            }
            if let name { return (mods + [name]).joined(separator: "+") }
        }
        // Not charactersIgnoringModifiers: that one still applies Shift, so
        // ⌥⇧, came out as "<" and ⌥⇧1 as "!", neither of which can be bound.
        guard let chars = event.characters(byApplyingModifiers: []), let first = chars.first else { return nil }
        if first == " " { return (mods + ["Space"]).joined(separator: "+") }
        guard let name = GlobalShortcutManager.keyName(character: String(first), keyCode: event.keyCode) else { return nil }
        return (mods + [name]).joined(separator: "+")
    }
}
