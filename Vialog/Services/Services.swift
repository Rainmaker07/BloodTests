import LocalAuthentication
import Observation
import SwiftUI
import UIKit
import UserNotifications

@MainActor
@Observable
final class AppLock {
    static let settingKey = "lockEnabled"
    private(set) var isLocked = UserDefaults.standard.bool(forKey: AppLock.settingKey)
    /// Results are not even loaded into a view before the first unlock.
    private(set) var hasUnlocked = !UserDefaults.standard.bool(forKey: AppLock.settingKey)
    @ObservationIgnored private var isAsking = false
    @ObservationIgnored private var shouldAsk = true
    @ObservationIgnored private var cover: UIWindow?

    func didEnterBackground() {
        if UserDefaults.standard.bool(forKey: Self.settingKey) { isLocked = true }
        shouldAsk = true
        showCover()
    }

    func didBecomeActive() {
        guard isLocked else { return hideCover() }
        showCover()
        // Asks once each time the app is opened. After a cancel, the Unlock button asks again.
        guard shouldAsk else { return }
        shouldAsk = false
        Task { await unlock() }
    }

    func unlock() async {
        guard isLocked, !isAsking else { return }
        isAsking = true
        defer { isAsking = false }
        guard await Self.authenticate(tr("Unlock your blood test results")) else { return }
        isLocked = false
        hasUnlocked = true
        hideCover()
    }

    /// A window of its own, so it also covers open sheets and a half-typed test survives locking.
    private func showCover() {
        guard cover == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        scene.windows.forEach { $0.endEditing(true) }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: LockedView().environment(self).tint(.brand))
        window.isHidden = false
        cover = window
    }

    private func hideCover() {
        cover?.isHidden = true
        cover = nil
    }

    static func authenticate(_ reason: String) async -> Bool {
        (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

enum Reminders {
    static func schedule(_ reminder: Reminder) async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return false }
        let content = UNMutableNotificationContent()
        // Kept vague on purpose: this shows on the lock screen.
        content.title = "Vialog"
        content.body = tr("You have a reminder. Open the app to see it.")
        content.sound = .default
        let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: reminder.id.uuidString, content: content, trigger: trigger))
            return true
        } catch {
            return false
        }
    }

    static func cancel(_ reminders: [Reminder]) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: reminders.map(\.id.uuidString))
    }

    static func allow() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true
    }

    /// Makes the daily notifications match what is still taken. One for each time of day, so several do not ring together.
    static func syncDaily(_ intakes: [Intake]) async {
        let center = UNUserNotificationCenter.current(), prefix = "daily-"
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        for minutes in Set(intakes.filter { $0.isActive(on: .now) }.compactMap(\.remindAt)) {
            let content = UNMutableNotificationContent()
            content.title = "Vialog"
            content.body = tr("Time for your daily check. Open the app to see it.")
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: minutes / 60, minute: minutes % 60), repeats: true)
            try? await center.add(UNNotificationRequest(identifier: "\(prefix)\(minutes)", content: content, trigger: trigger))
        }
    }

    /// After a restore the pending notifications no longer match the data.
    static func rescheduleAll(_ reminders: [Reminder]) async {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        for reminder in reminders where reminder.date > .now { _ = await schedule(reminder) }
    }
}

struct ReportRow {
    var name: String
    var value: String
    var range: String
    var status: RangeStatus
}

enum ReportPDF {
    static func make(profile: Profile, test: BloodTest, rows: [ReportRow]) throws -> URL {
        try PDFWriter.write(named: tr("Blood test \(test.date.formatted(.iso8601.year().month().day()))")) { pdf in
            pdf.text(tr("Blood test results"), size: 22, bold: true, gap: 6)
            pdf.text(tr("\(profile.name), born \(profile.birthDate.formatted(date: .abbreviated, time: .omitted)), \(profile.sex.label.lowercasedFirst)"))
            let details = [test.date.formatted(date: .long, time: .omitted), test.location, test.fasting ? tr("fasting") : nil]
            pdf.text(details.compactMap { $0 }.joined(separator: ", "), gap: 14)
            pdf.table(columns: [(48, 185), (240, 105), (350, 130), (485, 70)], titles: [tr("Marker"), tr("Result"), tr("Range"), tr("Status")],
                      rows: rows.map { ([$0.name, $0.value, $0.range, $0.status.label], $0.status.isOutside) })
            pdf.space(12)
            pdf.text(tr("Entered by hand or scanned in Vialog. Check against the original lab report."), size: 9, color: .darkGray)
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
