import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor
struct CSVExporter {
    static func exportProjectCSV(project: Project, onlyUnbilled: Bool) {
        let allCompleted = project.tasks
            .flatMap(\.entries)
            .filter { $0.endTime != nil }
            .sorted { $0.startTime < $1.startTime }

        let entries = onlyUnbilled ? allCompleted.filter { !$0.isBilled } : allCompleted

        var csvLines: [String] = []
        csvLines.append("Klijent;Projekt;Zadatak;Datum;Početak;Kraj;Trajanje (h);Satnica;Iznos;Valuta;Naplaćeno;Napomena")

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "dd.MM.yyyy"

        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm"

        let clientName = escapeCSV(project.client?.name ?? "")
        let projectName = escapeCSV(project.name)

        for entry in entries {
            let taskName = escapeCSV(entry.task?.name ?? "")
            let dateStr = dateFormatter.string(from: entry.startTime)
            let startStr = timeFormatter.string(from: entry.startTime)
            let endStr = entry.endTime != nil ? timeFormatter.string(from: entry.endTime!) : ""
            
            let rate = entry.task?.effectiveHourlyRate ?? project.hourlyRate
            let hours = entry.duration / 3600.0
            let earnings = hours * rate
            
            let hoursStr = String(format: "%.2f", hours).replacingOccurrences(of: ".", with: ",")
            let rateStr = String(format: "%.2f", rate).replacingOccurrences(of: ".", with: ",")
            let earningsStr = String(format: "%.2f", earnings).replacingOccurrences(of: ".", with: ",")
            let billedStr = entry.isBilled ? "Da" : "Ne"
            let noteStr = escapeCSV(entry.note)

            let line = "\(clientName);\(projectName);\(taskName);\(dateStr);\(startStr);\(endStr);\(hoursStr);\(rateStr);\(earningsStr);\(project.currency);\(billedStr);\(noteStr)"
            csvLines.append(line)
        }

        let bom = "\u{FEFF}"
        let csvString = bom + csvLines.joined(separator: "\n")

        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.commaSeparatedText]
        savePanel.canCreateDirectories = true
        let cleanName = project.name.sanitizedFileName(fallback: "Projekt")
        savePanel.nameFieldStringValue = "Izvjestaj_\(cleanName).csv"

        savePanel.begin { response in
            guard response == .OK, let url = savePanel.url else { return }
            try? csvString.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private static func escapeCSV(_ text: String) -> String {
        let cleaned = text.replacingOccurrences(of: "\"", with: "\"\"")
        if cleaned.contains(";") || cleaned.contains("\n") || cleaned.contains("\"") {
            return "\"\(cleaned)\""
        }
        return cleaned
    }
}

