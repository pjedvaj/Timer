import SwiftUI
import SwiftData

struct MenuBarLabelView: View {
    @Query(filter: #Predicate<TimeEntry> { $0.endTime == nil }) private var activeEntries: [TimeEntry]

    var body: some View {
        Image(systemName: activeEntries.isEmpty ? "clock" : "clock.badge.checkmark.fill")
    }
}

struct MenuBarTimerView: View {
    @Query(filter: #Predicate<TimeEntry> { $0.endTime == nil }) private var activeEntries: [TimeEntry]
    @Query private var allTasks: [WorkTask]
    @Environment(\.modelContext) private var modelContext

    var recentActiveTasks: [WorkTask] {
        let activeProjectTasks = allTasks.filter { task in
            guard let project = task.project else { return false }
            let clientArchived = project.client?.isArchived ?? false
            return !project.isArchived && !clientArchived
        }

        return activeProjectTasks.sorted { t1, t2 in
            let d1 = t1.entries.map(\.startTime).max() ?? .distantPast
            let d2 = t2.entries.map(\.startTime).max() ?? .distantPast
            if d1 != d2 { return d1 > d2 }
            return t1.name.localizedCompare(t2.name) == .orderedAscending
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let active = activeEntries.first {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Aktivno: \(active.task?.project?.name ?? "Projekt")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(active.task?.name ?? "Zadatak")
                        .font(.headline)
                }
                
                LiveTimerText(startTime: active.startTime)
                
                Button("Zaustavi timer") {
                    active.endTime = Date()
                    try? modelContext.save()
                    NotificationManager.shared.scheduleInactivityReminder(afterMinutes: 45.0)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            } else {
                Text("Nedavni zadaci")
                    .font(.headline)
                if recentActiveTasks.isEmpty {
                    Text("Nema aktivnih zadataka. Dodaj ih u glavnom prozoru.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(recentActiveTasks.prefix(6)) { task in
                        Button {
                            let entry = TimeEntry(startTime: Date())
                            entry.task = task
                            modelContext.insert(entry)
                            try? modelContext.save()
                            NotificationManager.shared.scheduleRunningTimerReminder(
                                taskName: task.name,
                                projectName: task.project?.name ?? "Projekt",
                                afterHours: 2.0
                            )
                        } label: {
                            HStack {
                                Text("▶ \(task.project?.name ?? "") – \(task.name)")
                                    .lineLimit(1)
                                Spacer()
                                if let currency = task.project?.currency {
                                    Text("\(task.effectiveHourlyRate, specifier: "%.0f") \(currency)/h")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding()
        .frame(width: 290)
    }
}

