import SwiftUI

/// The Automation tab: the listening switch, the live leases, and how to connect an app.
struct AutomationSettings: View {
    let model: AppModel
    var cli = Bundle.main.url(forResource: "teashot", withExtension: nil)?.path ?? "teashot"

    private static let visibleHolds = 4
    private static let holdRowHeight: CGFloat = 44

    @State private var guide = AutomationGuide.claudeCode

    var body: some View {
        @Bindable var settings = model.settings
        let localization = model.localization
        Form {
            Section {
                Text(
                    localization(
                        "Let scripts and AI agents keep the Mac awake while they work. Each request is a lease: it lasts a few minutes, the app renews it, and it ends by itself if the app stops or crashes."
                    )
                )
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .smallScroller()
            }

            Section {
                Toggle(isOn: $settings.listensForLeases) {
                    Text(localization("Automatic listening"))
                    Text(localization("While it is off, requests to keep the Mac awake are refused."))
                }
                if !model.refusals.isEmpty {
                    Label(refusalText(localization), systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }

            Section(localization("Apps")) {
                let apps = senderApps
                if apps.isEmpty {
                    Text(localization("No app has asked yet"))
                        .foregroundStyle(.secondary)
                }
                ForEach(apps, id: \.id) { app in
                    SenderRow(id: app.id, name: app.name, isAllowed: app.isAllowed, localization: localization) { allowed in
                        model.decide(app: app.id, name: app.name, allowed: allowed)
                    } forget: {
                        model.forget(app: app.id)
                    }
                }
                Text(localization("An app asks once before it can keep the Mac awake. Browsers are always refused."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section(localization("Active holds")) {
                let leases = liveLeases
                if leases.isEmpty {
                    Text(localization("No app keeps the Mac awake"))
                        .foregroundStyle(.secondary)
                }
                if let refused = model.refusedAtCap, model.leases.expiries.count >= Leases.maxCount {
                    Label(
                        localization("Refused, \(Leases.maxCount) holds are already active: \(refused.app)"),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(.orange)
                }
                if !leases.isEmpty, !model.sleepGuard.isHeldByLeases, let failure = model.sleepGuard.failure {
                    Label(
                        localization("These holds do not keep the Mac awake: \(failure.message(in: localization))"),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(.orange)
                }
                if leases.count > Self.visibleHolds {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(leases.enumerated()), id: \.element.id) { index, lease in
                                if index > 0 { Divider() }
                                leaseRow(lease, localization)
                                    .frame(minHeight: Self.holdRowHeight)
                            }
                        }
                        .smallScroller()
                    }
                    .frame(height: Self.holdRowHeight * (CGFloat(Self.visibleHolds) + 0.5))
                    Text(localization("\(leases.count) holds"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(leases, id: \.id) { lease in
                        leaseRow(lease, localization)
                    }
                }
                if let last = model.lastRequest {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(localization("Last request: \(last.app), \(Self.relative(last.date, to: context.date, in: localization))"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section(localization("Connect an app")) {
                Picker(localization("Client"), selection: $guide) {
                    ForEach(AutomationGuide.allCases) { guide in
                        Text(guide.title(in: localization)).tag(guide)
                    }
                }
                // A segmented control cannot shrink below its labels, which widens the whole form.
                .pickerStyle(.menu)
                Text(guide.instructions(in: localization))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    Text(verbatim: guide.snippet)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .smallScroller()
                }
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity)
                .frame(height: 170)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                HStack {
                    Spacer()
                    Button(localization("Copy"), systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(guide.snippet, forType: .string)
                    }
                }
                if guide != .otherApp {
                    Text(localization("If teashot is not found, use its full path: \(cli)"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .formStyle(.grouped)
        .environment(\.locale, localization.locale)
    }

    private var liveLeases: [(id: String, expiry: Date)] {
        let now = Date.now
        return model.leases.expiries
            .filter { $0.value > now }
            .map { (id: $0.key, expiry: $0.value) }
            .sorted { $0.id < $1.id }
    }

    private var senderApps: [(id: String, name: String, isAllowed: Bool?)] {
        let decided = model.settings.appDecisions.map { (id: $0.key, name: $0.value.name, isAllowed: Optional($0.value.isAllowed)) }
        let pending = model.pendingApprovals.map { (id: $0.key, name: $0.value, isAllowed: Bool?.none) }
        return (decided + pending).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func refusalText(_ localization: Localization) -> String {
        localization("Refused while listening is off: \(AutomationGuide.refusalSummary(model.refusals))")
    }

    private func leaseRow(_ lease: (id: String, expiry: Date), _ localization: Localization) -> some View {
        LeaseRow(id: lease.id, expiry: lease.expiry, localization: localization) {
            model.leases.dismiss(lease.id)
        }
    }

    private static func relative(_ date: Date, to now: Date, in localization: Localization) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = localization.locale
        formatter.unitsStyle = .short
        formatter.dateTimeStyle = .named
        return formatter.localizedString(for: min(date, now), relativeTo: now)
    }
}

private struct LeaseRow: View {
    let id: String
    let expiry: Date
    let localization: Localization
    let release: () -> Void

    var body: some View {
        let app = Leases.app(of: id)
        HStack(spacing: 10) {
            Text(verbatim: app)
                .fontWeight(.medium)
            Text(verbatim: id)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = RemainingFormat.spoken(.seconds(max(0, expiry.timeIntervalSince(context.date))), in: localization)
                Text(localization("ends in \(left)"))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            let spokenID = "\(app) \(id.suffix(4))"
            Button(localization("Release"), action: release)
                .accessibilityLabel(localization("Release \(spokenID)"))
        }
    }
}

private struct SenderRow: View {
    let id: String
    let name: String
    let isAllowed: Bool?
    let localization: Localization
    let decide: (Bool) -> Void
    let forget: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(verbatim: name)
                .fontWeight(.medium)
            Text(verbatim: id)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Menu {
                Button(localization("Allow")) { decide(true) }
                Button(localization("Don't Allow")) { decide(false) }
                Divider()
                Button(localization("Forget"), action: forget)
            } label: {
                Text(verbatim: state)
            }
            .fixedSize()
            .accessibilityLabel(localization("Decision for \(name)"))
            .accessibilityValue(state)
        }
    }

    private var state: String {
        switch isAllowed {
        case true?: localization("Allowed")
        case false?: localization("Not allowed")
        case nil: localization("Asking")
        }
    }
}
