func checkRemoval(at index: Int, count: Int) throws {
    let exercises = (0..<count).map { Exercise(name: "Упражнение \($0)", sets: [LiftSet(reps: "5")]) }
    let day = "2026-12-08"
    let otherDay = "2026-12-07"
    var journal = JournalData(days: [day: exercises, otherDay: exercises], notes: [day: "Заметка"])
    let removed = exercises[index]
    journal.removeExercise(removed.id, on: day)
    journal.removeExercise(removed.id, on: day)

    let saved = try JSONDecoder().decode(JournalData.self, from: JSONEncoder().encode(journal))
    let expected = exercises.filter { $0.id != removed.id }
    precondition(saved.days[day]?.map(\.id) == (expected.isEmpty ? nil : expected.map(\.id)))
    precondition(saved.days[day]?.allSatisfy { $0.sets.first?.reps == "5" } ?? expected.isEmpty)
    precondition(saved.days[otherDay]?.map(\.id) == exercises.map(\.id))
    precondition(saved.notes[day] == "Заметка")
}

try checkRemoval(at: 0, count: 3)
try checkRemoval(at: 2, count: 3)
try checkRemoval(at: 0, count: 1)

let day = "2026-12-08"
let original = Exercise(name: "Жим штанги лёжа")
let previous = JournalData(days: [day: [original]])
let variant = Exercise(name: "  ЖИМ\t  штанги лежа\n")
precondition(JournalData(days: [day: [original, variant]]).introducesDuplicates(comparedTo: previous))
var renamed = original
renamed.name = "Другое название"
precondition(JournalData(days: [day: [original, renamed]]).introducesDuplicates(comparedTo: previous))
precondition(!JournalData(days: [day: [original], "2026-12-09": [variant]]).introducesDuplicates(comparedTo: previous))

let legacy = JournalData(days: [day: [original, variant]])
precondition(!legacy.introducesDuplicates(comparedTo: legacy))
precondition(JournalData(days: [day: [original, variant, original.templateCopy]])
    .introducesDuplicates(comparedTo: legacy))
var cleaned = legacy
cleaned.removeExercise(variant.id, on: day)
precondition(!cleaned.introducesDuplicates(comparedTo: legacy))

let groups = MuscleGroup.allCases
precondition(groups.count == 7 && groups.allSatisfy { $0.suggestions.count == 5 })
precondition(Set(groups.map(\.assetName)).count == groups.count)
for group in groups {
    let exercise = Exercise(name: "Записанное упражнение", muscle: group.rawValue)
    let restored = try JSONDecoder().decode(Exercise.self, from: JSONEncoder().encode(exercise))
    precondition(restored.muscleGroup.assetName == group.assetName)
}
let noGroup = Exercise(name: "Без группы")
let unknownGroup = Exercise(name: "Старая группа", muscle: "Неизвестная группа")
precondition(noGroup.muscleGroup.assetName == "muscle-other" && noGroup.muscle == nil)
precondition(unknownGroup.muscleGroup.assetName == "muscle-other" && unknownGroup.muscle == "Неизвестная группа")
let names = groups.flatMap { $0.suggestions.map { Exercise(name: $0.name).nameKey } }
precondition(Set(names).count == 35)
print("Journal checks passed")
