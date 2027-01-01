import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension String {
    func sanitizedFileName(fallback: String = "Izvjestaj") -> String {
        let forbiddenCharacters = CharacterSet(charactersIn: "/\\:*?\"<>|'")
        var cleaned = self
            .components(separatedBy: forbiddenCharacters)
            .joined(separator: "_")
            .replacingOccurrences(of: " ", with: "_")
        
        while cleaned.hasPrefix(".") || cleaned.hasPrefix("_") {
            cleaned.removeFirst()
        }
        
        return cleaned.isEmpty ? fallback : cleaned
    }
}

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0, !isEmpty else { return [] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0 ..< Swift.min($0 + size, count)])
        }
    }
}

struct ProjectReportPDFPageView: View {
    let project: Project
    let pageEntries: [TimeEntry]
    let allEntries: [TimeEntry]
    let onlyUnbilled: Bool
    let pageIndex: Int
    let totalPages: Int

    var isFirstPage: Bool { pageIndex == 0 }
    var isLastPage: Bool { pageIndex == totalPages - 1 }

    var totalSeconds: TimeInterval {
        allEntries.reduce(0) { $0 + $1.duration }
    }

    var totalHoursDecimal: Double {
        totalSeconds / 3600.0
    }

    var totalAmount: Double {
        allEntries.reduce(0) { sum, entry in
            let rate = entry.task?.effectiveHourlyRate ?? project.hourlyRate
            return sum + (entry.duration / 3600.0) * rate
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if isFirstPage {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("SPECIFIKACIJA RADA I SATI").font(.caption).foregroundStyle(.secondary)
                        Text(project.name).font(.title.bold())
                        if let clientName = project.client?.name, !clientName.isEmpty {
                            Text("Klijent: \(clientName)").font(.headline).foregroundStyle(.secondary)
                        }
                        Text(onlyUnbilled ? "Obračun: Nenaplaćene stavke" : "Obračun: Svi završeni zapisi")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("Datum izrade: \(Date().formatted(date: .numeric, time: .omitted))").font(.caption)
                        Text("Osnovna satnica: \(project.hourlyRate, specifier: "%.2f") \(project.currency)/h")
                            .font(.subheadline.bold())
                    }
                }
                Divider()
            } else {
                HStack {
                    Text("\(project.name) – nastavak specifikacije")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("Stranica \(pageIndex + 1) od \(totalPages)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Divider()
            }

            VStack(spacing: 0) {
                HStack {
                    Text("Datum").bold().frame(width: 80, alignment: .leading)
                    Text("Zadatak i opis").bold().frame(maxWidth: .infinity, alignment: .leading)
                    Text("Trajanje").bold().frame(width: 70, alignment: .trailing)
                    Text("Iznos").bold().frame(width: 85, alignment: .trailing)
                }
                .font(.caption)
                .padding(.vertical, 8)
                .padding(.horizontal, 6)
                .background(Color.gray.opacity(0.15))

                ForEach(pageEntries) { entry in
                    let rate = entry.task?.effectiveHourlyRate ?? project.hourlyRate
                    HStack(alignment: .top) {
                        Text(entry.startTime.formatted(date: .numeric, time: .omitted))
                            .frame(width: 80, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(entry.task?.name ?? "Zadatak").bold()
                                if entry.task?.hourlyRate != nil {
                                    Text("(\(rate, specifier: "%.2f") \(project.currency)/h)")
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if !entry.note.isEmpty {
                                Text(entry.note)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(formatDuration(entry.duration))
                            .font(.system(.caption, design: .monospaced))
                            .frame(width: 70, alignment: .trailing)
                        Text("\((entry.duration / 3600.0) * rate, specifier: "%.2f") \(project.currency)")
                            .frame(width: 85, alignment: .trailing)
                    }
                    .font(.caption)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 6)
                    Divider()
                }
            }

            Spacer()

            if isLastPage {
                HStack {
                    Spacer()
                    VStack(alignment: .trailing, spacing: 6) {
                        Text("Ukupno sati: \(formatDuration(totalSeconds)) (\(totalHoursDecimal, specifier: "%.2f") h)")
                            .font(.subheadline)
                        Text("ZA NAPLATU: \(totalAmount, specifier: "%.2f") \(project.currency)")
                            .font(.title3.bold())
                    }
                    .padding()
                    .background(Color.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                }
            }

            HStack {
                Spacer()
                Text("Stranica \(pageIndex + 1) / \(totalPages)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(40)
        .frame(width: 595, height: 842)
        .background(Color.white)
        .foregroundStyle(Color.black)
    }

    private func formatDuration(_ interval: TimeInterval) -> String {
        let total = Int(interval)
        return String(format: "%02d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
    }
}

@MainActor
struct PDFExporter {
    static func exportProjectReport(project: Project, onlyUnbilled: Bool) {
        let allCompleted = project.tasks
            .flatMap(\.entries)
            .filter { $0.endTime != nil }
            .sorted { $0.startTime < $1.startTime }

        let filteredEntries = onlyUnbilled ? allCompleted.filter { !$0.isBilled } : allCompleted
        
        // 16 stavki po stranici osigurava dovoljno prostora za zaglavlje i ukupni sažetak na zadnjoj stranici
        var pages = filteredEntries.chunked(into: 16)
        if pages.isEmpty { pages = [[]] }

        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.pdf]
        savePanel.canCreateDirectories = true
        let cleanName = project.name.sanitizedFileName(fallback: "Projekt")
        savePanel.nameFieldStringValue = "Specifikacija_\(cleanName).pdf"

        savePanel.begin { response in
            guard response == .OK, let url = savePanel.url else { return }

            var box = CGRect(x: 0, y: 0, width: 595, height: 842)
            guard let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else { return }

            for (index, pageEntries) in pages.enumerated() {
                let pageView = ProjectReportPDFPageView(
                    project: project,
                    pageEntries: pageEntries,
                    allEntries: filteredEntries,
                    onlyUnbilled: onlyUnbilled,
                    pageIndex: index,
                    totalPages: pages.count
                )

                let renderer = ImageRenderer(content: pageView)
                renderer.render { _, context in
                    pdf.beginPDFPage(nil)
                    context(pdf)
                    pdf.endPDFPage()
                }
            }

            pdf.closePDF()
        }
    }
}
