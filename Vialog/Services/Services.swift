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
        guard await Self.authenticate("Unlock your blood test results") else { return }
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
        content.body = "You have a reminder. Open the app to see it."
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
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let margin: CGFloat = 48
        let columns: [CGFloat] = [margin, 240, 350, 485]
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            var y: CGFloat = 0
            func draw(_ text: String, x: CGFloat, width: CGFloat, size: CGFloat = 10.5, bold: Bool = false) {
                let style = NSMutableParagraphStyle()
                style.lineBreakMode = .byTruncatingTail
                (text as NSString).draw(in: CGRect(x: x, y: y, width: width, height: size * 1.4), withAttributes: [
                    .font: UIFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular),
                    .foregroundColor: UIColor.black, .paragraphStyle: style
                ])
            }
            func header() {
                for (x, title) in zip(columns, ["Marker", "Result", "Range", "Status"]) { draw(title, x: x, width: 110, bold: true) }
                y += 20
            }
            context.beginPage()
            y = margin
            draw("Blood test results", x: margin, width: 500, size: 22, bold: true)
            y += 34
            let born = profile.birthDate.formatted(date: .abbreviated, time: .omitted)
            draw("\(profile.name), born \(born), \(profile.sex.label.lowercased())", x: margin, width: 500)
            y += 16
            let details = [test.date.formatted(date: .long, time: .omitted), test.country.label, test.fasting ? "fasting" : nil]
            draw(details.compactMap { $0 }.joined(separator: ", "), x: margin, width: 500)
            y += 30
            header()
            for row in rows {
                if y > page.height - margin - 40 {
                    context.beginPage()
                    y = margin
                    header()
                }
                let bold = row.status.isOutside
                draw(row.name, x: columns[0], width: 185, bold: bold)
                draw(row.value, x: columns[1], width: 105, bold: bold)
                draw(row.range, x: columns[2], width: 130)
                draw(row.status.label, x: columns[3], width: 70, bold: bold)
                y += 17
            }
            y = page.height - margin
            draw("Entered by hand or scanned in Vialog. Check against the original lab report.", x: margin, width: 500, size: 9)
        }
        let day = test.date.formatted(.iso8601.year().month().day())
        let url = URL.temporaryDirectory.appending(path: "Blood test \(day).pdf")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
