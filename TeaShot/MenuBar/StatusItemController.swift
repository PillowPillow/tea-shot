import AppKit
import Observation

/// Owns the menu bar item and its menu; NSStatusItem lets VoiceOver read the full state from the button's label.
final class StatusItemController: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private lazy var settingsWindow = SettingsWindowController(model: model)

    init(model: AppModel) {
        self.model = model
        super.init()
        model.onShowAutomation = { [weak self] in self?.settingsWindow.present(.automation) }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.imagePosition = .imageLeading
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        renderButton()
    }

    private func renderButton() {
        withObservationTracking {
            updateButton()
        } onChange: { [weak self] in
            Task { @MainActor in self?.renderButton() }
        }
    }

    private func updateButton() {
        guard let button = statusItem.button else { return }
        let listening = model.settings.listensForLeases
        button.image = CupGlyph.image(level: CupGlyph.level(for: model.sleepGuard.progress), listening: listening)
        button.title = timeText.map { " \($0)" } ?? ""
        let listeningText = listening ? ", \(model.localization("automatic listening on"))" : ""
        button.setAccessibilityLabel("TeaShot, \(model.status.spoken)\(listeningText)")
    }

    private var timeText: String? {
        guard model.settings.showRemainingTime, model.isTimed, let remaining = model.sleepGuard.remaining else { return nil }
        return RemainingFormat.compact(remaining)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let sleepGuard = model.sleepGuard
        let status = model.status
        let localization = model.localization

        menu.addItem(.sectionHeader(title: "TeaShot"))
        let statusLine = NSMenuItem(title: status.title, action: nil, keyEquivalent: "")
        if #available(macOS 14.4, *) { statusLine.subtitle = status.subtitle }
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        if let failure = sleepGuard.failure {
            let failureLine = NSMenuItem(title: failure.message(in: localization), action: nil, keyEquivalent: "")
            failureLine.isEnabled = false
            menu.addItem(failureLine)
        }

        menu.addItem(.separator())

        let listening = actionItem(localization("Automatic Listening"), key: "l") { [model] in
            model.settings.listensForLeases.toggle()
        }
        listening.state = model.settings.listensForLeases ? .on : .off
        menu.addItem(listening)
        let holders = sleepGuard.isHeldByLeases ? model.leases.holders : []
        if !holders.isEmpty {
            menu.addItem(.sectionHeader(title: localization("Kept Awake By")))
            for holder in holders {
                let title = holder.count > 1 ? "\(holder.app) (\(holder.count))" : holder.app
                let row = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                row.isEnabled = false
                menu.addItem(row)
            }
        }

        menu.addItem(.separator())

        if model.isTimed {
            menu.addItem(actionItem(localization("Extend by 30 min"), symbol: "plus", key: "+") { [model] in model.extend() })
        }
        if sleepGuard.isActive {
            menu.addItem(actionItem(localization("Stop"), symbol: "stop", key: "e") { [model] in model.toggle() })
        } else {
            menu.addItem(actionItem(localization("Keep Awake"), symbol: "cup.and.saucer", key: "e") { [model] in model.toggle() })
        }
        menu.addItem(durationMenu(localization))

        menu.addItem(.separator())

        menu.addItem(actionItem(localization("Settings…"), symbol: "gearshape", key: ",") { [weak self] in self?.settingsWindow.present() })
        menu.addItem(actionItem(localization("Quit TeaShot"), symbol: "power", key: "q") { NSApp.terminate(nil) })
    }

    private func durationMenu(_ localization: Localization) -> NSMenuItem {
        let title: String
        if model.isTimed {
            title = localization("Change Duration")
        } else {
            title = model.sleepGuard.isActive ? localization("Limit Duration") : localization("Keep Awake For")
        }
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        parent.image = NSImage(systemSymbolName: "timer", accessibilityDescription: nil)

        let submenu = NSMenu()
        for preset in SleepGuard.presets {
            let item = actionItem(RemainingFormat.preset(preset, in: localization)) { [model] in model.start(preset) }
            item.state = model.isTimed && model.chosenPreset == preset ? .on : .off
            submenu.addItem(item)
        }
        submenu.addItem(.separator())
        let unlimited = actionItem(localization("No Limit")) { [model] in model.start(nil) }
        unlimited.state = model.sleepGuard.isActive && !model.isTimed ? .on : .off
        submenu.addItem(unlimited)

        parent.submenu = submenu
        return parent
    }
}

private final class MenuAction: NSObject {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func fire() {
        handler()
    }
}

private func actionItem(_ title: String, symbol: String? = nil, key: String = "", handler: @escaping () -> Void) -> NSMenuItem {
    let action = MenuAction(handler)
    let item = NSMenuItem(title: title, action: #selector(MenuAction.fire), keyEquivalent: key)
    item.target = action
    // A menu item holds its target weakly; representedObject keeps the action alive.
    item.representedObject = action
    item.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
    return item
}
