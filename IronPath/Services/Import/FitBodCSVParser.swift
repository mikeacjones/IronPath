import Foundation
import OSLog

// MARK: - FitBod CSV Importer

/// Parses FitBod CSV export format into ParsedWorkout objects
@MainActor
final class FitBodCSVImporter: WorkoutImporter {
    // MARK: - WorkoutImporter Protocol

    var sourceName: String { "FitBod" }
    var supportedFileExtensions: [String] { ["csv"] }

    func detectWeightUnit(_ data: String) -> WeightUnit? {
        // FitBod CSV headers include "Weight(kg)" or "Weight(lbs)"
        if data.contains("Weight(kg)") || data.contains("Weight (kg)") {
            return .kilograms
        } else if data.contains("Weight(lbs)") || data.contains("Weight (lbs)") {
            return .pounds
        }
        return nil // Cannot determine, user must specify
    }

    // MARK: - CSV Column Indices

    private struct ColumnIndices {
        let date: Int
        let exercise: Int
        let reps: Int
        let weight: Int
        let isWarmup: Int
        let note: Int
        let multiplier: Int

        static func parse(from headers: [String], source: String) throws -> ColumnIndices {
            guard let dateIdx = headers.firstIndex(where: { $0.lowercased() == "date" }),
                  let exerciseIdx = headers.firstIndex(where: { $0.lowercased() == "exercise" }),
                  let repsIdx = headers.firstIndex(where: { $0.lowercased() == "reps" }),
                  let weightIdx = headers.firstIndex(where: { $0.lowercased().contains("weight") }) else {
                throw WorkoutImportError.missingRequiredData(source: source, field: "date, exercise, reps, or weight")
            }

            let isWarmupIdx = headers.firstIndex(where: { $0.lowercased() == "iswarmup" }) ?? -1
            let noteIdx = headers.firstIndex(where: { $0.lowercased() == "note" }) ?? -1
            let multiplierIdx = headers.firstIndex(where: { $0.lowercased() == "multiplier" }) ?? -1

            return ColumnIndices(
                date: dateIdx,
                exercise: exerciseIdx,
                reps: repsIdx,
                weight: weightIdx,
                isWarmup: isWarmupIdx,
                note: noteIdx,
                multiplier: multiplierIdx
            )
        }
    }

    // MARK: - Intermediate Types

    private struct ParsedRow {
        let date: Date
        let exerciseName: String
        let set: ParsedSet
    }

    // MARK: - Date Formatters

    private let dateFormatters: [DateFormatter] = {
        let formats = [
            "yyyy-MM-dd HH:mm:ss Z",      // FitBod format: 2025-05-03 13:30:00 +0000
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd",
            "MM/dd/yyyy HH:mm:ss",
            "MM/dd/yyyy"
        ]
        return formats.map { format in
            let formatter = DateFormatter()
            formatter.dateFormat = format
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0) // Handle UTC offsets
            return formatter
        }
    }()

    private let importCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }()

    // MARK: - WorkoutImporter Implementation

    /// Parse CSV data into ParsedWorkout objects
    func parse(_ csvData: String) async throws -> [ParsedWorkout] {
        let records = Self.parseCSV(csvData.replacingOccurrences(of: "\u{FEFF}", with: ""))

        guard let headers = records.first else {
            throw WorkoutImportError.emptyFile(source: sourceName)
        }
        let columnIndices = try ColumnIndices.parse(from: headers, source: sourceName)

        var rows: [ParsedRow] = []
        for (index, fields) in records.dropFirst().enumerated() {
            do {
                rows.append(try parseRow(fields, columns: columnIndices, lineNumber: index + 2))
            } catch {
                // Rows without reps or weight (cardio, timed holds) are expected; keep going.
                AppLogger.workout.debug("Import skipped row \(index + 2): \(error.localizedDescription)")
            }
        }

        guard !rows.isEmpty else {
            throw WorkoutImportError.invalidFormat(source: sourceName, details: "No valid data rows found")
        }

        // Group rows into workouts
        let workouts = groupIntoWorkouts(rows)

        return workouts
    }

    // MARK: - Private Methods

    /// RFC 4180 records: quoted fields may contain commas, doubled quotes, and line breaks.
    /// Blank lines are dropped.
    nonisolated static func parseCSV(_ text: String) -> [[String]] {
        var records: [[String]] = []
        var record: [String] = []
        var field = ""
        var insideQuotes = false
        let characters = Array(text)
        var index = 0

        func endField() {
            record.append(field.trimmingCharacters(in: .whitespaces))
            field = ""
        }
        func endRecord() {
            endField()
            if record.contains(where: { !$0.isEmpty }) { records.append(record) }
            record = []
        }

        while index < characters.count {
            let character = characters[index]
            if insideQuotes {
                if character == "\"" {
                    if index + 1 < characters.count, characters[index + 1] == "\"" {
                        field.append("\"")
                        index += 1
                    } else {
                        insideQuotes = false
                    }
                } else {
                    field.append(character)
                }
            } else {
                switch character {
                case "\"": insideQuotes = true
                case ",": endField()
                case "\n", "\r", "\r\n": endRecord()
                default: field.append(character)
                }
            }
            index += 1
        }
        endRecord()
        return records
    }

    /// Accepts both "52.5" and "52,5".
    private func parseNumber(_ text: String) -> Double? {
        Double(text) ?? Double(text.replacingOccurrences(of: ",", with: "."))
    }

    private func parseRow(_ fields: [String], columns: ColumnIndices, lineNumber: Int) throws -> ParsedRow {
        // Extract date
        guard fields.count > columns.date else {
            throw WorkoutImportError.invalidFormat(source: sourceName, details: "Line \(lineNumber): missing date field")
        }
        let dateString = fields[columns.date]
        guard let date = parseDate(dateString) else {
            throw WorkoutImportError.invalidDate(source: sourceName, value: dateString)
        }

        // Extract exercise name
        guard fields.count > columns.exercise else {
            throw WorkoutImportError.invalidFormat(source: sourceName, details: "Line \(lineNumber): missing exercise field")
        }
        let exerciseName = fields[columns.exercise]

        // Extract reps
        guard fields.count > columns.reps else {
            throw WorkoutImportError.invalidFormat(source: sourceName, details: "Line \(lineNumber): missing reps field")
        }
        let repsString = fields[columns.reps]
        guard let reps = Int(repsString) ?? parseNumber(repsString).map({ Int($0) }) else {
            throw WorkoutImportError.invalidNumber(source: sourceName, field: "reps", value: repsString)
        }

        // Extract weight
        guard fields.count > columns.weight else {
            throw WorkoutImportError.invalidFormat(source: sourceName, details: "Line \(lineNumber): missing weight field")
        }
        let weightString = fields[columns.weight]
        guard let weight = parseNumber(weightString) else {
            throw WorkoutImportError.invalidNumber(source: sourceName, field: "weight", value: weightString)
        }

        // Extract optional fields
        let isWarmup = columns.isWarmup >= 0 && fields.count > columns.isWarmup
            ? (fields[columns.isWarmup].lowercased() == "true" || fields[columns.isWarmup] == "1")
            : false

        let note = columns.note >= 0 && fields.count > columns.note
            ? fields[columns.note]
            : ""

        let multiplier = columns.multiplier >= 0 && fields.count > columns.multiplier
            ? (parseNumber(fields[columns.multiplier]) ?? 1.0)
            : 1.0

        let set = ParsedSet(
            reps: reps,
            weight: weight,
            isWarmup: isWarmup,
            note: note,
            multiplier: multiplier
        )

        return ParsedRow(date: date, exerciseName: exerciseName, set: set)
    }

    private func parseDate(_ dateString: String) -> Date? {
        for formatter in dateFormatters {
            if let date = formatter.date(from: dateString) {
                return date
            }
        }
        return nil
    }

    private func groupIntoWorkouts(_ rows: [ParsedRow]) -> [ParsedWorkout] {
        // Group rows by source date (ignoring time). FitBod exports UTC values,
        // so keep grouping in UTC instead of shifting workouts to the local day.
        var workoutsByDate: [Date: [ParsedRow]] = [:]

        for row in rows {
            let components = importCalendar.dateComponents([.year, .month, .day], from: row.date)
            let dateOnly = importCalendar.date(from: DateComponents(
                timeZone: importCalendar.timeZone,
                year: components.year,
                month: components.month,
                day: components.day,
                hour: 12
            )) ?? importCalendar.startOfDay(for: row.date)
            workoutsByDate[dateOnly, default: []].append(row)
        }

        // Convert to ParsedWorkout objects
        return workoutsByDate.map { date, rows in
            // Group rows by exercise, keeping the order exercises first appear in the file.
            var order: [String] = []
            var exerciseMap: [String: [ParsedSet]] = [:]
            for row in rows {
                if exerciseMap[row.exerciseName] == nil { order.append(row.exerciseName) }
                exerciseMap[row.exerciseName, default: []].append(row.set)
            }

            let exercises = order.map { name in
                ParsedExercise(name: name, sets: exerciseMap[name] ?? [])
            }

            // Generate workout name from date
            let formatter = DateFormatter()
            formatter.dateFormat = "MMM d, yyyy"
            formatter.timeZone = importCalendar.timeZone
            let workoutName = "Workout - " + formatter.string(from: date)

            return ParsedWorkout(
                date: date,
                name: workoutName,
                exercises: exercises
            )
        }
        .sorted { $0.date < $1.date } // Sort by date ascending
    }
}
