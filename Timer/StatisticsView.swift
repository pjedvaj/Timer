import SwiftUI
import Charts

struct DailyStat: Identifiable {
    let id = UUID()
    let date: Date
    let hours: Double
    let earnings: Double
}

struct StatisticsView: View {
    let project: Project
    @State private var daysRange: Int = 14

    var chartData: [DailyStat] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let completed = project.tasks.flatMap(\.entries).filter { $0.endTime != nil }

        var stats: [DailyStat] = []
        for offset in (0..<daysRange).reversed() {
            if let day = calendar.date(byAdding: .day, value: -offset, to: today) {
                let dayEntries = completed.filter { calendar.isDate($0.startTime, inSameDayAs: day) }
                let totalSeconds = dayEntries.reduce(0.0) { $0 + $1.duration }
                let hours = totalSeconds / 3600.0
                let earnings = dayEntries.reduce(0.0) { sum, entry in
                    let rate = entry.task?.effectiveHourlyRate ?? project.hourlyRate
                    return sum + (entry.duration / 3600.0) * rate
                }
                stats.append(DailyStat(date: day, hours: hours, earnings: earnings))
            }
        }
        return stats
    }

    var periodTotalHours: Double {
        chartData.reduce(0) { $0 + $1.hours }
    }

    var periodTotalEarnings: Double {
        chartData.reduce(0) { $0 + $1.earnings }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Pregled aktivnosti")
                        .font(.headline)
                    Text("Ukupno u razdoblju: \(periodTotalHours, specifier: "%.2f") h (\(periodTotalEarnings, specifier: "%.2f") \(project.currency))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Razdoblje", selection: $daysRange) {
                    Text("7 dana").tag(7)
                    Text("14 dana").tag(14)
                    Text("30 dana").tag(30)
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
            }

            Chart(chartData) { item in
                BarMark(
                    x: .value("Datum", item.date, unit: .day),
                    y: .value("Sati", item.hours)
                )
                .foregroundStyle(Color(hex: project.colorHex).gradient)
                .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: daysRange == 30 ? .day : .day, count: daysRange == 30 ? 3 : 1)) { value in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.day().month(.narrow))
                }
            }
            .chartYAxisLabel("Sati")
            .frame(height: 220)
            .padding(.top, 8)
        }
        .padding()
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
    }
}

