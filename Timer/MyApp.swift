import SwiftUI
import SwiftData

@main
struct MojTymeApp: App {
    var sharedModelContainer: ModelContainer = {
        let schema = Schema([Client.self, Project.self, WorkTask.self, TimeEntry.self])
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            fatalError("Greška pri učitavanju baze: \(error)")
        }
    }()

    init() {
        NotificationManager.shared.setup(container: sharedModelContainer)
        BackupManager.performWeeklyBackupIfNeeded(context: sharedModelContainer.mainContext)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(sharedModelContainer)

        MenuBarExtra {
            MenuBarTimerView()
                .modelContainer(sharedModelContainer)
        } label: {
            MenuBarLabelView()
                .modelContainer(sharedModelContainer)
        }
        .menuBarExtraStyle(.window)
    }
}

