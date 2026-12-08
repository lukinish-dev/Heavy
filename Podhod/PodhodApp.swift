import SwiftUI
import Charts
import UniformTypeIdentifiers
import UIKit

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

    var icon: String {
        switch muscle {
        case "Ноги": "figure.strengthtraining.functional"
        case "Спина": "figure.pull.up"
        case "Кор": "figure.core.training"
        default: "dumbbell"
        }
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

struct JournalData: Codable {
    var days: [String: [Exercise]] = [:]
    var notes: [String: String] = [:]
    var templates: [TrainingTemplate] = []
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
    @FocusState private var editing: Bool

    private let accent = Color(red: 0.78, green: 0.92, blue: 0.53)
    private let background = Color(red: 0.07, green: 0.08, blue: 0.07)
    private let panel = Color(red: 0.13, green: 0.14, blue: 0.12)

    private var dayKey: String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private var exercises: Binding<[Exercise]> {
        let key = dayKey
        return Binding(get: { journal.days[key] ?? [] }, set: { update($0, for: key) })
    }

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
                    if exercises.wrappedValue.isEmpty {
                        Button {
                            if let previousDay, let previous = journal.days[previousDay] {
                                exercises.wrappedValue = previous.map(\.templateCopy)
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
                        exerciseCard(exercise)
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
                if !editing {
                    Button {
                        name = ""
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
                ToolbarItem(placement: .topBarTrailing) { dayMenu }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") { editing = false }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(accent)
        .environment(\.locale, Locale(identifier: "ru_RU"))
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
                ExerciseEntry(name: $name) { muscle, bodyweight in
                    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !title.isEmpty else { return }
                    exercises.wrappedValue.append(Exercise(name: title, bodyweight: bodyweight, muscle: muscle))
                    sheet = nil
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
                updated.templates.append(.init(name: title, exercises: exercises.wrappedValue.map(\.templateCopy)))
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
        HStack {
            dayArrow(-1, icon: "chevron.left", label: "Предыдущий день")
            Spacer()
            Button {
                editing = false
                sheet = .calendar
            } label: {
                Label(date.formatted(.dateTime.day().month(.wide).year()), systemImage: "calendar")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.plain)
            Spacer()
            dayArrow(1, icon: "chevron.right", label: "Следующий день")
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
            Button("Шаблоны", systemImage: "bookmark") { sheet = .templates }
            Button("Сохранить как шаблон", systemImage: "bookmark.fill") {
                templateName = ""
                namingTemplate = true
            }.disabled(exercises.wrappedValue.isEmpty)
            if let image = shareImage() {
                ShareLink(item: Image(uiImage: image), preview: SharePreview("Тренировка", image: Image(uiImage: image))) {
                    Label("Поделиться картинкой", systemImage: "square.and.arrow.up")
                }
            }
            Button("Заметка", systemImage: "note.text") { sheet = .note }
            Button("Настройки", systemImage: "gearshape") { sheet = .settings }
            Button(role: .destructive, action: deleteDay) {
                Label("Удалить тренировку", systemImage: "trash")
            }
                .disabled(exercises.wrappedValue.isEmpty && journal.notes[dayKey] == nil)
        } label: { Image(systemName: "ellipsis.circle") }
        .disabled(!storageReady)
    }

    @MainActor private func shareImage() -> UIImage? {
        let current = exercises.wrappedValue
        guard !current.isEmpty else { return nil }
        let renderer = ImageRenderer(content:
            VStack(alignment: .leading, spacing: 16) {
                Text("Подход").font(.largeTitle.bold())
                Text(date.formatted(.dateTime.day().month(.wide).year()))
                ForEach(current) { exercise in
                    VStack(alignment: .leading, spacing: 4) {
                        Label(exercise.name, systemImage: exercise.icon).font(.headline)
                        ForEach(exercise.sets.filter { (Int($0.reps) ?? 0) > 0 }) { set in
                            Text(exercise.bodyweight == true ? "\(set.reps) повт." : "\(set.weight) кг × \(set.reps)")
                        }
                    }
                }
            }.padding(24).frame(width: 350, alignment: .leading)
                .foregroundStyle(.white).background(background)
        )
        renderer.scale = 2
        return renderer.uiImage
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
                ForEach(journal.templates) { template in
                    Button(template.name) {
                        exercises.wrappedValue.append(contentsOf: template.exercises.map(\.templateCopy))
                        sheet = nil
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
        let deleted = DeletedDay(key: key, exercises: exercises.wrappedValue, note: journal.notes[key])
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
        updated.days[deleted.key] = deleted.exercises + (updated.days[deleted.key] ?? [])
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

    private func moveExercise(_ id: UUID, by offset: Int) {
        var list = exercises.wrappedValue
        guard let index = list.firstIndex(where: { $0.id == id }), list.indices.contains(index + offset) else { return }
        list.swapAt(index, index + offset)
        exercises.wrappedValue = list
    }

    private func dayArrow(_ step: Int, icon: String, label: String) -> some View {
        Button {
            editing = false
            date = Calendar.current.date(byAdding: .day, value: step, to: date) ?? date
        } label: {
            Image(systemName: icon).frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func exerciseCard(_ exercise: Binding<Exercise>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: exercise.wrappedValue.icon).foregroundStyle(accent)
                TextField("Название упражнения", text: exercise.name)
                    .font(.headline)
                    .focused($editing)
                Menu {
                    Button("История") { activeExercise = exercise.wrappedValue; sheet = .history }
                    Button("Выше") { moveExercise(exercise.wrappedValue.id, by: -1) }
                    Button("Ниже") { moveExercise(exercise.wrappedValue.id, by: 1) }
                    Button("Удалить упражнение", role: .destructive) {
                        let id = exercise.wrappedValue.id
                        exercises.wrappedValue.removeAll { $0.id == id }
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Действия с упражнением")
            }
            Toggle("С собственным весом", isOn: Binding(
                get: { exercise.wrappedValue.bodyweight == true },
                set: { exercise.wrappedValue.bodyweight = $0 }
            )).font(.subheadline)
            HStack {
                Text("№").frame(width: 28)
                if exercise.wrappedValue.bodyweight != true {
                    Text("КГ").frame(maxWidth: .infinity, alignment: .leading)
                }
                Text("ПОВТОРЫ").frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 44, height: 1)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)

            ForEach(exercise.sets) { set in
                let id = set.wrappedValue.id
                let number = (exercise.wrappedValue.sets.firstIndex { $0.id == id } ?? 0) + 1
                HStack {
                    Text(number.formatted())
                        .foregroundStyle(.secondary)
                        .frame(width: 28)
                    if exercise.wrappedValue.bodyweight != true {
                        numberField(set.weight, label: "Вес, подход \(number)", decimal: true)
                    }
                    numberField(set.reps, label: "Повторы, подход \(number)", decimal: false)
                    Button(role: .destructive) {
                        exercise.wrappedValue.sets.removeAll { $0.id == id }
                    } label: {
                        Image(systemName: "minus.circle").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Удалить подход \(number)")
                }
            }

            Button {
                exercise.wrappedValue.sets.append(LiftSet())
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

    private func update(_ exercises: [Exercise], for key: String) {
        guard storageReady else { return }
        var updated = journal
        updated.days[key] = exercises.isEmpty ? nil : exercises
        _ = save(updated)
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
    let add: (String, Bool) -> Void
    @State private var muscle = "Грудь"
    @State private var bodyweight = false
    private let suggestions = [
        ("Жим штанги лёжа", "Грудь", false),
        ("Подтягивания", "Спина", true),
        ("Приседания со штангой", "Ноги", false),
        ("Жим гантелей стоя", "Плечи", false),
        ("Скручивания", "Кор", true)
    ]
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Например, присед", text: $name)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit { add(muscle, bodyweight) }
                Picker("Группа мышц", selection: $muscle) {
                    ForEach(["Грудь", "Спина", "Ноги", "Плечи", "Руки", "Кор", "Другое"], id: \.self) { Text($0) }
                }
                Toggle("С собственным весом", isOn: $bodyweight)
                Section("Популярные упражнения") {
                    ForEach(suggestions.indices, id: \.self) { index in
                        let suggestion = suggestions[index]
                        Button(suggestion.0) {
                            name = suggestion.0
                            add(suggestion.1, suggestion.2)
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
                    Button("Добавить") { add(muscle, bodyweight) }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
