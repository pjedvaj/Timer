import Foundation
import UserNotifications
import SwiftData

@MainActor
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()
    
    var modelContainer: ModelContainer?
    
    private let runningTimerNotificationID = "mojtyme.running.reminder"
    private let inactivityNotificationID = "mojtyme.inactivity.reminder"
    private let categoryID = "TIMER_ACTIONS"
    private let stopActionID = "STOP_TIMER_ACTION"
    private let snoozeActionID = "SNOOZE_TIMER_ACTION"

    private override init() {
        super.init()
    }

    func setup(container: ModelContainer) {
        self.modelContainer = container
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let stopAction = UNNotificationAction(
            identifier: stopActionID,
            title: "Zaustavi timer",
            options: [.destructive]
        )
        let snoozeAction = UNNotificationAction(
            identifier: snoozeActionID,
            title: "Podsjeti za 30 min",
            options: []
        )

        let category = UNNotificationCategory(
            identifier: categoryID,
            actions: [stopAction, snoozeAction],
            intentIdentifiers: [],
            options: []
        )

        center.setNotificationCategories([category])
        requestPermission()
    }

    func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            if let error {
                print("Greška kod dozvole za obavijesti: \(error)")
            }
        }
    }

    // 1. Poziva se kad se pokrene timer (podsjeća ako zaboraviš zaustaviti)
    func scheduleRunningTimerReminder(taskName: String, projectName: String, afterHours: Double = 2.0) {
        cancelAllReminders()

        let content = UNMutableNotificationContent()
        content.title = "Timer i dalje radi"
        content.body = "Zadatak \"\(taskName)\" (\(projectName)) aktivan je već \(Int(afterHours)) h."
        content.sound = .default
        content.categoryIdentifier = categoryID

        let seconds = max(60, afterHours * 3600)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)

        let request = UNNotificationRequest(
            identifier: runningTimerNotificationID,
            content: content,
            trigger: trigger
        )
        UNUserNotificationCenter.current().add(request)
    }

    // 2. Poziva se kad se zaustavi timer (podsjeća ako dugo ne pokreneš novi tijekom radnog dana)
    func scheduleInactivityReminder(afterMinutes: Double = 45.0) {
        cancelAllReminders()

        let calendar = Calendar.current
        let now = Date()
        let weekday = calendar.component(.weekday, from: now) // 1 = Nedjelja, 7 = Subota
        let hour = calendar.component(.hour, from: now)

        // Zakazujemo samo radnim danom (Pon–Pet) između 08:00 i 17:00
        guard (2...6).contains(weekday), (8..<17).contains(hour) else { return }

        let content = UNMutableNotificationContent()
        content.title = "Nijedan timer nije aktivan"
        content.body = "Prošlo je \(Int(afterMinutes)) min bez mjerenja vremena. Radiš li na nekom zadatku?"
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: afterMinutes * 60, repeats: false)
        let request = UNNotificationRequest(
            identifier: inactivityNotificationID,
            content: content,
            trigger: trigger
        )
        UNUserNotificationCenter.current().add(request)
    }

    func cancelAllReminders() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [runningTimerNotificationID, inactivityNotificationID])
        center.removeDeliveredNotifications(withIdentifiers: [runningTimerNotificationID, inactivityNotificationID])
    }

    // Omogućuje prikaz obavijesti čak i dok je prozor aplikacije u fokusu
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    // Reakcija na klik gumba unutar same macOS obavijesti
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let actionID = response.actionIdentifier
        Task { @MainActor in
            if actionID == self.stopActionID {
                self.stopActiveTimerFromNotification()
            } else if actionID == self.snoozeActionID {
                self.snoozeRunningReminder()
            }
            completionHandler()
        }
    }

    private func stopActiveTimerFromNotification() {
        guard let container = modelContainer else { return }
        let context = container.mainContext
        let descriptor = FetchDescriptor<TimeEntry>(predicate: #Predicate { $0.endTime == nil })

        if let activeEntries = try? context.fetch(descriptor), !activeEntries.isEmpty {
            for entry in activeEntries {
                entry.endTime = Date()
            }
            try? context.save()
            scheduleInactivityReminder()
        }
    }

    private func snoozeRunningReminder() {
        let content = UNMutableNotificationContent()
        content.title = "Podsjetnik: Timer i dalje radi"
        content.body = "Prošlo je dodatnih 30 minuta."
        content.sound = .default
        content.categoryIdentifier = categoryID

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 30 * 60, repeats: false)
        let request = UNNotificationRequest(identifier: runningTimerNotificationID, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }
}
