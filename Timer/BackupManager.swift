import SwiftUI
import SwiftData
import AppKit
import UniformTypeIdentifiers

// Strukture za JSON serijalizaciju
struct BackupPayload: Codable {
    let exportDate: Date
    let clients: [BackupClient]
    let unassignedProjects: [BackupProject]
}

struct BackupClient: Codable {
    let name: String
    let colorHex: String
    let isArchived: Bool?
    let projects: [BackupProject]
}

struct BackupProject: Codable {
    let name: String
    let hourlyRate: Double
    let currency: String
    let colorHex: String
    let isArchived: Bool
    let tasks: [BackupTask]
}

struct BackupTask: Codable {
    let name: String
    let hourlyRate: Double?
    let entries: [BackupEntry]
}

struct BackupEntry: Codable {
    let startTime: Date
    let endTime: Date?
    let note: String
    let isBilled: Bool
}

@MainActor
struct BackupManager {
    private static let lastAutoBackupKey = "MojTyme.lastAutoBackupDate"

    // Generiranje JSON podataka iz trenutnog stanja
    private static func buildBackupData(clients: [Client], projects: [Project]) -> Data? {
        let backupClients = clients.map { client in
            let clientProjects = projects.filter { $0.client == client }.map { mapProject($0) }
            return BackupClient(
                name: client.name,
                colorHex: client.colorHex,
                isArchived: client.isArchived,
                projects: clientProjects
            )
        }

        let unassigned = projects.filter { $0.client == nil }.map { mapProject($0) }
        let payload = BackupPayload(exportDate: Date(), clients: backupClients, unassignedProjects: unassigned)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        return try? encoder.encode(payload)
    }

    // Ručni izvoz putem NSSavePanel-a
    static func exportBackup(clients: [Client], projects: [Project]) {
        guard let data = buildBackupData(clients: clients, projects: projects) else { return }

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let dateStr = dateFormatter.string(from: Date())

        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.json]
        savePanel.canCreateDirectories = true
        savePanel.nameFieldStringValue = "MojTyme_Backup_\(dateStr).json"

        savePanel.begin { response in
            guard response == .OK, let url = savePanel.url else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    // Automatski tjedni backup u Application Support
    static func performWeeklyBackupIfNeeded(context: ModelContext) {
        let now = Date()
        if let lastBackup = UserDefaults.standard.object(forKey: lastAutoBackupKey) as? Date {
            let sevenDays: TimeInterval = 7 * 24 * 60 * 60
            if now.timeIntervalSince(lastBackup) < sevenDays {
                return
            }
        }

        let clients = (try? context.fetch(FetchDescriptor<Client>())) ?? []
        let projects = (try? context.fetch(FetchDescriptor<Project>())) ?? []

        // Ne radimo prazni backup ako nema podataka
        guard !clients.isEmpty || !projects.isEmpty else { return }
        guard let data = buildBackupData(clients: clients, projects: projects),
              let folderURL = autoBackupDirectoryURL() else { return }

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd_HHmm"
        let fileURL = folderURL.appendingPathComponent("MojTyme_AutoBackup_\(dateFormatter.string(from: now)).json")

        do {
            try data.write(to: fileURL, options: .atomic)
            UserDefaults.standard.set(now, forKey: lastAutoBackupKey)
            cleanupOldAutoBackups(in: folderURL, keepLast: 8)
        } catch {
            print("Greška kod automatskog backupa: \(error)")
        }
    }

    static func autoBackupDirectoryURL() -> URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let folder = appSupport.appendingPathComponent("MojTyme/AutoBackups", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func openAutoBackupFolder() {
        if let url = autoBackupDirectoryURL() {
            NSWorkspace.shared.open(url)
        }
    }

    private static func cleanupOldAutoBackups(in folderURL: URL, keepLast: Int) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.creationDateKey],
            options: .skipsHiddenFiles
        ) else { return }

        let sorted = files.sorted {
            let d1 = (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            let d2 = (try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            return d1 > d2
        }

        if sorted.count > keepLast {
            for file in sorted.dropFirst(keepLast) {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    static func importBackup(into context: ModelContext) {
        let openPanel = NSOpenPanel()
        openPanel.allowedContentTypes = [.json]
        openPanel.allowsMultipleSelection = false
        openPanel.canChooseDirectories = false

        openPanel.begin { response in
            guard response == .OK, let url = openPanel.url,
                  let data = try? Data(contentsOf: url) else { return }

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601

            guard let payload = try? decoder.decode(BackupPayload.self, from: data) else { return }

            for bClient in payload.clients {
                let client = Client(name: bClient.name, colorHex: bClient.colorHex)
                client.isArchived = bClient.isArchived ?? false
                context.insert(client)
                for bProj in bClient.projects {
                    let project = createProject(from: bProj, client: client, context: context)
                    client.projects.append(project)
                }
            }

            for bProj in payload.unassignedProjects {
                _ = createProject(from: bProj, client: nil, context: context)
            }

            try? context.save()
        }
    }

    private static func mapProject(_ project: Project) -> BackupProject {
        let bTasks = project.tasks.map { task in
            let bEntries = task.entries.map { entry in
                BackupEntry(
                    startTime: entry.startTime,
                    endTime: entry.endTime,
                    note: entry.note,
                    isBilled: entry.isBilled
                )
            }
            return BackupTask(name: task.name, hourlyRate: task.hourlyRate, entries: bEntries)
        }

        return BackupProject(
            name: project.name,
            hourlyRate: project.hourlyRate,
            currency: project.currency,
            colorHex: project.colorHex,
            isArchived: project.isArchived,
            tasks: bTasks
        )
    }

    private static func createProject(from bProj: BackupProject, client: Client?, context: ModelContext) -> Project {
        let project = Project(
            name: bProj.name,
            hourlyRate: bProj.hourlyRate,
            currency: bProj.currency,
            colorHex: bProj.colorHex
        )
        project.isArchived = bProj.isArchived
        project.client = client
        context.insert(project)

        for bTask in bProj.tasks {
            let task = WorkTask(name: bTask.name, hourlyRate: bTask.hourlyRate)
            context.insert(task)
            task.project = project

            for bEntry in bTask.entries {
                let entry = TimeEntry(startTime: bEntry.startTime, note: bEntry.note)
                entry.endTime = bEntry.endTime
                entry.isBilled = bEntry.isBilled
                entry.task = task
                context.insert(entry)
                task.entries.append(entry)
            }
        }
        return project
    }
}

