#if os(iOS) || os(macOS)
import SwiftUI
import UserNotifications

/// The three Public Domain Day reminders (docs/PUBLIC-DOMAIN-DAY-COPY.md, the A
/// wording, owner 2026-12-16). Scheduled on this device when the viewer asks and
/// never otherwise: nothing is sent to a server, and there is no fourth.
/// Android's twin is `PublicDomainReminders.kt`; `tools/test_public_domain_day.py`
/// holds both to the document.
@MainActor @Observable
final class PublicDomainReminders: NSObject {
    static let shared = PublicDomainReminders()

    struct Reminder: Sendable {
        let id: String, year: Int, month: Int, day: Int, hour: Int
        let title: String, body: String
        var when: DateComponents { DateComponents(year: year, month: month, day: day, hour: hour) }
        func isAhead(_ now: Date) -> Bool { (Calendar.current.date(from: when) ?? .distantPast) > now }
    }

    nonisolated static let all = [
        Reminder(id: "pdday-2027-eve", year: 2026, month: 12, day: 30, hour: 10,
                 title: "Two days to Public Domain Day",
                 body: "On January 1st, films from 1931 belong to everyone. Frankenstein and Dracula are just two of them."),
        Reminder(id: "pdday-2027-day", year: 2027, month: 1, day: 1, hour: 10,
                 title: "Happy Public Domain Day!",
                 body: "Frankenstein, Dracula and more films from 1931 are yours as of today. Which one will you watch first?"),
        Reminder(id: "pdday-2027-after", year: 2027, month: 1, day: 6, hour: 18,
                 title: "Have you met the class of 1931?",
                 body: "Seriously, when was the last time you watched a movie that was 95 years old? Tonight would be a great night for it."),
    ]

    enum State { case off, on, refused }
    private(set) var state = State.off
    /// Set by the app: a tapped reminder opens the page.
    var open: () -> Void = {}

    /// Offered until the day itself.
    nonisolated static func isOffered(now: Date = Date()) -> Bool { all[1].isAhead(now) }

    nonisolated static func promise(now: Date = Date()) -> String {
        all[0].isAhead(now) ? "Three reminders: December 30, January 1 and January 6. That's it!"
                            : "Two reminders: January 1 and January 6. That's it!"
    }

    /// Before launch finishes, or the tap that launched the app is lost.
    func start(open: @escaping () -> Void) {
        self.open = open
        UNUserNotificationCenter.current().delegate = self
    }

    func refresh() async {
        let center = UNUserNotificationCenter.current()
        let ids = Set(Self.all.map(\.id))
        let waiting = await center.pendingNotificationRequests().contains { ids.contains($0.identifier) }
        let allowed = await center.notificationSettings().authorizationStatus != .denied
        if waiting { state = allowed ? .on : .refused } else if state != .refused || allowed { state = .off }
    }

    func turnOn() async {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else {
            state = .refused
            return
        }
        let now = Date()
        for r in Self.all where r.isAhead(now) {
            await add(r, UNCalendarNotificationTrigger(dateMatching: r.when, repeats: false))
        }
        #if DEBUG
        // Harness door: AW_REMIND_NOW=<seconds> brings the first one, to tap it.
        if let s = ProcessInfo.processInfo.environment["AW_REMIND_NOW"].flatMap(TimeInterval.init) {
            await add(Self.all[0], UNTimeIntervalNotificationTrigger(timeInterval: s, repeats: false))
        }
        #endif
        await refresh()
    }

    func turnOff() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: Self.all.map(\.id))
        state = .off
    }

    private func add(_ r: Reminder, _ trigger: UNNotificationTrigger) async {
        let content = UNMutableNotificationContent()
        content.title = r.title
        content.body = r.body
        content.sound = .default
        try? await UNUserNotificationCenter.current()
            .add(UNNotificationRequest(identifier: r.id, content: content, trigger: trigger))
    }
}

extension PublicDomainReminders: UNUserNotificationCenterDelegate {
    // The completion-handler forms, finished on the main thread. As `async` these
    // returned on a background one, UIKit asserted, and the app crashed on the
    // tap (iPhone 12, 2026-12-16, AuditUITests.test_52).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        nonisolated(unsafe) let done = done
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.open() }
            done()
        }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        nonisolated(unsafe) let done = done
        DispatchQueue.main.async { done([.banner, .sound]) }
    }
}

/// The next class, and the button, on the Public Domain Day page until January 1.
struct PublicDomainReminderCard: View {
    @State private var reminders = PublicDomainReminders.shared
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if PublicDomainReminders.isOffered() {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "January 1, 2027").font(.headline)
                    Text(verbatim: "Films from 1931").font(.subheadline).foregroundStyle(.secondary)
                }
                switch reminders.state {
                case .off:
                    Button("Remind Me") { Task { await reminders.turnOn() } }
                        .primaryButton()
                    Text(PublicDomainReminders.promise()).font(.footnote).foregroundStyle(.secondary)
                case .on:
                    Text("You're all set. See you on January 1st!").font(.subheadline)
                    Button("Turn Off") { reminders.turnOff() }.secondaryButton()
                case .refused:
                    Text("Notifications are off for Archive Watch.").font(.subheadline)
                    Button("Open Settings") { if let settings { openURL(settings) } }.secondaryButton()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
            .task(id: scenePhase) { await reminders.refresh() }
        }
    }

    private var settings: URL? {
        #if os(iOS)
        URL(string: UIApplication.openNotificationSettingsURLString)
        #else
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
        #endif
    }
}
#endif
