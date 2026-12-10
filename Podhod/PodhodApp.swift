import SwiftUI
import Charts
import UniformTypeIdentifiers
import UIKit
import HealthKit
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

struct LiftSet: Codable, Identifiable {
    var id = UUID()
    var weight = ""
    var reps = ""
}

struct Exercise: Codable, Identifiable {
    var id = UUID()
    var name: String
    var sets: [LiftSet] = []
    var bodyweight: Bool? = nil
    var muscle: String? = nil

    var muscleGroup: MuscleGroup {
        muscle.flatMap(MuscleGroup.init(rawValue:)) ?? .other
    }

    var nameKey: String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "ru_RU"))
    }

    var templateCopy: Exercise {
        Exercise(name: name, bodyweight: bodyweight, muscle: muscle)
    }
}

struct TrainingTemplate: Codable, Identifiable {
    var id = UUID()
    var name: String
    var exercises: [Exercise]
}

struct WorkoutBodyMass: Codable {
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

struct JournalData: Codable {
    var days: [String: [Exercise]] = [:]
    var notes: [String: String] = [:]
    var templates: [TrainingTemplate] = []
    // Optional for backups and journals created before per-workout weight was added.
    var bodyMassByDay: [String: WorkoutBodyMass]?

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

    mutating func completeBodyMass(_ kilograms: Double, on day: String, captureID: UUID) -> Bool {
        guard bodyMassByDay?[day]?.id == captureID, bodyMass(on: day) == nil,
              kilograms.isFinite, kilograms > 0 else { return false }
        bodyMassByDay?[day]?.kilograms = kilograms
        return true
    }

    mutating func removeExercise(_ id: UUID, on day: String) {
        guard let remaining = days[day]?.filter({ $0.id != id }) else { return }
        days[day] = remaining.isEmpty ? nil : remaining
        if remaining.isEmpty { bodyMassByDay?[day] = nil }
    }

    func introducesDuplicates(comparedTo previous: JournalData) -> Bool {
        for (day, exercises) in days {
            let old = previous.days[day] ?? []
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
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"

        days = journal.days.keys.sorted().compactMap { key in
            let sets = journal.days[key, default: []].filter {
                $0.nameKey == nameKey && ($0.bodyweight == true) == bodyweight
            }.flatMap(\.sets).filter {
                !$0.reps.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                (!bodyweight && !$0.weight.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            guard !sets.isEmpty, let date = formatter.date(from: key) else { return nil }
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
        case calendar, exercise, templates, newTemplate, note, history, settings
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
    @State private var sheet: Sheet?
    @State private var name = ""
    @State private var journal = JournalData()
    @State private var templateName = ""
    @State private var activeExercise: Exercise?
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
    @State private var addExerciseButtonHeight: CGFloat = 0
    @State private var pinnedControlsHeight: CGFloat = 48
    @State private var workoutHeaderOffset: CGFloat = 58
    @State private var workoutViewportHeight: CGFloat = 0
    @State private var exerciseCardCollapse = ExerciseCardCollapseState()
    @State private var bodyMassSettings = BodyMassSettings()
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var focusedField: Field?

    private let accent = Color(red: 0.78, green: 0.92, blue: 0.53)
    private let background = Color(red: 0.07, green: 0.08, blue: 0.07)
    private let panel = Color(red: 0.13, green: 0.14, blue: 0.12)

    private var dayKey: String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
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

    private var showsAddExerciseButton: Bool { focusedField == nil }

    var body: some View {
        NavigationStack {
            workoutScroll
            .scrollDismissesKeyboard(.interactively)
            .background(background)
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .top) {
                pinnedWorkoutControls
                    .padding(.top, 4)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        pinnedControlsHeight = $0
                    }
                    .offset(y: workoutHeaderOffset)
            }
            .overlay(alignment: .bottom) {
                if usesFloatingWorkoutControls, showsAddExerciseButton {
                    addExerciseButton
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                            addExerciseButtonHeight = $0
                        }
                }
            }
            .safeAreaInset(edge: .bottom,
                           spacing: usesFloatingWorkoutControls && undo == nil ? 0 : nil) {
                if let undo {
                    HStack {
                        Text("Тренировка удалена")
                        Spacer()
                        Button("Отменить") { restore(undo) }
                    }.padding().background(panel)
                }
                if !usesFloatingWorkoutControls, showsAddExerciseButton {
                    addExerciseButton
                        .background(background)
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
        .sheet(item: $sheet, onDismiss: {
            let action = afterSheetDismiss
            afterSheetDismiss = nil
            action?()
        }) { item in
            sheetContent(item)
        }
        .task { load() }
        .task(id: scenePhase) {
            if scenePhase == .active, bodyMassSettings.source == .health {
                await bodyMassSettings.refreshHealth()
            }
        }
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
                        _ = save(pendingRestore)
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

    private var addExerciseButton: some View {
        let label = Label("Упражнение", systemImage: "plus")
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 52)
        let openExerciseForm = {
            name = ""
            sheet = .exercise
        }

        return Group {
            if #available(iOS 26.0, *) {
                Button(action: openExerciseForm) {
                    label.foregroundStyle(accent)
                }
                .buttonStyle(.glass)
            } else {
                Button(action: openExerciseForm) {
                    label
                        .foregroundStyle(.black)
                        .background(accent, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }
        }
        .disabled(!storageReady)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    private var workoutScroll: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 0) {
                        workoutBrandRow
                            .padding(.bottom, 10)
                            .onGeometryChange(for: CGFloat.self) {
                                max(0, $0.frame(in: .named(WorkoutScrollTarget.viewport)).maxY)
                            } action: {
                                workoutHeaderOffset = $0
                            }
                        Color.clear.frame(height: pinnedControlsHeight)
                            .accessibilityHidden(true)
                    }
                    workoutEntries
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 20)
                .padding(.bottom, usesFloatingWorkoutControls && showsAddExerciseButton ? addExerciseButtonHeight : 0)
                .id(WorkoutScrollTarget.top)
            }
            .coordinateSpace(name: WorkoutScrollTarget.viewport)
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

    private enum WorkoutScrollTarget: Hashable { case top, viewport }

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
            DatePicker("Дата тренировки", selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .padding(20)
                .safeAreaInset(edge: .bottom) {
                    Button("Готово") { sheet = nil }
                        .padding()
                }
                .presentationDetents([.medium, .large])
        case .exercise:
            ExerciseEntry(name: $name, accent: accent) { muscle, bodyweight in
                let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { return nil }
                let candidate = Exercise(name: title, bodyweight: bodyweight, muscle: muscle)
                var updated = journal
                updated.days[dayKey, default: []].append(candidate)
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
        case .history:
            if let activeExercise { history(activeExercise) }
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
            dayArrow(-1, icon: "chevron.left", label: "Предыдущий день")
            Button(action: openCalendar) {
                Text(date.formatted(dateFormat))
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .frame(minWidth: 80, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(date.formatted(dateFormat.year()))
            .accessibilityHint("Открывает календарь")
            dayArrow(1, icon: "chevron.right", label: "Следующий день")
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
    }

    private var dayMenu: some View {
        Menu {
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
            .disabled(exercises.isEmpty && journal.notes[dayKey] == nil)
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
                pendingRestore = try decoder.decode(JournalData.self, from: data)
                confirmingRestore = true
            }
        } catch { storageError = "Не удалось импортировать файл." }
    }

    private func deleteDay() {
        let key = dayKey
        finishEditing()
        let deleted = DeletedDay(key: key, exercises: exercises, note: journal.notes[key],
                                 bodyMass: journal.bodyMassByDay?[key])
        var updated = journal
        updated.days[key] = nil
        updated.notes[key] = nil
        updated.bodyMassByDay?[key] = nil
        guard save(updated) else { return }
        undoTimer?.cancel()
        undo = deleted
        undoTimer = Task { @MainActor in
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { undo = nil }
        }
    }

    private func restore(_ deleted: DeletedDay) {
        var updated = journal
        updated.days[deleted.key] = deleted.exercises + (updated.days[deleted.key] ?? [])
        if let snapshot = deleted.bodyMass {
            if updated.bodyMassByDay == nil { updated.bodyMassByDay = [:] }
            updated.bodyMassByDay?[deleted.key] = snapshot
        }
        if let note = deleted.note {
            updated.notes[deleted.key] = [note, updated.notes[deleted.key]].compactMap { $0 }.joined(separator: "\n")
        }
        if save(updated) { undoTimer?.cancel(); undo = nil }
    }

    private func history(_ exercise: Exercise) -> some View {
        sheetPage(exercise.name) {
            ExerciseHistoryView(history: ExerciseHistory(exercise: exercise, journal: journal), accent: accent)
        }
    }

    private func moveExercise(_ id: UUID, on key: String, by offset: Int) {
        var list = journal.days[key] ?? []
        guard let index = list.firstIndex(where: { $0.id == id }), list.indices.contains(index + offset) else { return }
        list.swapAt(index, index + offset)
        update(list, for: key)
    }

    private func dayArrow(_ step: Int, icon: String, label: String) -> some View {
        Button {
            finishEditing()
            date = Calendar.current.date(byAdding: .day, value: step, to: date) ?? date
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
              let current = journal.days[day]?.first(where: { $0.id == id }) else { return }
        let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != current.name else { return }
        editExercise(id, on: day) { $0.name = title }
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
            let source = bodyMassSettings.source
            let captureID = updated.captureBodyMass(on: key, comparedTo: journal,
                                                     kilograms: source == .manual ? bodyMassSettings.manualWeight : nil)
            guard save(updated), source == .health, let captureID else { return }
            Task {
                guard let kilograms = await bodyMassSettings.refreshHealth() else { return }
                var latest = journal
                if latest.completeBodyMass(kilograms, on: key, captureID: captureID) {
                    save(latest)
                }
            }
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
                    Button("История") {
                        finishEditing()
                        activeExercise = journal.days[key]?.first { $0.id == exercise.id }
                        if activeExercise != nil { sheet = .history }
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
                        if activeExercise?.id == exercise.id { activeExercise = nil }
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
            let decoder = JSONDecoder()
            if let current = try? decoder.decode(JournalData.self, from: data) {
                journal = current
            } else {
                journal.days = try decoder.decode([String: [Exercise]].self, from: data)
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

    @discardableResult private func save(_ updated: JournalData, reportError: Bool = true) -> Bool {
        guard storageReady else { return false }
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
    enum Source: String, CaseIterable {
        case manual, health

        var title: String {
            switch self {
            case .manual: "Вручную"
            case .health: "Из Apple Здоровья"
            }
        }
    }

    struct Measurement {
        let kilograms: Double
        let date: Date
    }

    enum HealthStatus {
        case idle, loading, unavailable, noMeasurement, failed
        case measurement(Measurement)
    }

    private let store = HKHealthStore()
    private let defaults: UserDefaults
    private var refreshID = UUID()
    private(set) var source: Source
    private(set) var manualWeight: Double?
    private(set) var healthStatus: HealthStatus = .idle

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        source = defaults.string(forKey: "bodyMass.source").flatMap(Source.init(rawValue:)) ?? .manual
        let saved = defaults.double(forKey: "bodyMass.manualWeight")
        manualWeight = saved.isFinite && saved > 0 ? saved : nil
    }

    var summary: String {
        switch source {
        case .manual:
            if let manualWeight { return "\(WorkoutBodyMass.display(manualWeight)) кг" }
        case .health:
            if case .measurement(let measurement) = healthStatus {
                return "\(WorkoutBodyMass.display(measurement.kilograms)) кг"
            }
        }
        return "Не указан"
    }

    func select(_ source: Source) {
        self.source = source
        defaults.set(source.rawValue, forKey: "bodyMass.source")
        refreshID = UUID()
        healthStatus = .idle
    }

    func setManualWeight(_ kilograms: Double?) {
        manualWeight = kilograms
        if let kilograms {
            defaults.set(kilograms, forKey: "bodyMass.manualWeight")
        } else {
            defaults.removeObject(forKey: "bodyMass.manualWeight")
        }
    }

    func requestHealthAccess() async {
        guard source == .health else { return }
        guard HKHealthStore.isHealthDataAvailable(),
              let type = HKObjectType.quantityType(forIdentifier: .bodyMass) else {
            healthStatus = .unavailable
            return
        }
        let requestID = UUID()
        refreshID = requestID
        healthStatus = .loading
        do {
            // HealthKit intentionally does not expose whether individual read permissions were granted.
            try await store.requestAuthorization(toShare: [], read: [type])
            if source == .health { await refreshHealth() }
        } catch {
            if refreshID == requestID, source == .health { healthStatus = .failed }
        }
    }

    @discardableResult
    func refreshHealth() async -> Double? {
        let requestID = UUID()
        refreshID = requestID
        if source == .health { healthStatus = .loading }
        let status = await readLatestHealthMass()
        if !Task.isCancelled, refreshID == requestID, source == .health {
            healthStatus = status
        }
        if case .measurement(let measurement) = status { return measurement.kilograms }
        return nil
    }

    private func readLatestHealthMass() async -> HealthStatus {
        guard HKHealthStore.isHealthDataAvailable(),
              let type = HKObjectType.quantityType(forIdentifier: .bodyMass) else { return .unavailable }
        let predicate = HKQuery.predicateForSamples(withStart: nil, end: Date(), options: .strictEndDate)
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\HKQuantitySample.endDate, order: .reverse)],
            limit: 1
        )
        do {
            guard let sample = try await query.result(for: store).first else { return .noMeasurement }
            let kilograms = sample.quantity.doubleValue(for: .gramUnit(with: .kilo))
            guard kilograms.isFinite, kilograms > 0 else { return .noMeasurement }
            return .measurement(Measurement(kilograms: kilograms, date: sample.endDate))
        } catch {
            return .failed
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

    private var isLoading: Bool {
        if case .loading = settings.healthStatus { return true }
        return false
    }

    var body: some View {
        Form {
            Section("Текущий вес") {
                LabeledContent("Вес тела", value: settings.summary)
                LabeledContent("Источник", value: settings.source.title)
                if settings.source == .health, case .measurement(let measurement) = settings.healthStatus {
                    LabeledContent("Дата замера", value: measurement.date.formatted(
                        .dateTime.day().month(.wide).year().locale(Locale(identifier: "ru_RU"))
                    ))
                }
            }
            Section("Источник веса тела") {
                Picker("Источник", selection: Binding(
                    get: { settings.source },
                    set: { source in
                        settings.select(source)
                        if source == .health { Task { await settings.requestHealthAccess() } }
                    }
                )) {
                    ForEach(BodyMassSettings.Source.allCases, id: \.self) { source in
                        Text(source.title).tag(source)
                    }
                }
            }
            if settings.source == .manual {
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
            } else {
                Section("Apple Здоровье") {
                    healthStatus
                    Button("Запросить доступ к весу тела") {
                        Task { await settings.requestHealthAccess() }
                    }
                    .disabled(isLoading)
                    if case .measurement = settings.healthStatus {
                        Button("Обновить замер") { Task { await settings.refreshHealth() } }
                    } else {
                        Button("Ввести вес вручную") { settings.select(.manual) }
                    }
                }
            }
        }
        .navigationTitle("Вес тела")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if settings.source == .health { await settings.refreshHealth() }
        }
    }

    @ViewBuilder private var healthStatus: some View {
        switch settings.healthStatus {
        case .idle, .loading:
            ProgressView("Получение замера…")
        case .unavailable:
            Text("Чтение из «Здоровья» недоступно на этом устройстве. Укажите вес вручную.")
                .foregroundStyle(.secondary)
        case .noMeasurement:
            Text("Нет доступного замера веса тела. Проверьте записи и разрешение на чтение в «Здоровье» или укажите вес вручную.")
                .foregroundStyle(.secondary)
        case .failed:
            Text("Не удалось прочитать вес. Проверьте доступ в «Здоровье» или укажите вес вручную.")
                .foregroundStyle(.secondary)
        case .measurement:
            EmptyView()
        }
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
    @Binding var name: String
    let accent: Color
    let add: (String, Bool) -> String?
    @State private var muscle = MuscleGroup.chest
    @State private var bodyweight = false
    @State private var error: String?
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    private var canAdd: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Например, присед", text: $name)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit { error = add(muscle.rawValue, bodyweight) }
                muscleGroupMenu
                Toggle("С собственным весом", isOn: $bodyweight)
                Section("Стандартные упражнения") {
                    let suggestions = muscle.suggestions
                    ForEach(suggestions.indices, id: \.self) { index in
                        let suggestion = suggestions[index]
                        Button {
                            name = suggestion.name
                            bodyweight = suggestion.bodyweight
                            error = add(muscle.rawValue, bodyweight)
                        } label: {
                            Text(suggestion.name)
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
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
                    Button("Добавить") { error = add(muscle.rawValue, bodyweight) }
                        .foregroundStyle(canAdd ? accent : Color.secondary)
                        .disabled(!canAdd)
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
