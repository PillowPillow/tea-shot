import SwiftUI

/// The Settings window: a sidebar of panes, each a scrolling form.
final class SettingsWindowController: NSWindowController {
    enum Tab: Int, CaseIterable, Identifiable {
        case general, automation, about

        var id: Self { self }

        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .automation: "bolt.badge.automatic"
            case .about: "info.circle"
            }
        }

        func title(in localization: Localization) -> String {
            switch self {
            case .general: localization("General")
            case .automation: localization("Automation")
            case .about: localization("About")
            }
        }
    }

    private let launchAtLogin: LaunchAtLogin
    private let navigation = SettingsNavigation()

    init(model: AppModel) {
        launchAtLogin = model.launchAtLogin
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model, navigation: navigation)))
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.setContentSize(NSSize(width: 720, height: 560))
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func present(_ tab: Tab? = nil) {
        if let tab { navigation.tab = tab }
        launchAtLogin.refresh()
        NSApp.activate()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}

@Observable
final class SettingsNavigation {
    var tab = SettingsWindowController.Tab.general
}

private struct SettingsView: View {
    let model: AppModel
    @Bindable var navigation: SettingsNavigation

    var body: some View {
        let localization = model.localization
        NavigationSplitView {
            List(SettingsWindowController.Tab.allCases, selection: Binding($navigation.tab)) { tab in
                VStack(spacing: 4) {
                    Image(systemName: tab.symbol)
                        .font(.system(size: 24))
                        .frame(height: 30)
                    Text(tab.title(in: localization))
                        .font(.callout)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .navigationSplitViewColumnWidth(120)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch navigation.tab {
                case .general: GeneralSettings(settings: model.settings, launchAtLogin: model.launchAtLogin)
                case .automation: AutomationSettings(model: model)
                case .about: AboutView(settings: model.settings)
                }
            }
            .navigationTitle(navigation.tab.title(in: localization))
        }
        .environment(\.locale, localization.locale)
    }
}

private struct GeneralSettings: View {
    @Bindable var settings: AppSettings
    let launchAtLogin: LaunchAtLogin

    private static let reminderLeads: [Duration] = [60, 5 * 60, 10 * 60].map(Duration.seconds)

    var body: some View {
        let localization = Localization(settings.language)
        Form {
            Section(localization("Startup")) {
                Toggle(
                    localization("Launch at login"),
                    isOn: Binding(
                        get: { launchAtLogin.isEnabled },
                        set: { launchAtLogin.setEnabled($0) }
                    )
                )
                .smallScroller()
                Picker(selection: $settings.defaultDuration) {
                    Text(localization("No Limit")).tag(Duration?.none)
                    ForEach(SleepGuard.presets, id: \.self) { preset in
                        Text(RemainingFormat.preset(preset, in: localization)).tag(Duration?.some(preset))
                    }
                } label: {
                    Text(localization("⌘E duration"))
                    Text(localization("What the shortcut and the main menu action start"))
                }
            }

            Section(localization("Menu bar")) {
                Toggle(localization("Show the remaining time next to the icon"), isOn: $settings.showRemainingTime)
            }

            Section(localization("While TeaShot is active")) {
                Toggle(isOn: $settings.keepDisplayAwake) {
                    Text(localization("Keep the display on"))
                    Text(verbatim: "caffeinate -d")
                }
                Toggle(isOn: $settings.keepDiskAwake) {
                    Text(localization("Keep the disk awake"))
                    Text(verbatim: "caffeinate -m")
                }
                Toggle(isOn: $settings.preventSystemSleep) {
                    Text(localization("Block system sleep on AC power"))
                    Text(localization("caffeinate -s · ignored by macOS on battery"))
                }
            }

            Section(localization("Timer end")) {
                Picker(localization("Notify before the end"), selection: $settings.reminderLead) {
                    Text(localization("Never")).tag(Duration.zero)
                    ForEach(Self.reminderLeads, id: \.self) { lead in
                        Text(localization("\(RemainingFormat.spoken(lead, in: localization)) before"))
                            .accessibilityLabel(localization("\(RemainingFormat.accessible(lead, in: localization)) before"))
                            .tag(lead)
                    }
                }
                Toggle(
                    localization("Offer “\(localization("Extend by 30 min"))” in the notification"),
                    isOn: $settings.offerExtendInReminder
                )
                .disabled(settings.reminderLead == .zero)
            }

            Section {
                Picker(localization("Language"), selection: $settings.language) {
                    ForEach(AppLanguage.allCases, id: \.self) { language in
                        Text(language.nativeName ?? localization("System language")).tag(language)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .environment(\.locale, localization.locale)
    }
}

struct AboutView: View {
    /// People who contributed to TeaShot besides its author, shown under the copyright.
    static let contributors = "Vincent Falduto"

    let settings: AppSettings

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    private var copyright: String? {
        Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String
    }

    var body: some View {
        let localization = Localization(settings.language)
        VStack(spacing: 10) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
            Text(verbatim: "TeaShot")
                .font(.title2.weight(.semibold))
            Text(localization("Version \(version)"))
                .foregroundStyle(.secondary)
            Text(localization("Keeps your Mac awake while your agents work."))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            if let copyright {
                Text(copyright)
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
            Text(localization("With contributions by \(AboutView.contributors)"))
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
