import Foundation
import SwiftData

@Model
final class Client {
    var name: String
    var colorHex: String
    var isArchived: Bool = false
    @Relationship(deleteRule: .nullify) var projects: [Project] = []
    
    init(name: String, colorHex: String = "#007AFF") {
        self.name = name
        self.colorHex = colorHex
        self.isArchived = false
    }
}

@Model
final class Project {
    var name: String
    var hourlyRate: Double
    var currency: String
    var colorHex: String = "#007AFF"
    var isArchived: Bool = false
    var client: Client?
    @Relationship(deleteRule: .cascade) var tasks: [WorkTask] = []
    
    init(name: String, hourlyRate: Double, currency: String = "EUR", colorHex: String = "#007AFF") {
        self.name = name
        self.hourlyRate = hourlyRate
        self.currency = currency
        self.colorHex = colorHex
        self.isArchived = false
    }
}

@Model
final class WorkTask {
    var name: String
    var hourlyRate: Double? // Ako je nil, koristi se satnica projekta
    var project: Project?
    @Relationship(deleteRule: .cascade) var entries: [TimeEntry] = []
    
    var effectiveHourlyRate: Double {
        hourlyRate ?? project?.hourlyRate ?? 0.0
    }
    
    init(name: String, hourlyRate: Double? = nil) {
        self.name = name
        self.hourlyRate = hourlyRate
    }
}

@Model
final class TimeEntry {
    var startTime: Date
    var endTime: Date?
    var note: String
    var isBilled: Bool
    var task: WorkTask?
    
    var duration: TimeInterval {
        let end = endTime ?? Date()
        return end.timeIntervalSince(startTime)
    }
    
    init(startTime: Date = Date(), note: String = "") {
        self.startTime = startTime
        self.note = note
        self.isBilled = false
    }
}
