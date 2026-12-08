import SwiftUI
import Charts
import UniformTypeIdentifiers

enum MuscleGroup: String, CaseIterable {
    case chest = "Грудь"
    case back = "Спина"
    case legs = "Ноги"
    case shoulders = "Плечи"
    case arms = "Руки"
    case core = "Кор"
    case other = "Другое"

    var icon: String {
        switch self {
        case .chest: "figure.strengthtraining.traditional"
        case .back: "figure.rower"
        case .legs: "figure.walk"
        case .shoulders: "figure.cooldown"
        case .arms: "figure.boxing"
        case .core: "figure.core.training"
        case .other: "dumbbell"
        }
    }

    var suggestions: [(name: String, bodyweight: Bool)] {
        let entries: [(name: String, bodyweight: Bool)]
        switch self {
        case .chest:
            entries = [("Жим штанги лёжа", false), ("Жим гантелей на наклонной скамье", false),
                       ("Отжимания от пола", true), ("Сведение рук в кроссовере", false),
                       ("Отжимания на брусьях", true)]
        case .back:
            entries = [("Подтягивания", true), ("Тяга штанги в наклоне", false),
                       ("Тяга верхнего блока", false), ("Тяга горизонтального блока", false),
                       ("Гиперэкстензия", true)]
        case .legs:
            entries = [("Приседания со штангой", false), ("Жим ногами", false),
                       ("Румынская тяга", false), ("Выпады с гантелями", false),
                       ("Подъём на носки в тренажёре", false)]
        case .shoulders:
            entries = [("Жим гантелей стоя", false), ("Разведения гантелей в стороны", false),
                       ("Обратные разведения в тренажёре", false), ("Подъём гантелей перед собой", false),
                       ("Тяга каната к лицу", false)]
        case .arms:
            entries = [("Подъём штанги на бицепс", false), ("Молотковые сгибания", false),
                       ("Сгибания на скамье Скотта", false), ("Разгибания рук на блоке", false),
                       ("Французский жим", false)]
        case .core:
            entries = [("Скручивания", true), ("Обратные скручивания", true),
                       ("Подъём коленей в висе", true), ("Альпинист", true),
                       ("Дровосек на блоке", false)]
        case .other:
            entries = [("Фермерская прогулка", false), ("Бёрпи", true),
                       ("Махи гирей", false), ("Толчок гантелей из приседа", false),
                       ("Становая тяга", false)]
        }
        return entries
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

    var group: MuscleGroup { muscle.flatMap(MuscleGroup.init(rawValue:)) ?? .other }

    var templateCopy: Exercise {
        Exercise(name: name, bodyweight: bodyweight, muscle: muscle)
    }
}

struct TrainingTemplate: Codable, Identifiable {
    var id = UUID()
    var name: String
    var exercises: [Exercise]
}

struct JournalData: Codable {
    var days: [String: [Exercise]] = [:]
    var notes: [String: String] = [:]
    var templates: [TrainingTemplate] = []

    static func nameKey(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
            .replacingOccurrences(of: "ё", with: "е")
    }

    func firstDuplicate(in incoming: [Exercise], on day: String) -> Exercise? {
        var names = Set(days[day, default: []].map { Self.nameKey($0.name) })
        return incoming.first { !names.insert(Self.nameKey($0.name)).inserted }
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
        case calendar, exercise, templates, note, history, settings
        var id: String { rawValue }
    }

    private struct ExerciseLocation: Hashable {
        var day: String
        var id: UUID
    }

    @State private var date = Date()
    @State private var sheet: Sheet?
    @State private var name = ""
    @State private var journal = JournalData()
    @State private var templateName = ""
    @State private var namingTemplate = false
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
    @State private var entryError: String?
    @State private var nameDrafts: [ExerciseLocation: String] = [:]
    @FocusState private var editing: Bool
    @FocusState private var focusedName: ExerciseLocation?

    private let accent = Color(red: 0.78, green: 0.92, blue: 0.53)
    private let background = Color(red: 0.07, green: 0.08, blue: 0.07)
    private let panel = Color(red: 0.13, green: 0.14, blue: 0.12)

    private var dayKey: String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private var exercises: [Exercise] { journal.days[dayKey, default: []] }

    private var previousDay: String? {
        journal.days.keys.filter { $0 < dayKey }.max()
    }

    private var storageURL: URL {
        URL.applicationSupportDirectory.appending(path: "workouts.json")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    dateBar
                    if exercises.isEmpty {
                        Button {
                            if let previousDay, let previous = journal.days[previousDay] {
                                storageError = appendExercises(previous.map(\.templateCopy), on: dayKey)
                            }
                        } label: {
                            Label("Повторить прошлую тренировку", systemImage: "doc.on.doc")
                                .font(.subheadline)
                        }
                        .buttonStyle(.plain)
                        .padding(.vertical, 12)
                        .disabled(previousDay == nil || !storageReady)
                        .opacity(previousDay == nil ? 0 : 1)
                    }
                    if let note = journal.notes[dayKey], !note.isEmpty {
                        Button { sheet = .note } label: {
                            Label(note, systemImage: "note.text")
                        }.buttonStyle(.plain)
                    }
                    ForEach(exercises) { exercise in
                        exerciseCard(exercise, on: dayKey)
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(background)
            .navigationTitle("Подход")
            .safeAreaInset(edge: .bottom) {
                if let undo {
                    HStack {
                        Text("Тренировка удалена")
                        Spacer()
                        Button("Отменить") { restore(undo) }
                    }.padding().background(panel)
                }
                if !editing && focusedName == nil {
                    Button {
                        name = ""
                        entryError = nil
                        sheet = .exercise
                    } label: {
                        Label("Упражнение", systemImage: "plus")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .foregroundStyle(.black)
                            .background(accent, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .disabled(!storageReady)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .background(background)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { sheet = .settings } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Настройки")
                        .disabled(!storageReady)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") { finishEditing() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(accent)
        .environment(\.locale, Locale(identifier: "ru_RU"))
        .onChange(of: focusedName) { previous, _ in
            if let previous { commitName(at: previous) }
        }
        .sheet(item: $sheet, onDismiss: {
            let action = afterSheetDismiss
            afterSheetDismiss = nil
            action?()
        }) { item in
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
                ExerciseEntry(name: $name, error: $entryError) { group, bodyweight in
                    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !title.isEmpty else { return }
                    entryError = appendExercises(
                        [Exercise(name: title, bodyweight: bodyweight, muscle: group.rawValue)], on: dayKey
                    )
                    if entryError == nil { sheet = nil }
                }
                .presentationDetents([.large])
            case .templates: templateList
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
                        Button("Сохранить резервную копию") { dismissThen { export(journal, as: "Podhod-backup") } }
                        Button("Импортировать файл") { dismissThen { importing = true } }
                    }
                }
            }
        }
        .task { load() }
        .fileExporter(isPresented: $exporting, document: file, contentType: .json, defaultFilename: filename) {
            if case .failure = $0 { storageError = "Не удалось экспортировать файл." }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json], onCompletion: importFile)
        .confirmationDialog("Заменить текущий дневник резервной копией?", isPresented: $confirmingRestore, titleVisibility: .visible) {
            Button("Восстановить", role: .destructive) {
                if let pendingRestore { _ = save(pendingRestore) }
                pendingRestore = nil
            }
            Button("Отмена", role: .cancel) { pendingRestore = nil }
        }
        .alert("Новый шаблон", isPresented: $namingTemplate) {
            TextField("Название", text: $templateName)
            Button("Сохранить") {
                let title = templateName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { return }
                var updated = journal
                updated.templates.append(.init(name: title, exercises: exercises.map(\.templateCopy)))
                _ = save(updated)
            }
            Button("Отмена", role: .cancel) {}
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

    private var dateBar: some View {
        VStack(alignment: .trailing, spacing: 0) {
            HStack {
                dayArrow(-1, icon: "chevron.left", label: "Предыдущий день")
                Spacer()
                Button {
                    finishEditing()
                    sheet = .calendar
                } label: {
                    Label(date.formatted(.dateTime.day().month(.wide).year()), systemImage: "calendar")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.plain)
                Spacer()
                dayArrow(1, icon: "chevron.right", label: "Следующий день")
            }
            dayMenu.padding(.trailing, 12)
        }
        .padding(4)
        .background(panel, in: RoundedRectangle(cornerRadius: 16))
    }

    private struct DeletedDay {
        var key: String
        var exercises: [Exercise]
        var note: String?
    }

    private var dayMenu: some View {
        Menu {
            Button("Применить шаблон", systemImage: "bookmark") {
                entryError = nil
                sheet = .templates
            }
            Button("Сохранить как шаблон", systemImage: "bookmark.fill") {
                templateName = ""
                namingTemplate = true
            }.disabled(exercises.isEmpty)
            Button("Заметка", systemImage: "note.text") { sheet = .note }
            Button(role: .destructive, action: deleteDay) {
                Label("Удалить тренировку", systemImage: "trash")
            }
                .disabled(exercises.isEmpty && journal.notes[dayKey] == nil)
        } label: {
            Label("Тренировка", systemImage: "ellipsis.circle")
                .font(.subheadline)
                .frame(minHeight: 44)
        }
        .accessibilityLabel("Действия с тренировкой")
        .disabled(!storageReady)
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
                if let entryError { Text(entryError).foregroundStyle(.red) }
                ForEach(journal.templates) { template in
                    Button(template.name) {
                        entryError = appendExercises(template.exercises.map(\.templateCopy), on: dayKey)
                        if entryError == nil { sheet = nil }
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
        let deleted = DeletedDay(key: key, exercises: exercises, note: journal.notes[key])
        var updated = journal
        updated.days[key] = nil
        updated.notes[key] = nil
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
        let current = updated.days[deleted.key, default: []]
        let restoredNames = Set(deleted.exercises.map { JournalData.nameKey($0.name) })
        if let duplicate = current.first(where: { restoredNames.contains(JournalData.nameKey($0.name)) }) {
            storageError = duplicateMessage(duplicate.name)
            return
        }
        let restored = deleted.exercises + current
        updated.days[deleted.key] = restored.isEmpty ? nil : restored
        if let note = deleted.note {
            updated.notes[deleted.key] = [note, updated.notes[deleted.key]].compactMap { $0 }.joined(separator: "\n")
        }
        if save(updated) { undoTimer?.cancel(); undo = nil }
    }

    private struct HistoryPoint: Identifiable {
        var id: String { day }
        var day: String
        var weight: Double?
        var reps: Int
    }

    private func history(_ exercise: Exercise) -> some View {
        let points = journal.days.keys.sorted().compactMap { day -> HistoryPoint? in
            let lifts = journal.days[day, default: []].filter {
                $0.name.compare(exercise.name, options: .caseInsensitive) == .orderedSame &&
                ($0.bodyweight == true) == (exercise.bodyweight == true)
            }.flatMap(\.sets).filter { (Int($0.reps) ?? 0) > 0 }
            guard let reps = lifts.compactMap({ Int($0.reps) }).max() else { return nil }
            let weight = lifts.compactMap { Double($0.weight.replacingOccurrences(of: ",", with: ".")) }.max()
            return HistoryPoint(day: day, weight: weight, reps: reps)
        }
        return sheetPage(exercise.name) {
            List {
                if points.isEmpty { Text("Пока нет записанных подходов") }
                if let record = points.compactMap(\.weight).max(), exercise.bodyweight != true {
                    Section("Максимальный вес: \(record.formatted()) кг") {
                        Chart(points) { point in
                            if let weight = point.weight {
                                PointMark(x: .value("Дата", point.day), y: .value("Кг", weight))
                            }
                        }.frame(height: 160)
                    }
                }
                if let record = points.map(\.reps).max() {
                    Section("Максимум повторов: \(record)") {
                        Chart(points) { point in
                            PointMark(x: .value("Дата", point.day), y: .value("Повторы", point.reps))
                        }.frame(height: 160)
                    }
                }
            }
        }
    }

    private func moveExercise(at location: ExerciseLocation, by offset: Int) {
        var list = journal.days[location.day, default: []]
        guard let index = list.firstIndex(where: { $0.id == location.id }),
              list.indices.contains(index + offset) else { return }
        list.swapAt(index, index + offset)
        _ = update(list, for: location.day)
    }

    private func dayArrow(_ step: Int, icon: String, label: String) -> some View {
        Button {
            finishEditing()
            date = Calendar.current.date(byAdding: .day, value: step, to: date) ?? date
        } label: {
            Image(systemName: icon).frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func exerciseCard(_ exercise: Exercise, on day: String) -> some View {
        let location = ExerciseLocation(day: day, id: exercise.id)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: exercise.group.icon).foregroundStyle(accent)
                TextField("Название упражнения", text: Binding(
                    get: { nameDrafts[location] ?? exerciseAt(location)?.name ?? exercise.name },
                    set: { value in
                        if exerciseAt(location) != nil { nameDrafts[location] = value }
                    }
                ))
                    .font(.headline)
                    .focused($focusedName, equals: location)
                    .submitLabel(.done)
                    .onSubmit { finishEditing() }
                Menu {
                    Button("История") {
                        finishEditing()
                        activeExercise = exerciseAt(location)
                        if activeExercise != nil { sheet = .history }
                    }
                    Button("Выше") { moveExercise(at: location, by: -1) }
                    Button("Ниже") { moveExercise(at: location, by: 1) }
                    Button("Удалить упражнение", role: .destructive) {
                        deleteExercise(at: location)
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Действия с упражнением")
            }
            Toggle("С собственным весом", isOn: Binding(
                get: { exerciseAt(location)?.bodyweight == true },
                set: { value in changeExercise(at: location) { $0.bodyweight = value } }
            )).font(.subheadline)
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

            ForEach(exercise.sets) { set in
                let id = set.id
                let number = (exercise.sets.firstIndex { $0.id == id } ?? 0) + 1
                HStack {
                    Text(number.formatted())
                        .foregroundStyle(.secondary)
                        .frame(width: 28)
                    if exercise.bodyweight != true {
                        numberField(setValue(\.weight, id: id, at: location), label: "Вес, подход \(number)", decimal: true)
                    }
                    numberField(setValue(\.reps, id: id, at: location), label: "Повторы, подход \(number)", decimal: false)
                    Button(role: .destructive) {
                        editing = false
                        changeExercise(at: location) { $0.sets.removeAll { $0.id == id } }
                    } label: {
                        Image(systemName: "minus.circle").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Удалить подход \(number)")
                }
            }

            Button {
                changeExercise(at: location) { $0.sets.append(LiftSet()) }
            } label: {
                Label("Подход", systemImage: "plus").font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(accent)
        }
        .padding(16)
        .background(panel, in: RoundedRectangle(cornerRadius: 20))
    }

    private func exerciseAt(_ location: ExerciseLocation) -> Exercise? {
        journal.days[location.day]?.first { $0.id == location.id }
    }

    private func changeExercise(at location: ExerciseLocation, _ change: (inout Exercise) -> Void) {
        var list = journal.days[location.day, default: []]
        guard let index = list.firstIndex(where: { $0.id == location.id }) else { return }
        change(&list[index])
        _ = update(list, for: location.day)
    }

    private func deleteExercise(at location: ExerciseLocation) {
        guard exerciseAt(location) != nil else { return }
        nameDrafts.removeValue(forKey: location)
        if focusedName == location { focusedName = nil }
        editing = false
        let remaining = journal.days[location.day, default: []].filter { $0.id != location.id }
        _ = update(remaining, for: location.day)
    }

    private func setValue(_ keyPath: WritableKeyPath<LiftSet, String>, id: UUID,
                          at location: ExerciseLocation) -> Binding<String> {
        Binding(
            get: { exerciseAt(location)?.sets.first { $0.id == id }?[keyPath: keyPath] ?? "" },
            set: { value in
                guard exerciseAt(location)?.sets.contains(where: { $0.id == id }) == true else { return }
                changeExercise(at: location) { exercise in
                    if let index = exercise.sets.firstIndex(where: { $0.id == id }) {
                        exercise.sets[index][keyPath: keyPath] = value
                    }
                }
            }
        )
    }

    private func finishEditing() {
        if let focusedName { commitName(at: focusedName) }
        focusedName = nil
        editing = false
    }

    private func commitName(at location: ExerciseLocation) {
        guard let draft = nameDrafts.removeValue(forKey: location), let exercise = exerciseAt(location) else { return }
        let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != exercise.name else { return }
        let nameKey = JournalData.nameKey(title)
        if nameKey != JournalData.nameKey(exercise.name),
           journal.days[location.day, default: []].contains(where: {
               $0.id != location.id && JournalData.nameKey($0.name) == nameKey
           }) {
            storageError = duplicateMessage(title)
            return
        }
        changeExercise(at: location) { $0.name = title }
    }

    private func duplicateMessage(_ name: String) -> String {
        "Упражнение «\(name)» уже есть в этот день."
    }

    private func appendExercises(_ incoming: [Exercise], on day: String) -> String? {
        if let duplicate = journal.firstDuplicate(in: incoming, on: day) {
            return duplicateMessage(duplicate.name)
        }
        let updated = journal.days[day, default: []] + incoming
        return update(updated, for: day) ? nil : "Не удалось сохранить изменение. Попробуй ещё раз."
    }

    private func numberField(_ value: Binding<String>, label: String, decimal: Bool) -> some View {
        TextField("—", text: value)
            .keyboardType(decimal ? .decimalPad : .numberPad)
            .focused($editing)
            .font(.body.monospacedDigit())
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .background(background, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel(label)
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

    private func update(_ exercises: [Exercise], for key: String) -> Bool {
        var updated = journal
        updated.days[key] = exercises.isEmpty ? nil : exercises
        return save(updated)
    }

    @discardableResult private func save(_ updated: JournalData) -> Bool {
        guard storageReady else { return false }
        do {
            try FileManager.default.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(updated).write(to: storageURL, options: .atomic)
            journal = updated
            return true
        } catch {
            storageError = "Не удалось сохранить изменение. Попробуй ещё раз."
            return false
        }
    }
}

struct ExerciseEntry: View {
    @Binding var name: String
    @Binding var error: String?
    let add: (MuscleGroup, Bool) -> Void
    @State private var group = MuscleGroup.chest
    @State private var bodyweight = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let error { Text(error).foregroundStyle(.red) }
                TextField("Например, присед", text: Binding(
                    get: { name },
                    set: { value in
                        error = nil
                        name = value
                    }
                ))
                    .submitLabel(.done)
                    .onSubmit { add(group, bodyweight) }
                Picker("Группа мышц", selection: $group) {
                    ForEach(MuscleGroup.allCases, id: \.self) { option in
                        Label(option.rawValue, systemImage: option.icon).tag(option)
                    }
                }
                .onChange(of: group) { error = nil }
                Toggle("С собственным весом", isOn: $bodyweight)
                Section("Стандартные упражнения") {
                    let suggestions = group.suggestions
                    ForEach(suggestions.indices, id: \.self) { index in
                        let suggestion = suggestions[index]
                        Button {
                            name = suggestion.name
                            bodyweight = suggestion.bodyweight
                            add(group, bodyweight)
                        } label: {
                            Label(suggestion.name, systemImage: group.icon)
                        }
                    }
                }
            }
            .navigationTitle("Упражнение")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Добавить") { add(group, bodyweight) }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
