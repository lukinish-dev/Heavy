import SwiftUI

struct LiftSet: Codable, Identifiable {
    var id = UUID()
    var weight = ""
    var reps = ""
}

struct Exercise: Codable, Identifiable {
    var id = UUID()
    var name: String
    var sets = [LiftSet()]
}

@main
struct PodhodApp: App {
    var body: some Scene {
        WindowGroup { JournalView() }
    }
}

struct JournalView: View {
    private enum Sheet: String, Identifiable {
        case calendar, exercise
        var id: String { rawValue }
    }

    @State private var date = Date()
    @State private var sheet: Sheet?
    @State private var name = ""
    @State private var days: [String: [Exercise]] = [:]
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
        return Binding(get: { days[key] ?? [] }, set: { update($0, for: key) })
    }

    private var previousDay: String? {
        days.keys.filter { $0 < dayKey }.max()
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
                            if let previousDay, let previous = days[previousDay] {
                                exercises.wrappedValue = previous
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
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") { editing = false }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(accent)
        .environment(\.locale, Locale(identifier: "ru_RU"))
        .sheet(item: $sheet) { item in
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
                ExerciseEntry(name: $name) {
                    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !title.isEmpty else { return }
                    exercises.wrappedValue.append(Exercise(name: title))
                    sheet = nil
                }
                .presentationDetents([.medium])
            }
        }
        .task { load() }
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
                TextField("Название упражнения", text: exercise.name)
                    .font(.headline)
                    .focused($editing)
                Menu {
                    Button("Удалить упражнение", role: .destructive) {
                        let id = exercise.wrappedValue.id
                        exercises.wrappedValue.removeAll { $0.id == id }
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Действия с упражнением")
            }
            HStack {
                Text("№").frame(width: 28)
                Text("КГ").frame(maxWidth: .infinity, alignment: .leading)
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
                    numberField(set.weight, label: "Вес, подход \(number)", decimal: true)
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
                let last = exercise.wrappedValue.sets.last
                exercise.wrappedValue.sets.append(LiftSet(weight: last?.weight ?? "", reps: last?.reps ?? ""))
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
            days = try JSONDecoder().decode([String: [Exercise]].self, from: Data(contentsOf: storageURL))
            storageReady = true
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            storageReady = true
        } catch {
            storageError = "Не удалось открыть журнал. Сохранённый файл оставлен на устройстве."
        }
    }

    private func update(_ exercises: [Exercise], for key: String) {
        guard storageReady else { return }
        var updated = days
        updated[key] = exercises.isEmpty ? nil : exercises
        do {
            try FileManager.default.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(updated).write(to: storageURL, options: .atomic)
            days = updated
        } catch {
            storageError = "Не удалось сохранить изменение. Попробуй ещё раз."
        }
    }
}

struct ExerciseEntry: View {
    @Binding var name: String
    let add: () -> Void
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Например, присед", text: $name)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(add)
            }
            .navigationTitle("Упражнение")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Добавить", action: add)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { focused = true }
        }
    }
}
