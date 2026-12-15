import SwiftUI
import Charts
import UniformTypeIdentifiers
import UIKit
import UIKit.UIGestureRecognizerSubclass
import Observation
import Foundation

enum MuscleGroup: String, CaseIterable {
    case chest = "Грудь", back = "Спина", legs = "Ноги", shoulders = "Плечи"
    case arms = "Руки", core = "Кор", other = "Другое"

    var assetName: String {
        switch self {
        case .chest: "muscle-chest"
        case .back: "muscle-back"
        case .legs: "muscle-legs"
        case .shoulders: "muscle-shoulders"
        case .arms: "muscle-arms"
        case .core: "muscle-core"
        case .other: "muscle-other"
        }
    }

    var suggestions: [(name: String, bodyweight: Bool)] {
        switch self {
        case .chest: [
            ("Жим штанги лёжа", false),
            ("Жим гантелей на наклонной скамье", false),
            ("Отжимания от пола", true),
            ("Сведение рук в кроссовере", false),
            ("Жим в тренажёре на грудь", false)
        ]
        case .back: [
            ("Подтягивания", true),
            ("Тяга верхнего блока", false),
            ("Тяга горизонтального блока", false),
            ("Тяга штанги в наклоне", false),
            ("Тяга гантели одной рукой", false)
        ]
        case .legs: [
            ("Присед со штангой", false),
            ("Жим ногами", false),
            ("Румынская тяга", false),
            ("Болгарские выпады", true),
            ("Подъём на носки стоя", true)
        ]
        case .shoulders: [
            ("Жим гантелей сидя", false),
            ("Жим штанги стоя", false),
            ("Подъём гантелей в стороны", false),
            ("Разведение гантелей в наклоне", false),
            ("Обратные разведения в тренажёре", false)
        ]
        case .arms: [
            ("Сгибание рук со штангой", false),
            ("Сгибание рук с гантелями «молот»", false),
            ("Сгибание рук на скамье Скотта", false),
            ("Разгибание рук на верхнем блоке", false),
            ("Французский жим лёжа", false)
        ]
        case .core: [
            ("Скручивания лёжа", true),
            ("Обратные скручивания", true),
            ("Подъём коленей в висе", true),
            ("Скручивания на верхнем блоке", false),
            ("Ролик для пресса", true)
        ]
        case .other: [
            ("Бёрпи", true),
            ("Махи гирей", false),
            ("Присед с жимом гантелей вверх", false),
            ("Взятие штанги на грудь", false),
            ("Рывок гири одной рукой", false)
        ]
        }
    }
}

struct LiftSet: Codable, Identifiable, Equatable {
    var id = UUID()
    var weight = ""
    var reps = ""
}

struct Exercise: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var sets: [LiftSet] = []
    var bodyweight: Bool? = nil
    var muscle: String? = nil
    // Older journal entries use their workout day for ordering.
    var lastUsedAt: Date? = Date()

    var muscleGroup: MuscleGroup {
        muscle.flatMap(MuscleGroup.init(rawValue:)) ?? .other
    }

    var nameKey: String { Self.nameKey(for: name) }

    static func nameKey(for name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "ru_RU"))
    }

    mutating func rename(to title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != name else { return false }
        name = trimmed
        lastUsedAt = Date()
        return true
    }

    var templateCopy: Exercise {
        Exercise(name: name, bodyweight: bodyweight, muscle: muscle)
    }
}

struct ExerciseSuggestion: Identifiable {
    let id: String
    let name: String
    let bodyweight: Bool
    let muscle: String?

    init(name: String, bodyweight: Bool, muscle: String?) {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = Exercise.nameKey(for: name)
        self.bodyweight = bodyweight
        self.muscle = muscle
    }

    func makeExercise() -> Exercise {
        Exercise(name: name, bodyweight: bodyweight, muscle: muscle)
    }
}

struct ExerciseCatalog {
    private let saved: [ExerciseSuggestion]

    init(journal: JournalData) {
        // Use committed cards as the local catalog. Renames and restores cannot leave stale drafts.
        let exercises = journal.days.keys.sorted(by: >).flatMap {
            journal.days[$0, default: []].reversed()
        }.sorted { ($0.lastUsedAt ?? .distantPast) > ($1.lastUsedAt ?? .distantPast) }
        var seen = Set<String>()
        saved = exercises.compactMap { exercise in
            let item = ExerciseSuggestion(name: exercise.name, bodyweight: exercise.bodyweight == true,
                                          muscle: exercise.muscle)
            guard !item.id.isEmpty, seen.insert(item.id).inserted else { return nil }
            return item
        }
    }

    func suggestions(for text: String, group: MuscleGroup) -> (used: [ExerciseSuggestion], standard: [ExerciseSuggestion]) {
        let query = Exercise.nameKey(for: text)
        let used = query.isEmpty ? Array(saved.prefix(6)) : saved.filter { $0.id.contains(query) }
        let visible = Set(used.map(\.id))
        let standard = group.suggestions.map {
            ExerciseSuggestion(name: $0.name, bodyweight: $0.bodyweight, muscle: group.rawValue)
        }.filter { !visible.contains($0.id) && (query.isEmpty || $0.id.contains(query)) }
        return (used, standard)
    }
}

struct TrainingTemplate: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var exercises: [Exercise]
}

struct WorkoutBodyMass: Codable, Equatable {
    let id: UUID
    var kilograms: Double?

    static func parse(_ text: String) -> Double? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard value.allSatisfy({ "0123456789.".contains($0) }),
              let kilograms = Double(value), kilograms.isFinite, kilograms > 0 else { return nil }
        return kilograms
    }

    static func display(_ kilograms: Double) -> String {
        kilograms.formatted(.number.grouping(.never).precision(.fractionLength(0...3))
            .locale(Locale(identifier: "ru_RU")))
    }
}

enum JournalDay {
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func key(for date: Date) -> String { formatter.string(from: date) }
    static func date(for key: String) -> Date? { formatter.date(from: key) }
}

enum DayStep: Int {
    case previous = -1, next = 1

    func applying(to date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: rawValue, to: date) ?? date
    }
}

// Use window coordinates so movement of the scroll view cannot change the measured path.
struct DaySwipe {
    private let origin: CGPoint
    private var furthest: CGFloat = 0

    init?(start: CGPoint, width: CGFloat) {
        guard start.x > 32, start.x < width - 32 else { return nil }
        origin = start
    }

    mutating func track(_ point: CGPoint) -> Bool {
        let dx = point.x - origin.x
        let dy = point.y - origin.y
        if abs(dx) < 12 && abs(dy) < 12 && furthest == 0 { return true }
        guard abs(dx) >= 2 * abs(dy), dx * furthest >= 0,
              abs(dx) + 24 >= abs(furthest) else { return false }
        if abs(dx) > abs(furthest) { furthest = dx }
        return true
    }

    mutating func finish(at point: CGPoint) -> DayStep? {
        guard track(point), abs(point.x - origin.x) >= 60 else { return nil }
        return point.x < origin.x ? .next : .previous
    }
}

struct WorkoutSession: Codable, Identifiable, Equatable {
    let id: UUID
    var day: String
    let startedAt: Date
    let kilograms: Double?
    var runningSince: Date?
    var accumulated: TimeInterval = 0

    func elapsed(at now: Date) -> TimeInterval {
        accumulated + (runningSince.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }
}

struct CompletedWorkout: Codable, Identifiable, Equatable {
    let id: UUID
    var day: String
    let startedAt: Date
    let endedAt: Date
    let duration: TimeInterval
    let kilograms: Double?

    // Build 2 already recorded the end time, but had no explicit status field.
    enum Status: String, Codable { case completed }
    var status: Status? = .completed

    // Keep the originally selected result stable in journals with duplicate finishes.
    var originalEndedAt: Date?

    var intervalText: String {
        let calendar = Calendar.autoupdatingCurrent
        func clock(_ date: Date) -> String {
            String(format: "%02d:%02d", calendar.component(.hour, from: date),
                   calendar.component(.minute, from: date))
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: startedAt),
                                            to: calendar.startOfDay(for: endedAt)).day ?? 0
        let interval = "\(clock(startedAt))–\(clock(endedAt))"
        if days == 1 { return interval + " (на следующий день)" }
        if days > 1 { return interval + " (+\(days) дн.)" }
        return interval
    }

    var durationText: String {
        let seconds = Int(duration)
        let minutes = seconds / 60
        if minutes >= 60 {
            return minutes % 60 == 0 ? "\(minutes / 60) ч" : "\(minutes / 60) ч \(minutes % 60) мин"
        }
        return minutes > 0 ? "\(minutes) мин" : "\(seconds) с"
    }

    func retimed(start: Date, end: Date) -> CompletedWorkout? {
        // The pickers show minutes. Hidden seconds must not make identical times valid.
        let calendar = Calendar.autoupdatingCurrent
        guard let start = calendar.dateInterval(of: .minute, for: start)?.start,
              let end = calendar.dateInterval(of: .minute, for: end)?.start,
              end > start else { return nil }
        if calendar.isDate(start, equalTo: startedAt, toGranularity: .minute),
           calendar.isDate(end, equalTo: endedAt, toGranularity: .minute) { return self }
        // Old timers could start while a different journal date was selected.
        // Leave that association alone for clock-only and end-only corrections.
        let startDay = JournalDay.key(for: start)
        let destination = startDay == JournalDay.key(for: startedAt) ? day : startDay
        return CompletedWorkout(id: id, day: destination, startedAt: start, endedAt: end,
                                duration: end.timeIntervalSince(start), kilograms: kilograms,
                                status: status, originalEndedAt: originalEndedAt ?? endedAt)
    }
}

enum WorkoutTimeError: LocalizedError {
    case occupied, invalid, saveFailed

    var errorDescription: String? {
        switch self {
        case .occupied: "На эту дату уже записана тренировка"
        case .invalid: "Проверьте время начала и окончания тренировки."
        case .saveFailed: "Не удалось сохранить время"
        }
    }
}

struct JournalData: Codable, Equatable {
    var days: [String: [Exercise]] = [:]
    var notes: [String: String] = [:]
    var templates: [TrainingTemplate] = []
    // Optional for backups and journals created before per-workout weight was added.
    var bodyMassByDay: [String: WorkoutBodyMass]?
    var activeWorkout: WorkoutSession?
    var completedWorkouts: [CompletedWorkout]?

    static func decodeJournal(_ data: Data) throws -> JournalData {
        let decoder = JSONDecoder()
        if let journal = try? decoder.decode(Self.self, from: data) { return journal }
        return try JournalData(days: decoder.decode([String: [Exercise]].self, from: data))
    }

    func completions(on day: String) -> [CompletedWorkout] {
        completedWorkouts?.filter { $0.day == day } ?? []
    }

    // A day is one workout. Older journals may contain multiple results in any order.
    func firstCompletion(on day: String) -> CompletedWorkout? {
        completions(on: day).min { ($0.originalEndedAt ?? $0.endedAt) < ($1.originalEndedAt ?? $1.endedAt) }
    }

    // Build 3 could leave a second timer running for an already completed day.
    var currentWorkout: WorkoutSession? {
        guard let session = activeWorkout, firstCompletion(on: session.day) == nil else { return nil }
        return session
    }

    var workoutDays: Set<String> {
        var keys = Set(days.compactMap { $0.value.isEmpty ? nil : $0.key })
        for result in completedWorkouts ?? [] { keys.insert(result.day) }
        if let activeWorkout { keys.insert(activeWorkout.day) }
        return keys
    }

    func canStart(on day: String) -> Bool {
        currentWorkout == nil && firstCompletion(on: day) == nil
    }

    mutating func startWorkout(on day: String, manualWeight: Double?, at now: Date) -> Bool {
        guard canStart(on: day) else { return false }
        activeWorkout = WorkoutSession(id: UUID(), day: day, startedAt: now,
                                       kilograms: bodyMass(on: day) ?? manualWeight, runningSince: now)
        return true
    }

    mutating func setPaused(_ paused: Bool, id: UUID, at now: Date) -> Bool {
        guard var session = currentWorkout, session.id == id,
              paused == (session.runningSince != nil) else { return false }
        session.accumulated = session.elapsed(at: now)
        session.runningSince = paused ? nil : now
        activeWorkout = session
        return true
    }

    mutating func finishWorkout(id: UUID, manualWeight: Double?, at now: Date) -> Bool {
        guard let session = currentWorkout, session.id == id,
              completedWorkouts?.contains(where: { $0.id == id }) != true else { return false }
        let result = CompletedWorkout(id: id, day: session.day, startedAt: session.startedAt,
                                      endedAt: now, duration: session.elapsed(at: now),
                                      kilograms: session.kilograms ?? bodyMass(on: session.day) ?? manualWeight)
        if completedWorkouts == nil { completedWorkouts = [] }
        completedWorkouts?.append(result)
        activeWorkout = nil
        return true
    }

    mutating func editTime(of workout: CompletedWorkout, start: Date, end: Date) throws -> CompletedWorkout {
        let source = workout.day
        guard firstCompletion(on: source) == workout,
              var results = completedWorkouts, let index = results.firstIndex(of: workout),
              let changed = workout.retimed(start: start, end: end), changed != workout else {
            throw WorkoutTimeError.invalid
        }
        let target = changed.day
        if target != source {
            guard !workoutDays.contains(target), notes[target] == nil, bodyMassByDay?[target] == nil else {
                throw WorkoutTimeError.occupied
            }

            days[target] = days.removeValue(forKey: source)
            notes[target] = notes.removeValue(forKey: source)
            if let mass = bodyMassByDay?.removeValue(forKey: source) {
                bodyMassByDay?[target] = mass
            }
            // Keep legacy duplicate finishes and any shadowed timer under the same day.
            for i in results.indices where results[i].day == source {
                results[i].day = target
            }
            if activeWorkout?.day == source { activeWorkout?.day = target }
        }
        results[index] = changed
        completedWorkouts = results
        return changed
    }

    // Only the active session can finish. A correction can change one visible result.
    // Backups and day deletion/undo move whole records, including legacy duplicates.
    func isValidWorkoutUpdate(from previous: JournalData) -> Bool {
        let before = previous.completedWorkouts ?? []
        let after = completedWorkouts ?? []
        if before != after {
            if before.count == after.count {
                guard let index = before.indices.first(where: { before[$0] != after[$0] }),
                      let original = previous.firstCompletion(on: before[index].day),
                      let edited = firstCompletion(on: after[index].day) else { return false }
                var expected = previous
                guard (try? expected.editTime(of: original, start: edited.startedAt, end: edited.endedAt)) != nil
                else { return false }
                return expected == self
            }
            guard let session = previous.currentWorkout, activeWorkout == nil,
                  after.count == before.count + 1, after.starts(with: before),
                  let result = after.last else { return false }
            return result.id == session.id && result.day == session.day && result.startedAt == session.startedAt
        }
        if let session = previous.currentWorkout {
            return activeWorkout?.id == session.id && activeWorkout?.day == session.day &&
                activeWorkout?.startedAt == session.startedAt
        }
        guard let activeWorkout else { return true }
        return previous.activeWorkout?.id == activeWorkout.id || previous.canStart(on: activeWorkout.day)
    }

    func bodyMass(on day: String) -> Double? {
        bodyMassByDay?[day]?.kilograms
    }

    private func hasRecordedBodyweightSet(on day: String) -> Bool {
        days[day, default: []].contains { exercise in
            exercise.bodyweight == true && exercise.sets.contains {
                (Int($0.reps.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) > 0
            }
        }
    }

    mutating func captureBodyMass(on day: String, comparedTo previous: JournalData,
                                  kilograms: Double?) -> UUID? {
        guard bodyMassByDay?[day] == nil, !previous.hasRecordedBodyweightSet(on: day),
              hasRecordedBodyweightSet(on: day) else { return nil }
        let snapshot = WorkoutBodyMass(id: UUID(), kilograms: kilograms)
        if bodyMassByDay == nil { bodyMassByDay = [:] }
        bodyMassByDay?[day] = snapshot
        return snapshot.id
    }

    mutating func removeExercise(_ id: UUID, on day: String) {
        guard let remaining = days[day]?.filter({ $0.id != id }) else { return }
        days[day] = remaining.isEmpty ? nil : remaining
        if remaining.isEmpty { bodyMassByDay?[day] = nil }
    }

    func introducesDuplicates(comparedTo previous: JournalData) -> Bool {
        for (day, exercises) in days {
            let old = previous.days[day] ?? []
            // A whole-day move preserves any pre-existing duplicate cards verbatim.
            if old.isEmpty, let result = firstCompletion(on: day),
               let source = previous.completedWorkouts?.first(where: { $0.id == result.id })?.day,
               days[source] == nil, previous.days[source] == exercises { continue }
            let oldNames = Dictionary(grouping: old, by: \.nameKey)
            let oldIDs = Dictionary(grouping: old, by: \.id)
            if Dictionary(grouping: exercises, by: \.nameKey).contains(where: {
                $0.value.count > max(1, oldNames[$0.key]?.count ?? 0)
            }) || Dictionary(grouping: exercises, by: \.id).contains(where: {
                $0.value.count > max(1, oldIDs[$0.key]?.count ?? 0)
            }) { return true }
        }
        return false
    }
}

struct ExerciseHistory {
    static let maxEstimatedReps = 12

    struct Day: Identifiable {
        var id: Date { date }
        let date: Date
        let sets: [LiftSet]
        let bodyMass: Double?
    }

    struct Point: Identifiable {
        var id: Date { date }
        let date: Date
        let value: Double
        let source: LiftSet
        let bodyMass: Double?
    }

    let bodyweight: Bool
    let days: [Day]
    let points: [Point]

    var latest: Point? { points.last }
    var record: Point? { points.max { $0.value < $1.value } }

    init(exercise: Exercise, journal: JournalData) {
        let bodyweight = exercise.bodyweight == true
        self.bodyweight = bodyweight
        let nameKey = exercise.nameKey
        days = journal.days.keys.sorted().compactMap { key in
            let sets = journal.days[key, default: []].filter {
                $0.nameKey == nameKey && ($0.bodyweight == true) == bodyweight
            }.flatMap(\.sets).filter {
                !$0.reps.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                (!bodyweight && !$0.weight.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            guard !sets.isEmpty, let date = JournalDay.date(for: key) else { return nil }
            return Day(date: date, sets: sets, bodyMass: bodyweight ? journal.bodyMass(on: key) : nil)
        }

        points = days.compactMap { day in
            day.sets.compactMap { set -> Point? in
                let value = bodyweight ? Self.positiveReps(set).map(Double.init) : Self.estimate(set)
                guard let value else { return nil }
                return Point(date: day.date, value: value, source: set, bodyMass: day.bodyMass)
            }.max { $0.value < $1.value }
        }
    }

    private static func positiveReps(_ set: LiftSet) -> Int? {
        guard let reps = Int(set.reps.trimmingCharacters(in: .whitespacesAndNewlines)),
              reps > 0 else { return nil }
        return reps
    }

    static func estimate(_ set: LiftSet) -> Double? {
        let text = set.weight.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let weight = Double(text), weight.isFinite, weight > 0,
              let reps = positiveReps(set), reps <= maxEstimatedReps else { return nil }
        let estimate = reps == 1 ? weight : weight * (1 + Double(reps) / 30)
        return estimate.isFinite ? estimate : nil
    }
}

struct ExerciseCardCollapseState {
    private var collapsedByDay: [String: Set<UUID>] = [:]

    mutating func openWorkout(on day: String, in journal: JournalData) {
        guard journal.firstCompletion(on: day) != nil else { return }
        collapsedByDay[day] = Set(journal.days[day, default: []].map(\.id))
    }

    func isCollapsed(_ id: UUID, on day: String) -> Bool {
        collapsedByDay[day]?.contains(id) == true
    }

    mutating func toggle(_ id: UUID, on day: String) {
        if collapsedByDay[day]?.remove(id) == nil {
            collapsedByDay[day, default: []].insert(id)
        }
    }
}

struct JournalFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
@main
struct PodhodApp: App {
    var body: some Scene {
        WindowGroup { JournalView() }
    }
}

struct JournalView: View {
    private enum Sheet: String, Identifiable {
        case calendar, exercise, templates, newTemplate, note, settings, editTime
        var id: String { rawValue }
    }

    private enum Field: Hashable {
        case name(day: String, exercise: UUID)
        case weight(exercise: UUID, set: UUID)
        case reps(exercise: UUID, set: UUID)

        var exerciseID: UUID {
            switch self {
            case .name(_, let id), .weight(let id, _), .reps(let id, _): id
            }
        }
    }

    @State private var date = Date()
    @State private var swipeStep = DayStep.next
    @State private var swipeCount = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sheet: Sheet?
    @State private var journal = JournalData()
    @State private var templateName = ""
    @State private var historyExercise: Exercise?
    @State private var undo: DeletedDay?
    @State private var undoTimer: Task<Void, Never>?
    @State private var file: JournalFile?
    @State private var filename = ""
    @State private var exporting = false
    @State private var importing = false
    @State private var afterSheetDismiss: (() -> Void)?
    @State private var pendingRestore: JournalData?
    @State private var confirmingRestore = false
    @State private var storageError: String?
    @State private var storageReady = false
    @State private var pendingFocus: Field?
    @State private var nameDrafts: [Field: String] = [:]
    @State private var templateError: String?
    @State private var pinnedControlsHeight: CGFloat = 48
    @State private var workoutViewportHeight: CGFloat = 0
    @State private var exerciseCardCollapse = ExerciseCardCollapseState()
    @State private var bodyMassSettings = BodyMassSettings()
    @FocusState private var focusedField: Field?

    private let accent = Color(red: 0.78, green: 0.92, blue: 0.53)
    private let background = Color(red: 0.07, green: 0.08, blue: 0.07)
    private let panel = Color(red: 0.13, green: 0.14, blue: 0.12)

    private var dayKey: String {
        JournalDay.key(for: date)
    }

    private var exercises: [Exercise] {
        journal.days[dayKey] ?? []
    }

    private var previousDay: String? {
        journal.days.keys.filter { $0 < dayKey }.max()
    }

    private var storageURL: URL {
        URL.applicationSupportDirectory.appending(path: "workouts.json")
    }

    private var usesFloatingWorkoutControls: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            workoutScroll
            .scrollDismissesKeyboard(.interactively)
            .background(background)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let undo {
                    HStack {
                        Text("Тренировка удалена")
                        Spacer()
                        Button("Отменить") { restore(undo) }
                    }.padding().background(panel)
                }
                if focusedField == nil {
                    workoutActions
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(nextField == nil ? "Готово" : "Далее", action: advanceFocus)
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(accent)
        .environment(\.locale, Locale(identifier: "ru_RU"))
        .onChange(of: focusedField) { previous, _ in
            if let previous { commitName(previous) }
        }
        .onChange(of: dayKey) {
            focusedField = nil
            pendingFocus = nil
        }
        .onChange(of: journal.firstCompletion(on: dayKey)?.id, initial: true) {
            exerciseCardCollapse.openWorkout(on: dayKey, in: journal)
        }
        .sheet(item: $sheet, onDismiss: {
            let action = afterSheetDismiss
            afterSheetDismiss = nil
            action?()
        }) { item in
            sheetContent(item)
        }
        .sheet(item: $historyExercise) { exercise in
            NavigationStack {
                ExerciseHistoryView(history: ExerciseHistory(exercise: exercise, journal: journal), accent: accent)
                    .navigationTitle(exercise.name)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Готово") { historyExercise = nil } }
            }
        }
        .task { load() }
        .fileExporter(isPresented: $exporting, document: file, contentType: .json, defaultFilename: filename) {
            if case .failure = $0 { storageError = "Не удалось экспортировать файл." }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json], onCompletion: importFile)
        .confirmationDialog("Заменить текущий дневник резервной копией?", isPresented: $confirmingRestore, titleVisibility: .visible) {
            Button("Восстановить", role: .destructive) {
                if let pendingRestore {
                    if pendingRestore.introducesDuplicates(comparedTo: JournalData()) {
                        storageError = "В резервной копии есть повторяющиеся упражнения за один день."
                    } else {
                        _ = save(pendingRestore, replacingRecords: true)
                    }
                }
                pendingRestore = nil
            }
            Button("Отмена", role: .cancel) { pendingRestore = nil }
        }
        .alert("Дневник", isPresented: Binding(
            get: { storageError != nil },
            set: { if !$0 { storageError = nil } }
        )) {
            Button("OK") { storageError = nil }
        } message: {
            Text(storageError ?? "")
        }
    }

    private var workoutActions: some View {
        GeometryReader { geometry in
            HStack(spacing: 10) {
                if journal.firstCompletion(on: dayKey) == nil {
                    workoutAction
                        .tint(accent)
                        .frame(width: (geometry.size.width - 10) * 0.56)
                }
                addExerciseButton
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .disabled(!storageReady)
        }
        .frame(height: 60)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(usesFloatingWorkoutControls ? Color.clear : background)
    }

    @ViewBuilder private var workoutAction: some View {
        let key = dayKey
        let session = journal.currentWorkout
        if let session, session.day != key,
           let activeDate = JournalDay.date(for: session.day) {
            Button {
                date = activeDate
            } label: {
                Label("К тренировке · \(activeDate.formatted(.dateTime.day().month(.twoDigits)))",
                      systemImage: "timer")
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
        } else if session?.day == key || journal.canStart(on: key) {
            WorkoutControl(session: session) {
                guard key == dayKey else { return }
                var updated = journal
                if let session {
                    guard updated.setPaused(session.runningSince != nil, id: session.id, at: Date()) else { return }
                } else {
                    guard updated.startWorkout(on: key, manualWeight: bodyMassSettings.manualWeight, at: Date()) else { return }
                }
                guard save(updated) else { return }
                if undo?.key == key, undo?.completions.isEmpty == false {
                    undoTimer?.cancel()
                    undo = nil
                }
            } finish: { id in
                var updated = journal
                guard key == dayKey, updated.currentWorkout?.day == key,
                      updated.finishWorkout(id: id, manualWeight: bodyMassSettings.manualWeight, at: Date()),
                      save(updated) else { return }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        }
    }

    @ViewBuilder private var addExerciseButton: some View {
        let control = Button {
            sheet = .exercise
        } label: {
            Label("Упражнение", systemImage: "plus")
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        if #available(iOS 26.0, *) {
            control.buttonStyle(.glass)
        } else {
            control.buttonStyle(.bordered)
        }
    }

    private var workoutScroll: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    workoutBrandRow
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                        .padding(.bottom, 10)
                        .id(WorkoutScrollTarget.top)
                    Section {
                        workoutEntries
                            .modifier(DaySlide(step: swipeStep, trigger: swipeCount))
                            .padding(.horizontal, 20)
                            .padding(.top, 18)
                            .padding(.bottom, 20)
                    } header: {
                        pinnedWorkoutControls
                            .padding(.top, 4)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                                pinnedControlsHeight = $0
                            }
                    }
                }
                .background {
                    WorkoutSwipeObserver(enabled: focusedField == nil && pendingFocus == nil && sheet == nil) { step in
                        guard focusedField == nil, pendingFocus == nil else { return }
                        changeDay(step, animated: true)
                    }
                }
            }
            .onChange(of: dayKey) {
                proxy.scrollTo(WorkoutScrollTarget.top, anchor: .top)
            }
            .onChange(of: focusedField) {
                scrollToFocusedField(using: proxy)
            }
            .onChange(of: pinnedControlsHeight) {
                scrollToFocusedField(using: proxy)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                workoutViewportHeight = height
                scrollToFocusedField(using: proxy)
            }
        }
    }

    private var workoutEntries: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let workout = journal.firstCompletion(on: dayKey) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Завершена")
                        .fontWeight(.semibold)
                        .foregroundStyle(accent)
                    Text("Длительность · \(workout.durationText)")
                    Text(workout.intervalText)
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline.monospacedDigit())
                .accessibilityElement(children: .combine)
            }
            if exercises.isEmpty, previousDay != nil {
                Button {
                    if let previousDay, let previous = journal.days[previousDay] {
                        update(previous.map(\.templateCopy), for: dayKey)
                    }
                } label: {
                    Label("Повторить прошлую тренировку", systemImage: "doc.on.doc")
                        .font(.subheadline)
                }
                .buttonStyle(.plain)
                .padding(.vertical, 12)
                .disabled(!storageReady)
            }
            if let note = journal.notes[dayKey], !note.isEmpty {
                Button { sheet = .note } label: {
                    Label(note, systemImage: "note.text")
                }.buttonStyle(.plain)
            }
            let key = dayKey
            ForEach(journal.days[key] ?? []) { exercise in
                exerciseCard(exercise, on: key)
            }
            .id(key)
        }
    }

    private enum WorkoutScrollTarget: Hashable { case top }

    private func scrollToFocusedField(using proxy: ScrollViewProxy) {
        guard let focusedField else { return }
        let anchor: UnitPoint?
        if workoutViewportHeight > pinnedControlsHeight {
            // Center the field in the part of the scroll view below the pinned controls.
            anchor = UnitPoint(x: 0.5, y: 0.5 + pinnedControlsHeight / (2 * workoutViewportHeight))
        } else {
            anchor = nil
        }
        withAnimation { proxy.scrollTo(focusedField, anchor: anchor) }
    }

    @ViewBuilder private func sheetContent(_ item: Sheet) -> some View {
        switch item {
        case .calendar:
            WorkoutCalendar(date: $date, workoutDays: journal.workoutDays)
                .onDisappear { exerciseCardCollapse.openWorkout(on: dayKey, in: journal) }
                .padding(.horizontal, 16)
                .safeAreaInset(edge: .bottom) {
                    Button("Готово") { sheet = nil }
                        .padding()
                }
                .presentationDetents([.height(460), .large])
        case .editTime:
            if let workout = journal.firstCompletion(on: dayKey) {
                WorkoutTimeEditor(workout: workout) { start, end in
                    var updated = journal
                    let edited = try updated.editTime(of: workout, start: start, end: end)
                    guard save(updated, reportError: false) else { throw WorkoutTimeError.saveFailed }
                    if edited.day != workout.day {
                        date = edited.startedAt
                        exerciseCardCollapse.openWorkout(on: edited.day, in: updated)
                        if undo?.key == edited.day {
                            undoTimer?.cancel()
                            undo = nil
                        }
                    }
                }
            }
        case .exercise:
            ExerciseEntry(catalog: ExerciseCatalog(journal: journal), accent: accent) { choice in
                guard !choice.id.isEmpty else { return nil }
                var updated = journal
                updated.days[dayKey, default: []].append(choice.makeExercise())
                if save(updated, reportError: false) {
                    sheet = nil
                    return nil
                }
                return updated.introducesDuplicates(comparedTo: journal)
                    ? Self.duplicateMessage : "Не удалось сохранить упражнение."
            }
            .presentationDetents([.large])
        case .templates: templateList
        case .newTemplate: templateNameSheet
        case .note:
            sheetPage("Заметка") {
                TextEditor(text: Binding(get: { journal.notes[dayKey] ?? "" }, set: { value in
                    var updated = journal
                    updated.notes[dayKey] = value.isEmpty ? nil : value
                    _ = save(updated)
                })).padding()
            }
        case .settings:
            sheetPage("Настройки") {
                List {
                    NavigationLink {
                        BodyMassSettingsView(settings: bodyMassSettings)
                    } label: {
                        LabeledContent("Вес тела", value: bodyMassSettings.summary)
                    }
                    Button("Сохранить резервную копию") { dismissThen { export(journal, as: "Podhod-backup") } }
                    Button("Импортировать файл") { dismissThen { importing = true } }
                }
            }
        }
    }

    private var workoutBrandRow: some View {
        HStack {
            Image("PodhodWordmark")
                .renderingMode(.original)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 184, maxHeight: 36, alignment: .leading)
                .accessibilityLabel("Подход")
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button { sheet = .settings } label: {
                workoutControlIcon("gearshape")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Настройки")
            .disabled(!storageReady)
        }
    }

    private var pinnedWorkoutControls: some View {
        HStack(spacing: 12) {
            pinnedDateBar
            Spacer(minLength: 0)
            dayMenu
        }
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private var pinnedDateBar: some View {
        let dateFormat = Date.FormatStyle.dateTime.day().month(.wide)
            .locale(Locale(identifier: "ru_RU"))
        let controls = HStack(spacing: 0) {
            dayArrow(.previous, icon: "chevron.left", label: "Предыдущий день")
            Button(action: openCalendar) {
                Text(date.formatted(dateFormat))
                    .modifier(DaySlide(step: swipeStep, trigger: swipeCount))
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .frame(minWidth: 80, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(date.formatted(dateFormat.year()))
            .accessibilityIdentifier("workout.date.\(dayKey)")
            .accessibilityHint("Открывает календарь")
            dayArrow(.next, icon: "chevron.right", label: "Следующий день")
        }
        .padding(.horizontal, 4)

        if #available(iOS 26.0, *) {
            controls.glassEffect(.regular, in: Capsule())
        } else {
            controls.background(panel, in: Capsule())
        }
    }

    @ViewBuilder
    private func workoutControlIcon(_ symbol: String) -> some View {
        let label = Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .foregroundStyle(.primary)
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        if #available(iOS 26.0, *) {
            label.glassEffect(.regular.interactive(), in: Circle())
        } else {
            label.background(panel, in: Circle())
        }
    }

    private func openCalendar() {
        finishEditing()
        sheet = .calendar
    }

    private struct DeletedDay {
        var key: String
        var exercises: [Exercise]
        var note: String?
        var bodyMass: WorkoutBodyMass?
        var completions: [CompletedWorkout]
    }

    private var dayMenu: some View {
        Menu {
            if journal.firstCompletion(on: dayKey) != nil {
                Button("Изменить время", systemImage: "clock") {
                    finishEditing()
                    sheet = .editTime
                }
            }
            Button("Добавить упражнения из шаблона", systemImage: "bookmark") {
                finishEditing()
                templateError = nil
                sheet = .templates
            }
            Button("Сохранить тренировку как шаблон", systemImage: "bookmark.fill") {
                templateName = ""
                finishEditing()
                sheet = .newTemplate
            }.disabled(exercises.isEmpty)
            Button("Заметка к тренировке", systemImage: "note.text") { sheet = .note }
            Button(role: .destructive, action: deleteDay) {
                Label("Удалить тренировку", systemImage: "trash")
            }
            .disabled(journal.currentWorkout?.day == dayKey ||
                      (exercises.isEmpty && journal.notes[dayKey] == nil && journal.completions(on: dayKey).isEmpty))
        } label: {
            workoutControlIcon("ellipsis")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Меню тренировки")
        .disabled(!storageReady)
    }


    private var templateNameSheet: some View {
        NavigationStack {
            Form {
                TextField("Название", text: $templateName)
                    .font(.body)
                    .padding(.vertical, 12)
                    .frame(minHeight: 48)
                    .submitLabel(.done)
                    .onSubmit(saveNamedTemplate)
            }
            .navigationTitle("Новый шаблон")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { sheet = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить", action: saveNamedTemplate)
                        .disabled(templateName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func saveNamedTemplate() {
        let title = templateName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        dismissThen {
            var updated = journal
            updated.templates.append(.init(name: title, exercises: exercises.map(\.templateCopy)))
            _ = save(updated)
        }
    }

    private func sheetPage<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack {
            content().navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Готово") { sheet = nil } }
        }
    }

    private var templateList: some View {
        sheetPage("Шаблоны") {
            List {
                if let templateError { Text(templateError).foregroundStyle(.red) }
                ForEach(journal.templates) { template in
                    Button(template.name) {
                        var updated = journal
                        updated.days[dayKey, default: []].append(contentsOf: template.exercises.map(\.templateCopy))
                        if save(updated, reportError: false) {
                            templateError = nil
                            sheet = nil
                        } else {
                            templateError = updated.introducesDuplicates(comparedTo: journal)
                                ? Self.duplicateMessage : "Не удалось применить шаблон."
                        }
                    }
                    .swipeActions {
                        Button("Удалить", role: .destructive) {
                            var updated = journal
                            updated.templates.removeAll { $0.id == template.id }
                            _ = save(updated)
                        }
                    }
                    .contextMenu {
                        Button("Экспортировать шаблон") { dismissThen { export(template, as: "Podhod-template") } }
                    }
                }
                Button("Импортировать шаблон") { dismissThen { importing = true } }
            }
        }
    }

    private func dismissThen(_ action: @escaping () -> Void) {
        afterSheetDismiss = action
        sheet = nil
    }

    private func export<T: Encodable>(_ value: T, as name: String) {
        do {
            file = JournalFile(data: try JSONEncoder().encode(value))
            filename = name
            exporting = true
        } catch { storageError = "Не удалось подготовить файл." }
    }

    private func importFile(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            if let template = try? decoder.decode(TrainingTemplate.self, from: data) {
                var updated = journal
                updated.templates.append(.init(name: template.name, exercises: template.exercises.map(\.templateCopy)))
                _ = save(updated)
            } else {
                pendingRestore = try JournalData.decodeJournal(data)
                confirmingRestore = true
            }
        } catch { storageError = "Не удалось импортировать файл." }
    }

    private func deleteDay() {
        let key = dayKey
        finishEditing()
        let deleted = DeletedDay(key: key, exercises: exercises, note: journal.notes[key],
                                 bodyMass: journal.bodyMassByDay?[key], completions: journal.completions(on: key))
        var updated = journal
        guard updated.currentWorkout?.day != key else { return }
        if updated.activeWorkout?.day == key { updated.activeWorkout = nil }
        updated.completedWorkouts?.removeAll { $0.day == key }
        updated.days[key] = nil
        updated.notes[key] = nil
        updated.bodyMassByDay?[key] = nil
        guard save(updated, replacingRecords: true) else { return }
        undoTimer?.cancel()
        undo = deleted
        undoTimer = Task { @MainActor in
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { undo = nil }
        }
    }

    private func restore(_ deleted: DeletedDay) {
        var updated = journal
        let exercises = deleted.exercises + (updated.days[deleted.key] ?? [])
        if !exercises.isEmpty { updated.days[deleted.key] = exercises }
        if !deleted.completions.isEmpty {
            guard updated.currentWorkout?.day != deleted.key,
                  updated.firstCompletion(on: deleted.key) == nil else { return }
            updated.completedWorkouts = (updated.completedWorkouts ?? []) + deleted.completions
        }
        if let snapshot = deleted.bodyMass {
            if updated.bodyMassByDay == nil { updated.bodyMassByDay = [:] }
            updated.bodyMassByDay?[deleted.key] = snapshot
        }
        if let note = deleted.note {
            updated.notes[deleted.key] = [note, updated.notes[deleted.key]].compactMap { $0 }.joined(separator: "\n")
        }
        if save(updated, replacingRecords: true) { undoTimer?.cancel(); undo = nil }
    }

    private func moveExercise(_ id: UUID, on key: String, by offset: Int) {
        var list = journal.days[key] ?? []
        guard let index = list.firstIndex(where: { $0.id == id }), list.indices.contains(index + offset) else { return }
        list.swapAt(index, index + offset)
        update(list, for: key)
    }

    private func changeDay(_ step: DayStep, animated: Bool = false) {
        finishEditing()
        date = step.applying(to: date)
        if animated && !reduceMotion {
            swipeStep = step
            swipeCount += 1
        }
    }

    private func dayArrow(_ step: DayStep, icon: String, label: String) -> some View {
        Button {
            changeDay(step)
        } label: {
            let arrow = Image(systemName: icon).frame(width: 44, height: 44)
            if usesFloatingWorkoutControls {
                arrow.contentShape(Rectangle())
            } else {
                arrow
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func editExercise(_ id: UUID, on key: String, _ edit: (inout Exercise) -> Void) {
        var list = journal.days[key] ?? []
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        edit(&list[index])
        update(list, for: key)
    }

    private func finishEditing() {
        if let focusedField { commitName(focusedField) }
        focusedField = nil
    }

    private func commitName(_ field: Field) {
        guard case .name(let day, let id) = field,
              let draft = nameDrafts.removeValue(forKey: field),
              var exercises = journal.days[day],
              let index = exercises.firstIndex(where: { $0.id == id }),
              exercises[index].rename(to: draft) else { return }
        update(exercises, for: day)
    }

    private func setField(_ field: WritableKeyPath<LiftSet, String>, set: LiftSet,
                          exerciseID: UUID, on key: String) -> Binding<String> {
        Binding {
            let current = journal.days[key]?.first { $0.id == exerciseID }?.sets.first { $0.id == set.id }
            return (current ?? set)[keyPath: field]
        } set: { value in
            var updated = journal
            guard var exercises = updated.days[key],
                  let exerciseIndex = exercises.firstIndex(where: { $0.id == exerciseID }),
                  let setIndex = exercises[exerciseIndex].sets.firstIndex(where: { $0.id == set.id }) else { return }
            exercises[exerciseIndex].sets[setIndex][keyPath: field] = value
            updated.days[key] = exercises
            _ = updated.captureBodyMass(on: key, comparedTo: journal, kilograms: bodyMassSettings.manualWeight)
            save(updated)
        }
    }

    private func exerciseCard(_ exercise: Exercise, on key: String) -> some View {
        let nameField = Field.name(day: key, exercise: exercise.id)
        let isCollapsed = exerciseCardCollapse.isCollapsed(exercise.id, on: key)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                MuscleGroupIcon(group: exercise.muscleGroup)
                if isCollapsed {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(exercise.name)
                            .font(.headline)
                        if !exercise.sets.isEmpty {
                            Text("Подходы: \(exercise.sets.count)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if exercise.bodyweight == true, let kilograms = journal.bodyMass(on: key) {
                            bodyMassCaption(kilograms)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    TextField("Название упражнения", text: Binding(
                        get: { nameDrafts[nameField] ?? journal.days[key]?.first { $0.id == exercise.id }?.name ?? exercise.name },
                        set: { value in
                            if journal.days[key]?.contains(where: { $0.id == exercise.id }) == true {
                                nameDrafts[nameField] = value
                            }
                        }
                    ))
                        .font(.headline)
                        .focused($focusedField, equals: nameField)
                        .submitLabel(.done)
                        .onSubmit(finishEditing)
                        .id(nameField)
                }
                Button {
                    if !isCollapsed {
                        if pendingFocus?.exerciseID == exercise.id { pendingFocus = nil }
                        if focusedField?.exerciseID == exercise.id { finishEditing() }
                    }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        exerciseCardCollapse.toggle(exercise.id, on: key)
                    }
                } label: {
                    Image(systemName: isCollapsed ? "chevron.down" : "chevron.up")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isCollapsed ? "Развернуть упражнение" : "Свернуть упражнение")
                Menu {
                    Button("История", systemImage: "chart.xyaxis.line") {
                        finishEditing()
                        historyExercise = journal.days[key]?.first { $0.id == exercise.id }
                    }
                    Button("Выше") { moveExercise(exercise.id, on: key, by: -1) }
                    Button("Ниже") { moveExercise(exercise.id, on: key, by: 1) }
                    Button("Удалить упражнение", role: .destructive) {
                        var updated = journal
                        updated.removeExercise(exercise.id, on: key)
                        guard save(updated) else { return }
                        nameDrafts.removeValue(forKey: nameField)
                        if focusedField?.exerciseID == exercise.id { focusedField = nil }
                        if pendingFocus?.exerciseID == exercise.id { pendingFocus = nil }
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Действия с упражнением")
            }
            if !isCollapsed {
                exerciseCardDetails(exercise, on: key)
            }
        }
        .padding(16)
        .background(panel, in: RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder private func exerciseCardDetails(_ exercise: Exercise, on key: String) -> some View {
        Toggle("С собственным весом", isOn: Binding(
            get: { exercise.bodyweight == true },
            set: { value in
                editExercise(exercise.id, on: key) { $0.bodyweight = value }
                if value, let focusedField, case .weight(let id, let set) = focusedField,
                   id == exercise.id, journal.days[key]?.first(where: { $0.id == id })?.bodyweight == true {
                    self.focusedField = .reps(exercise: id, set: set)
                }
            }
        )).font(.subheadline)
        if exercise.bodyweight == true, let kilograms = journal.bodyMass(on: key) {
            bodyMassCaption(kilograms)
        }
        if !exercise.sets.isEmpty {
            setsTable(exercise, on: key)
        }

        Button {
            let set = LiftSet()
            editExercise(exercise.id, on: key) { $0.sets.append(set) }
            guard let saved = journal.days[key]?.first(where: { $0.id == exercise.id }),
                  saved.sets.contains(where: { $0.id == set.id }) else { return }
            pendingFocus = firstField(in: saved, for: set)
        } label: {
            Label("Подход", systemImage: "plus").font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(accent)
    }

    private func bodyMassCaption(_ kilograms: Double) -> some View {
        Text("Вес тела · \(WorkoutBodyMass.display(kilograms)) кг")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func setsTable(_ exercise: Exercise, on key: String) -> some View {
        VStack(spacing: 12) {
            HStack {
                Text("№").frame(width: 28)
                if exercise.bodyweight != true {
                    Text("КГ").frame(maxWidth: .infinity, alignment: .leading)
                }
                Text("ПОВТОРЫ").frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 44, height: 1)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)

            ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { index, set in
                let number = index + 1
                let weight = Field.weight(exercise: exercise.id, set: set.id)
                let reps = Field.reps(exercise: exercise.id, set: set.id)
                HStack {
                    Text(number.formatted())
                        .foregroundStyle(.secondary)
                        .frame(width: 28)
                    if exercise.bodyweight != true {
                        numberField(setField(\.weight, set: set, exerciseID: exercise.id, on: key),
                                    field: weight, label: "Вес, подход \(number)", decimal: true)
                    }
                    numberField(setField(\.reps, set: set, exerciseID: exercise.id, on: key),
                                field: reps, label: "Повторы, подход \(number)", decimal: false)
                    Button(role: .destructive) {
                        editExercise(exercise.id, on: key) { $0.sets.removeAll { $0.id == set.id } }
                        let remaining = journal.days[key]?.first { $0.id == exercise.id }?.sets ?? []
                        if !remaining.contains(where: { $0.id == set.id }) {
                            if focusedField == weight || focusedField == reps { focusedField = nil }
                            if pendingFocus == weight || pendingFocus == reps { pendingFocus = nil }
                        }
                    } label: {
                        Image(systemName: "minus.circle").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Удалить подход \(number)")
                }
            }
        }
    }

    private func firstField(in exercise: Exercise, for set: LiftSet) -> Field {
        exercise.bodyweight == true
            ? .reps(exercise: exercise.id, set: set.id)
            : .weight(exercise: exercise.id, set: set.id)
    }

    private var nextField: Field? {
        guard let focusedField,
              let exercise = exercises.first(where: { $0.id == focusedField.exerciseID }) else { return nil }
        switch focusedField {
        case .name:
            return nil
        case .weight(let id, let set):
            return exercise.sets.contains(where: { $0.id == set }) ? .reps(exercise: id, set: set) : nil
        case .reps(_, let set):
            guard let index = exercise.sets.firstIndex(where: { $0.id == set }),
                  exercise.sets.indices.contains(index + 1) else { return nil }
            return firstField(in: exercise, for: exercise.sets[index + 1])
        }
    }

    private func advanceFocus() {
        if let nextField { focusedField = nextField }
        else { finishEditing() }
    }

    private func numberField(_ value: Binding<String>, field: Field, label: String, decimal: Bool) -> some View {
        TextField("—", text: value)
            .keyboardType(decimal ? .decimalPad : .numberPad)
            .focused($focusedField, equals: field)
            .submitLabel(focusedField == field && nextField != nil ? .next : .done)
            .onSubmit(advanceFocus)
            .font(.body.monospacedDigit())
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .background(background, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel(label)
            .id(field)
            .task(id: pendingFocus == field) {
                guard !Task.isCancelled, pendingFocus == field else { return }
                focusedField = field
                pendingFocus = nil
            }
    }

    private func load() {
        guard !storageReady else { return }
        do {
            let data = try Data(contentsOf: storageURL)
            journal = try JournalData.decodeJournal(data)
            if let session = journal.currentWorkout, let activeDate = JournalDay.date(for: session.day) {
                date = activeDate
            }
            storageReady = true
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            storageReady = true
        } catch {
            storageError = "Не удалось открыть журнал. Сохранённый файл оставлен на устройстве."
        }
    }

    private func update(_ exercises: [Exercise], for key: String) {
        guard storageReady else { return }
        var updated = journal
        updated.days[key] = exercises.isEmpty ? nil : exercises
        _ = save(updated)
    }

    private static let duplicateMessage = "Это упражнение уже есть в тренировке за этот день."

    @discardableResult private func save(_ updated: JournalData, reportError: Bool = true,
                                         replacingRecords: Bool = false) -> Bool {
        guard storageReady else { return false }
        guard replacingRecords || updated.isValidWorkoutUpdate(from: journal) else { return false }
        guard !updated.introducesDuplicates(comparedTo: journal) else {
            if reportError { storageError = Self.duplicateMessage }
            return false
        }
        do {
            try FileManager.default.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(updated).write(to: storageURL, options: .atomic)
            journal = updated
            return true
        } catch {
            if reportError { storageError = "Не удалось сохранить изменение. Попробуй ещё раз." }
            return false
        }
    }
}

@MainActor @Observable
private final class BodyMassSettings {
    private let defaults: UserDefaults
    private(set) var manualWeight: Double?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.double(forKey: "bodyMass.manualWeight")
        manualWeight = saved.isFinite && saved > 0 ? saved : nil
    }

    var summary: String {
        if let manualWeight { return "\(WorkoutBodyMass.display(manualWeight)) кг" }
        return "Не указан"
    }

    func setManualWeight(_ kilograms: Double?) {
        manualWeight = kilograms
        if let kilograms {
            defaults.set(kilograms, forKey: "bodyMass.manualWeight")
        } else {
            defaults.removeObject(forKey: "bodyMass.manualWeight")
        }
    }
}

private struct BodyMassSettingsView: View {
    let settings: BodyMassSettings
    @State private var draft: String

    init(settings: BodyMassSettings) {
        self.settings = settings
        _draft = State(initialValue: settings.manualWeight.map(WorkoutBodyMass.display) ?? "")
    }

    private var draftWeight: Double? { WorkoutBodyMass.parse(draft) }

    var body: some View {
        Form {
            Section("Текущий вес") {
                LabeledContent("Вес тела", value: settings.summary)
            }
            Section {
                TextField("Вес в кг, например 87,6", text: $draft)
                    .keyboardType(.decimalPad)
                    .accessibilityLabel("Вес тела в килограммах")
                Button("Сохранить вес", action: saveManualWeight)
                    .disabled(draftWeight == nil)
                if settings.manualWeight != nil {
                    Button("Очистить ручной вес", role: .destructive) {
                        settings.setManualWeight(nil)
                        draft = ""
                    }
                }
            } header: {
                Text("Ручной ввод")
            } footer: {
                if !draft.isEmpty, draftWeight == nil {
                    Text("Введите положительный вес. Можно использовать запятую или точку.")
                }
            }
        }
        .navigationTitle("Вес тела")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func saveManualWeight() {
        guard let draftWeight else { return }
        settings.setManualWeight(draftWeight)
        draft = WorkoutBodyMass.display(draftWeight)
    }
}

private struct ExerciseHistoryView: View {
    let history: ExerciseHistory
    let accent: Color
    @State private var selectedDate: Date?
    @State private var isJournalExpanded = false

    private let locale = Locale(identifier: "ru_RU")

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(history.bodyweight ? "Лучший подход" : "Ваш расчётный максимум на 1 повтор")
                        .font(.subheadline)
                    if let latest = history.latest {
                        Text(result(latest))
                            .font(.largeTitle.bold().monospacedDigit())
                        Text(details(latest))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(history.bodyweight
                             ? "Для графика нужен хотя бы один подход с повторами."
                             : "Для оценки нужен подход с положительным весом и 1–\(ExerciseHistory.maxEstimatedReps) повторами.")
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }

            if let latest = history.latest, let first = history.points.first {
                Section {
                    progressChart(first: first, latest: latest)
                    if let selectedPoint {
                        resultRow(selectedPoint)
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                } footer: {
                    if !history.bodyweight {
                        Text("Расчётный максимум на 1 повтор учитывает только подходы на 1–\(ExerciseHistory.maxEstimatedReps) повторов. Каждая точка — лучшая оценка за тренировочный день")
                    }
                }
            }

            if let record = history.record {
                Section("Личный рекорд") {
                    resultRow(record)
                }
            }

            Section {
                DisclosureGroup("Журнал подходов", isExpanded: $isJournalExpanded) {
                    if history.days.isEmpty {
                        Text("Пока нет записанных подходов")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(history.days.reversed()) { day in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(day.date.formatted(.dateTime.day().month(.wide).year().locale(locale)))
                                .font(.subheadline.weight(.semibold))
                            ForEach(Array(day.sets.enumerated()), id: \.offset) { index, set in
                                HStack {
                                    Text("Подход \(index + 1)")
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(approach(set, bodyMass: day.bodyMass))
                                        .monospacedDigit()
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }
            }
        }
    }

    private var selectedPoint: ExerciseHistory.Point? {
        guard let selectedDate else { return nil }
        return history.points.min {
            abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate))
        }
    }

    private func progressChart(first: ExerciseHistory.Point, latest: ExerciseHistory.Point) -> some View {
        let selection = selectedPoint
        let padding = max(43_200, latest.date.timeIntervalSince(first.date) * 0.04)
        let domain = first.date.addingTimeInterval(-padding)...latest.date.addingTimeInterval(padding)
        let unit = history.bodyweight ? "Повторы" : "кг"
        let axisFormat = Date.FormatStyle.dateTime.day().month(.abbreviated).locale(locale)
        return Chart(history.points) { point in
            if history.points.count > 1 {
                LineMark(x: .value("Дата", point.date), y: .value(unit, point.value))
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
            }
            PointMark(x: .value("Дата", point.date), y: .value(unit, point.value))
                .foregroundStyle(accent)
                .symbolSize(selection?.id == point.id ? 110 : 55)
                .accessibilityLabel(Text(details(point)))
                .accessibilityValue(Text(result(point)))
        }
        .chartXScale(domain: domain)
        .chartXAxis {
            if history.points.count == 1 {
                AxisMarks(values: [first.date]) {
                    AxisTick()
                    AxisValueLabel(format: axisFormat)
                }
            } else {
                AxisMarks(values: .automatic(desiredCount: 4)) {
                    AxisTick()
                    AxisValueLabel(format: axisFormat)
                }
            }
        }
        .chartYAxisLabel(unit)
        .chartXSelection(value: $selectedDate)
        .chartGesture { proxy in
            SpatialTapGesture().onEnded { tap in
                proxy.selectXValue(at: tap.location.x)
            }
        }
        .frame(height: 180)
    }

    private func resultRow(_ point: ExerciseHistory.Point) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(result(point))
                .font(.headline.monospacedDigit())
            Text(details(point))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func result(_ point: ExerciseHistory.Point) -> String {
        if history.bodyweight { return approach(point.source, bodyMass: point.bodyMass) }
        if Int(point.source.reps.trimmingCharacters(in: .whitespacesAndNewlines)) == 1 {
            return "\(point.source.weight.trimmingCharacters(in: .whitespacesAndNewlines)) кг"
        }
        return "≈\(point.value.formatted(.number.precision(.fractionLength(0)).locale(locale))) кг"
    }

    private func details(_ point: ExerciseHistory.Point) -> String {
        let date = point.date.formatted(.dateTime.day().month(.wide).year().locale(locale))
        return history.bodyweight ? date : "\(date) · \(approach(point.source))"
    }

    private func approach(_ set: LiftSet, bodyMass: Double? = nil) -> String {
        let reps = set.reps.trimmingCharacters(in: .whitespacesAndNewlines)
        let weight = set.weight.trimmingCharacters(in: .whitespacesAndNewlines)
        if history.bodyweight {
            let result = "\(reps.isEmpty ? "—" : reps) повт."
            if let bodyMass { return "\(result) · вес тела \(WorkoutBodyMass.display(bodyMass)) кг" }
            return result
        }
        return "\(weight.isEmpty ? "—" : weight) кг × \(reps.isEmpty ? "—" : reps)"
    }
}

private struct MuscleGroupIcon: View {
    let group: MuscleGroup

    var body: some View {
        Image(group.assetName)
            .renderingMode(.original)
            .resizable()
            .scaledToFit()
            .frame(width: 32, height: 32)
            .accessibilityHidden(true)
    }
}

private struct MuscleGroupMenuButton: UIViewRepresentable {
    @Binding var selection: MuscleGroup

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        button.showsMenuAsPrimaryAction = true
        button.isAccessibilityElement = true
        button.accessibilityLabel = "Группа мышц"
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        button.accessibilityValue = selection.rawValue
        // Supply original-color images directly to the system menu actions.
        let actions = MuscleGroup.allCases.map { group in
            let image = UIImage(named: group.assetName)?
                .preparingThumbnail(of: CGSize(width: 28, height: 28))?
                .withRenderingMode(.alwaysOriginal)
            return UIAction(title: group.rawValue, image: image, state: group == selection ? .on : .off) { _ in
                selection = group
            }
        }
        button.menu = UIMenu(options: .singleSelection, children: actions)
    }
}

struct ExerciseEntry: View {
    let catalog: ExerciseCatalog
    let accent: Color
    let add: (ExerciseSuggestion) -> String?
    @State private var name = ""
    @State private var muscle = MuscleGroup.chest
    @State private var bodyweight = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    private var entered: ExerciseSuggestion {
        ExerciseSuggestion(name: name, bodyweight: bodyweight, muscle: muscle.rawValue)
    }

    private func choices(_ items: [ExerciseSuggestion]) -> some View {
        ForEach(items) { item in
            Button {
                error = add(item)
            } label: {
                HStack(spacing: 12) {
                    MuscleGroupIcon(group: item.muscle.flatMap(MuscleGroup.init(rawValue:)) ?? .other)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                        if item.bodyweight {
                            Text("С собственным весом")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "plus")
                        .foregroundStyle(accent)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    var body: some View {
        let results = catalog.suggestions(for: name, group: muscle)
        NavigationStack {
            Form {
                TextField("Название или поиск", text: $name)
                    .submitLabel(.done)
                    .onSubmit { error = add(entered) }
                muscleGroupMenu
                Toggle("С собственным весом", isOn: $bodyweight)
                if !results.used.isEmpty {
                    Section(entered.id.isEmpty ? "Недавние" : "Из моих тренировок") {
                        choices(results.used)
                    }
                }
                if !results.standard.isEmpty {
                    Section("Стандартные упражнения") {
                        choices(results.standard)
                    }
                }
            }
            .navigationTitle("Упражнение")
            .navigationBarTitleDisplayMode(.inline)
            .alert("Упражнение", isPresented: Binding(
                get: { error != nil },
                set: { if !$0 { error = nil } }
            )) {
                Button("OK") { error = nil }
            } message: {
                Text(error ?? "")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                        .foregroundStyle(accent)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Добавить") { error = add(entered) }
                        .foregroundStyle(entered.id.isEmpty ? Color.secondary : accent)
                        .disabled(entered.id.isEmpty)
                }
            }
        }
        .tint(accent)
    }

    private var muscleGroupMenu: some View {
        HStack {
            Text("Группа мышц")
            Spacer()
            MuscleGroupIcon(group: muscle)
            Text(muscle.rawValue)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(.primary)
        .frame(minHeight: 44)
        .accessibilityHidden(true)
        .overlay {
            MuscleGroupMenuButton(selection: $muscle)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct DaySlide: ViewModifier {
    let step: DayStep
    let trigger: Int

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: CGFloat.zero, trigger: trigger) { view, x in
            view.offset(x: x)
        } keyframes: { _ in
            MoveKeyframe(CGFloat(step.rawValue) * 32)
            CubicKeyframe(0, duration: 0.18)
        }
    }
}

// A discrete observer on the workout scroll view leaves its pan and control gestures intact.
// Observe the viewport rather than just the cards so empty days can be swiped too.
private struct WorkoutSwipeObserver: UIViewRepresentable {
    let enabled: Bool
    let onSwipe: (DayStep) -> Void

    func makeUIView(context: Context) -> Marker {
        let marker = Marker()
        marker.isUserInteractionEnabled = false
        return marker
    }

    func updateUIView(_ marker: Marker, context: Context) {
        marker.onSwipe = onSwipe
        marker.swipe.isEnabled = enabled
    }

    final class Marker: UIView {
        var onSwipe: ((DayStep) -> Void)?
        lazy var swipe: Recognizer = {
            let recognizer = Recognizer(target: self, action: #selector(recognized))
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesEnded = false
            return recognizer
        }()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            swipe.view?.removeGestureRecognizer(swipe)
            guard window != nil else { return }
            var parent = superview
            while let view = parent {
                if let scroll = view as? UIScrollView {
                    scroll.addGestureRecognizer(swipe)
                    return
                }
                parent = view.superview
            }
        }

        @objc private func recognized() {
            if let step = swipe.step { onSwipe?(step) }
        }
    }

    final class Recognizer: UIGestureRecognizer {
        private var path: DaySwipe?
        private(set) var step: DayStep?

        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard path == nil, touches.count == 1, let touch = touches.first,
                  let window = view?.window else { state = .failed; return }
            var hit = touch.view
            while let candidate = hit, candidate !== view {
                if candidate is UIControl || candidate is UITextInput { state = .failed; return }
                hit = candidate.superview
            }
            path = DaySwipe(start: touch.location(in: window), width: window.bounds.width)
            if path == nil { state = .failed }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let touch = touches.first, path?.track(touch.location(in: nil)) == true else {
                state = .failed
                return
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let touch = touches.first else { state = .failed; return }
            step = path?.finish(at: touch.location(in: nil))
            state = step == nil ? .failed : .recognized
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
            state = .failed
        }

        override func reset() {
            super.reset()
            path = nil
            step = nil
        }
    }
}

private struct WorkoutTimeEditor: View {
    let workout: CompletedWorkout
    let save: (Date, Date) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var start: Date
    @State private var end: Date
    @State private var error: String?

    init(workout: CompletedWorkout, save: @escaping (Date, Date) throws -> Void) {
        self.workout = workout
        self.save = save
        _start = State(initialValue: workout.startedAt)
        _end = State(initialValue: workout.endedAt)
    }

    var body: some View {
        let unchanged = start == workout.startedAt && end == workout.endedAt
        let preview = unchanged ? workout : workout.retimed(start: start, end: end)
        NavigationStack {
            Form {
                Section {
                    DatePicker("Начало", selection: $start, displayedComponents: [.date, .hourAndMinute])
                    DatePicker("Окончание", selection: $end, displayedComponents: [.date, .hourAndMinute])
                    if let preview {
                        LabeledContent("Длительность", value: preview.durationText)
                            .monospacedDigit()
                    } else {
                        Text("Окончание должно быть позже начала. Если тренировка закончилась после полуночи, выберите следующий день.")
                            .foregroundStyle(.red)
                    }
                } footer: {
                    if workout.endedAt.timeIntervalSince(workout.startedAt) - workout.duration > 0.5 {
                        Text("После правки длительность равна всему указанному интервалу без вычета прежних пауз.")
                    }
                }
            }
            .navigationTitle("Изменить время")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        do {
                            try save(start, end)
                            dismiss()
                        } catch let failure {
                            error = failure.localizedDescription
                        }
                    }
                    .disabled(preview == nil || preview == workout)
                }
            }
            .alert(error ?? "", isPresented: Binding(
                get: { error != nil },
                set: { if !$0 { error = nil } }
            )) {
                Button("OK") { error = nil }
            }
        }
    }
}

private struct WorkoutCalendar: UIViewRepresentable {
    @Binding var date: Date
    let workoutDays: Set<String>

    func makeCoordinator() -> Coordinator {
        Coordinator(date: $date, workoutDays: workoutDays)
    }

    func makeUIView(context: Context) -> UICalendarView {
        let view = UICalendarView()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ru_RU")
        calendar.firstWeekday = 2
        view.calendar = calendar
        view.locale = Locale(identifier: "ru_RU")
        view.delegate = context.coordinator
        let selection = UICalendarSelectionSingleDate(delegate: context.coordinator)
        view.selectionBehavior = selection
        let initial = calendar.dateComponents([.year, .month, .day], from: date)
        view.setVisibleDateComponents(initial, animated: false)
        selection.setSelected(initial, animated: false)
        return view
    }

    func updateUIView(_ view: UICalendarView, context: Context) {
        let coordinator = context.coordinator
        let changed = coordinator.workoutDays.symmetricDifference(workoutDays)
        coordinator.workoutDays = workoutDays
        if !changed.isEmpty {
            let dates = changed.compactMap { JournalDay.date(for: $0) }.map {
                view.calendar.dateComponents([.year, .month, .day], from: $0)
            }
            view.reloadDecorations(forDateComponents: dates, animated: false)
        }
    }

    final class Coordinator: NSObject, UICalendarViewDelegate, UICalendarSelectionSingleDateDelegate {
        @Binding var date: Date
        var workoutDays: Set<String>

        init(date: Binding<Date>, workoutDays: Set<String>) {
            _date = date
            self.workoutDays = workoutDays
        }

        func dateSelection(_ selection: UICalendarSelectionSingleDate, canSelectDate components: DateComponents?) -> Bool {
            components != nil
        }

        func dateSelection(_ selection: UICalendarSelectionSingleDate, didSelectDate components: DateComponents?) {
            guard let components, let selected = Calendar(identifier: .gregorian).date(from: components) else { return }
            date = selected
        }

        func calendarView(_ calendarView: UICalendarView,
                          decorationFor components: DateComponents) -> UICalendarView.Decoration? {
            guard let date = calendarView.calendar.date(from: components),
                  workoutDays.contains(JournalDay.key(for: date)) else { return nil }
            // Keep the dot green even when UIKit changes the selected cell's tint.
            return .customView {
                let dot = UIView(frame: CGRect(x: 0, y: 0, width: 7, height: 7))
                dot.widthAnchor.constraint(equalToConstant: 7).isActive = true
                dot.heightAnchor.constraint(equalToConstant: 7).isActive = true
                dot.backgroundColor = .systemGreen
                dot.layer.cornerRadius = 3.5
                dot.layer.borderWidth = 1
                dot.layer.borderColor = UIColor.black.withAlphaComponent(0.6).cgColor
                return dot
            }
        }
    }
}

private struct WorkoutControl: View {
    let session: WorkoutSession?
    let toggle: () -> Void
    let finish: (UUID) -> Void
    private let holdDuration = 1.0
    @GestureState private var holding = false

    private var running: Bool { session?.runningSince != nil }

    var body: some View {
        if let session {
            button
                .overlay {
                    // One recognizer owns the touch through release, even after a successful hold.
                    Capsule()
                        .trim(from: 0, to: holding ? 1 : 0)
                        .stroke(Color.white, lineWidth: 3)
                        .animation(holding ? .linear(duration: holdDuration) : nil, value: holding)
                        .contentShape(Capsule())
                        .gesture(
                            LongPressGesture(minimumDuration: holdDuration)
                                .updating($holding) { pressing, state, _ in state = pressing }
                                .exclusively(before: TapGesture())
                                .onEnded { result in
                                    switch result {
                                    case .first: finish(session.id)
                                    case .second: toggle()
                                    }
                                }
                        )
                        .accessibilityHidden(true)
                }
                .accessibilityLabel(running ? "Приостановить тренировку" : "Продолжить тренировку")
                .accessibilityHint("Удерживайте, чтобы завершить и сохранить тренировку")
                .accessibilityAction(named: "Завершить тренировку") { finish(session.id) }
        } else {
            button.accessibilityLabel("Начать тренировку")
        }
    }

    @ViewBuilder private var button: some View {
        let control = Button(action: toggle) {
            Group {
                if let session {
                    VStack(spacing: 2) {
                        HStack(spacing: 5) {
                            Image(systemName: running ? "pause.fill" : "play.fill")
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                let seconds = Int(session.elapsed(at: context.date))
                                Text(String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60))
                                    .monospacedDigit()
                            }
                        }
                        Label("Завершить · держать 1 с", systemImage: "hand.tap")
                            .font(.caption.weight(.medium))
                    }
                } else {
                    Label("Начать тренировку", systemImage: "play.fill")
                }
            }
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonBorderShape(.capsule)
        if #available(iOS 26.0, *) {
            control.buttonStyle(.glassProminent)
        } else {
            control.buttonStyle(.borderedProminent)
        }
    }
}
