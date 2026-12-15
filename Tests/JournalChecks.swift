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

let eighty = LiftSet(weight: "80", reps: "10")
let ninety = LiftSet(weight: "90", reps: "6")
let ninetyFive = LiftSet(weight: "95", reps: "6")
precondition(ExerciseHistory.estimate(eighty)?.rounded() == 107)
precondition(ExerciseHistory.estimate(ninety)?.rounded() == 108)
precondition(ExerciseHistory.estimate(ninetyFive)?.rounded() == 114)
let oneRep = LiftSet(weight: "100,25", reps: "1")
precondition(ExerciseHistory.estimate(oneRep) == 100.25)
let highReps = LiftSet(weight: "100", reps: "13")
let invalidSets = [
    LiftSet(weight: "0", reps: "6"), LiftSet(weight: "-5", reps: "6"),
    LiftSet(weight: "NaN", reps: "6"), LiftSet(weight: "∞", reps: "6"),
    LiftSet(weight: "80", reps: "0"), LiftSet(weight: "", reps: "6"), highReps
]
precondition(invalidSets.allSatisfy { ExerciseHistory.estimate($0) == nil })

let weighted = Exercise(name: "  Жим ", sets: [eighty, ninety, ninetyFive, highReps], bodyweight: false)
let unloaded = Exercise(name: "жим", sets: [LiftSet(reps: "12"), LiftSet(reps: "18")], bodyweight: true)
let trainingDay = "2026-12-09"
let sameDay = JournalData(days: [trainingDay: [weighted, unloaded]])
let weightedHistory = ExerciseHistory(exercise: weighted, journal: sameDay)
precondition(weightedHistory.points.count == 1)
precondition(weightedHistory.latest?.value.rounded() == 114)
precondition(weightedHistory.latest?.source.id == ninetyFive.id)
precondition(weightedHistory.days.first?.sets.map(\.id) == weighted.sets.map(\.id))
let unloadedHistory = ExerciseHistory(exercise: unloaded, journal: sameDay)
precondition(unloadedHistory.points.count == 1 && unloadedHistory.record?.value == 18)
precondition(unloadedHistory.days.first?.sets.map(\.id) == unloaded.sets.map(\.id))

let lower = LiftSet(weight: "100,2", reps: "1")
let higher = LiftSet(weight: "100,4", reps: "1")
let newer = Exercise(name: "жим", sets: [lower, higher])
let noEstimate = Exercise(name: "жим", sets: [highReps])
let history = ExerciseHistory(exercise: weighted, journal: JournalData(days: [
    trainingDay: [weighted], "2026-12-11": [newer], "2026-12-12": [noEstimate]
]))
precondition(history.points.count == 2 && history.days.count == 3)
precondition(history.latest?.source.id == higher.id && history.record?.source.id == ninetyFive.id)
precondition(history.points[0].date < history.points[1].date)
let onlyLog = ExerciseHistory(exercise: weighted, journal: JournalData(days: [trainingDay: [noEstimate]]))
precondition(onlyLog.points.isEmpty && onlyLog.days.first?.sets.first?.id == highReps.id)

let eleven = LiftSet(weight: "100", reps: "11")
let twelve = LiftSet(weight: "100", reps: "12")
precondition(ExerciseHistory.estimate(eleven)?.rounded() == 137)
precondition(ExerciseHistory.estimate(twelve)?.rounded() == 140)
let limitHistory = ExerciseHistory(exercise: weighted, journal: JournalData(days: [
    "2026-12-09": [Exercise(name: "жим", sets: [eleven])],
    "2026-12-10": [Exercise(name: "жим", sets: [twelve, highReps])]
]))
precondition(limitHistory.points.map { $0.source.id } == [eleven.id, twelve.id])
precondition(limitHistory.record?.source.id == twelve.id)
precondition(limitHistory.days.last?.sets.map(\.id) == [twelve.id, highReps.id])

var collapse = ExerciseCardCollapseState()
let exerciseIDs = (0..<7).map { _ in UUID() }
let nextDay = "2026-12-10"
for id in exerciseIDs {
    precondition(!collapse.isCollapsed(id, on: trainingDay))
}
for index in [0, 3, 5] {
    collapse.toggle(exerciseIDs[index], on: trainingDay)
}
precondition(exerciseIDs.filter { collapse.isCollapsed($0, on: trainingDay) } ==
    [exerciseIDs[0], exerciseIDs[3], exerciseIDs[5]])
precondition(exerciseIDs.allSatisfy { !collapse.isCollapsed($0, on: nextDay) })
collapse.toggle(exerciseIDs[3], on: nextDay)
collapse.toggle(exerciseIDs[3], on: trainingDay)
precondition(!collapse.isCollapsed(exerciseIDs[3], on: trainingDay))
precondition(collapse.isCollapsed(exerciseIDs[3], on: nextDay))
precondition(collapse.isCollapsed(exerciseIDs[0], on: trainingDay))
precondition(collapse.isCollapsed(exerciseIDs[5], on: trainingDay))
precondition(!collapse.isCollapsed(UUID(), on: trainingDay))

precondition(WorkoutBodyMass.parse(" 87,6 ") == 87.6)
precondition(WorkoutBodyMass.parse("87.6") == 87.6)
precondition(["", "0", "-87", "NaN", "inf", "87,6.1"].allSatisfy { WorkoutBodyMass.parse($0) == nil })

let oldJSON = Data(#"{"days":{},"notes":{},"templates":[]}"#.utf8)
var weightJournal = try JSONDecoder().decode(JournalData.self, from: oldJSON)
precondition(weightJournal.bodyMassByDay == nil)
let firstMassDay = "2026-12-10"
let nextMassDay = "2026-12-11"
let healthMassDay = "2026-12-12"
let missingMassDay = "2026-12-13"
let legacyMassDay = "2026-12-08"
let pullUp = Exercise(name: "Подтягивания", sets: [LiftSet(reps: "10")], bodyweight: true)
let dip = Exercise(name: "Брусья", sets: [LiftSet(reps: "6")], bodyweight: true)
weightJournal.days[legacyMassDay] = [pullUp]
var beforeSet = weightJournal
weightJournal.days[firstMassDay] = [Exercise(name: pullUp.name, sets: [LiftSet()], bodyweight: true)]
precondition(weightJournal.captureBodyMass(on: firstMassDay, comparedTo: beforeSet, kilograms: 87.6) == nil)
beforeSet = weightJournal
weightJournal.days[firstMassDay] = [pullUp]
precondition(weightJournal.captureBodyMass(on: firstMassDay, comparedTo: beforeSet, kilograms: 87.6) != nil)
beforeSet = weightJournal
weightJournal.days[firstMassDay]?.append(dip)
precondition(weightJournal.captureBodyMass(on: firstMassDay, comparedTo: beforeSet, kilograms: 90) == nil)
precondition(weightJournal.captureBodyMass(on: legacyMassDay, comparedTo: beforeSet, kilograms: 90) == nil)

beforeSet = weightJournal
weightJournal.days[nextMassDay] = [pullUp.templateCopy]
precondition(weightJournal.bodyMass(on: nextMassDay) == nil)
precondition(weightJournal.captureBodyMass(on: nextMassDay, comparedTo: beforeSet, kilograms: 90) == nil)
beforeSet = weightJournal
weightJournal.days[nextMassDay]?[0].sets = [LiftSet(reps: "12")]
precondition(weightJournal.captureBodyMass(on: nextMassDay, comparedTo: beforeSet, kilograms: 90) != nil)

beforeSet = weightJournal
weightJournal.days[healthMassDay] = [pullUp]
weightJournal.bodyMassByDay?[healthMassDay] = WorkoutBodyMass(id: UUID(), kilograms: 89.4)
beforeSet = weightJournal
weightJournal.days[missingMassDay] = [pullUp]
precondition(weightJournal.captureBodyMass(on: missingMassDay, comparedTo: beforeSet, kilograms: nil) != nil)
precondition(weightJournal.bodyMass(on: missingMassDay) == nil)
precondition(weightJournal.captureBodyMass(on: missingMassDay, comparedTo: beforeSet, kilograms: 91) == nil)

let persistedWeights = try JSONDecoder().decode(JournalData.self, from: JSONEncoder().encode(weightJournal))
let massHistory = ExerciseHistory(exercise: pullUp, journal: persistedWeights)
precondition(massHistory.points.map(\.bodyMass) == [nil, 87.6, 90, 89.4, nil])
precondition(massHistory.points.map(\.value) == [10, 10, 12, 10, 10])
precondition(ExerciseHistory(exercise: dip, journal: persistedWeights).latest?.bodyMass == 87.6)
weightJournal.removeExercise(pullUp.id, on: healthMassDay)
precondition(weightJournal.bodyMass(on: healthMassDay) == nil)

// A backup predating both optional weight snapshots and timed sessions.
let oldBackup = Data(#"{"days":{},"notes":{"2026-12-10":"зал"},"templates":[]}"#.utf8)
var timed = try JournalData.decodeJournal(oldBackup)
precondition(timed.notes["2026-12-10"] == "зал")
precondition(timed.activeWorkout == nil && timed.completedWorkouts == nil)
let oldDays = try JournalData.decodeJournal(JSONEncoder().encode(weightJournal.days))
precondition(oldDays.days[firstMassDay]?.first?.id == pullUp.id)

let start = Date(timeIntervalSince1970: 1_700_000_000)
func instant(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }
func reload(_ journal: JournalData) throws -> JournalData {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    try JSONEncoder().encode(journal).write(to: file, options: .atomic)
    return try JournalData.decodeJournal(Data(contentsOf: file))
}

let beforeStart = timed
precondition(timed.startWorkout(on: firstMassDay, manualWeight: 78, at: start))
precondition(timed.isValidWorkoutUpdate(from: beforeStart))
precondition(!timed.startWorkout(on: firstMassDay, manualWeight: 79, at: instant(0.01)))
precondition(!timed.startWorkout(on: nextMassDay, manualWeight: 79, at: instant(0.02)))
precondition(timed.currentWorkout?.startedAt == start && timed.currentWorkout?.runningSince == start)
let sessionID = timed.activeWorkout!.id
timed = try reload(timed)
precondition(timed.activeWorkout?.elapsed(at: instant(130.5)) == 130.5)
precondition(timed.setPaused(true, id: sessionID, at: instant(130.5)))
precondition(!timed.setPaused(true, id: sessionID, at: instant(130.5 + 0.01)))
timed = try reload(timed)
precondition(timed.activeWorkout?.elapsed(at: instant(86400)) == 130.5)
precondition(timed.setPaused(false, id: sessionID, at: instant(86400)))
precondition(!timed.setPaused(false, id: sessionID, at: instant(86400 + 0.01)))
timed = try reload(timed)
precondition(timed.setPaused(true, id: sessionID, at: instant(86500)))
precondition(!timed.setPaused(true, id: sessionID, at: instant(86500 + 0.01)))
precondition(timed.finishWorkout(id: sessionID, manualWeight: 79, at: instant(86900)))
timed = try reload(timed)
precondition(!timed.finishWorkout(id: sessionID, manualWeight: nil, at: instant(86901)))
precondition(timed.activeWorkout == nil && timed.completedWorkouts?.count == 1)
let result = timed.completedWorkouts![0]
precondition(result.day == firstMassDay && result.duration == 230.5 && result.kilograms == 78)

precondition(!timed.startWorkout(on: firstMassDay, manualWeight: nil, at: instant(87000)))
precondition(!timed.setPaused(false, id: sessionID, at: instant(87000)))
precondition(timed.startWorkout(on: nextMassDay, manualWeight: nil, at: instant(87000)))
precondition(!timed.finishWorkout(id: sessionID, manualWeight: nil, at: instant(87001)))
let secondID = timed.activeWorkout!.id
precondition(timed.finishWorkout(id: secondID, manualWeight: 80, at: instant(87010)))
precondition(timed.completedWorkouts?.count == 2 && timed.completedWorkouts?.last?.duration == 10)
precondition(timed.completedWorkouts?.last?.kilograms == 80)
var historical = persistedWeights
precondition(historical.startWorkout(on: healthMassDay, manualWeight: 80, at: start))
precondition(historical.activeWorkout?.kilograms == 89.4)

// Generated with the encoder and exercise model at ed5658f.
let historyFile = URL(fileURLWithPath: "Tests/Fixtures/history-ed5658f.json")
let savedJournal = try JournalData.decodeJournal(Data(contentsOf: historyFile))
let savedExercise = savedJournal.days["2025-02-15"]!.first!
let savedHistory = ExerciseHistory(exercise: savedExercise, journal: savedJournal)
precondition(savedHistory.points.map(\.value) == [114, 140, 120.5])
precondition(savedHistory.record?.source.reps == "12" && savedHistory.latest?.value == 120.5)
precondition(savedHistory.days[1].sets.count == 2)

// Select a saved day, leave it, come back, restart, finish and reopen the same day.
var calendarJournal = savedJournal
let workoutKey = "2025-02-15"
let anotherKey = "2025-02-01"
var selection = JournalDay.date(for: workoutKey)!
precondition(calendarJournal.completions(on: JournalDay.key(for: selection)).isEmpty)
precondition(calendarJournal.startWorkout(on: JournalDay.key(for: selection), manualWeight: 78, at: start))
let workoutID = calendarJournal.activeWorkout!.id
selection = JournalDay.date(for: anotherKey)!
precondition(calendarJournal.activeWorkout?.day != JournalDay.key(for: selection))
selection = JournalDay.date(for: workoutKey)!
precondition(calendarJournal.activeWorkout?.day == JournalDay.key(for: selection))
calendarJournal = try reload(calendarJournal)
precondition(calendarJournal.activeWorkout?.startedAt == start)
precondition(calendarJournal.activeWorkout?.elapsed(at: instant(3600)) == 3600)
let beforeFinish = calendarJournal
precondition(calendarJournal.finishWorkout(id: workoutID, manualWeight: nil, at: instant(4500)))
precondition(calendarJournal.isValidWorkoutUpdate(from: beforeFinish))
precondition(!beforeFinish.isValidWorkoutUpdate(from: calendarJournal))
precondition(!calendarJournal.startWorkout(on: workoutKey, manualWeight: nil, at: instant(4500.01)))
calendarJournal = try reload(calendarJournal)
precondition(!calendarJournal.finishWorkout(id: workoutID, manualWeight: nil, at: instant(6000)))
precondition(calendarJournal.completions(on: anotherKey).isEmpty)
let reopened = calendarJournal.completions(on: JournalDay.key(for: selection))
precondition(reopened.count == 1 && reopened[0].id == workoutID)
precondition(reopened[0].endedAt == instant(4500) && reopened[0].startedAt == start)
precondition(reopened[0].duration == reopened[0].endedAt.timeIntervalSince(reopened[0].startedAt))
precondition(reopened[0].status == .completed && reopened[0].durationText == "1 ч 15 мин")
precondition(ExerciseHistory(exercise: savedExercise, journal: calendarJournal).points.map(\.value) == [114, 140, 120.5])
precondition(timed.firstCompletion(on: firstMassDay)?.durationText == "3 мин")
precondition(timed.firstCompletion(on: nextMassDay)?.durationText == "10 с")

// Build 2 stored timestamps and the effective duration but did not encode a status.
var previousBuild = calendarJournal
previousBuild.completedWorkouts?[0].status = nil
let restoredBuild = try reload(previousBuild)
precondition(restoredBuild.completions(on: workoutKey).first?.durationText == "1 ч 15 мин")
// A legacy backup with two completions in reverse time order and a stale third session.
let later = CompletedWorkout(id: UUID(), day: workoutKey, startedAt: instant(5000),
                             endedAt: instant(5600), duration: 600, kilograms: 77)
var duplicates = calendarJournal
duplicates.completedWorkouts?.insert(later, at: 0)
precondition(!duplicates.isValidWorkoutUpdate(from: calendarJournal))
duplicates.activeWorkout = WorkoutSession(id: UUID(), day: workoutKey, startedAt: instant(6000),
                                         kilograms: nil, runningSince: instant(6000))
let imported = try reload(duplicates)
precondition(imported.firstCompletion(on: workoutKey)?.id == workoutID)
precondition(imported.currentWorkout == nil && !imported.canStart(on: workoutKey))
var edited = imported
precondition(!edited.finishWorkout(id: imported.activeWorkout!.id, manualWeight: nil, at: instant(7000)))
precondition(!edited.startWorkout(on: workoutKey, manualWeight: nil, at: instant(7001)))
edited.notes[workoutKey] = "Заметка"
precondition(edited.isValidWorkoutUpdate(from: imported))
edited = try reload(edited)
precondition(edited.completedWorkouts == duplicates.completedWorkouts)
precondition(edited.days[workoutKey]?.first?.sets.map(\.id) == savedExercise.sets.map(\.id))
precondition(edited.firstCompletion(on: workoutKey)?.durationText == "1 ч 15 мин")
precondition(edited.startWorkout(on: anotherKey, manualWeight: nil, at: instant(8000)))
precondition(edited.isValidWorkoutUpdate(from: imported))

// Calendar decorations use full civil dates, independent of the current selection.
var marked = calendarJournal
marked.days["2025-02-02"] = []
let timerOnly = "2025-02-18"
precondition(marked.startWorkout(on: timerOnly, manualWeight: nil, at: start))
precondition(marked.workoutDays.contains(timerOnly))
precondition(marked.finishWorkout(id: marked.currentWorkout!.id, manualWeight: nil, at: instant(60)))
marked = try reload(marked)
precondition(marked.workoutDays == ["2025-01-05", "2025-02-01", "2025-02-15", "2025-02-18"])
precondition(marked.workoutDays.contains(JournalDay.key(for: selection)))
precondition(!marked.workoutDays.contains("2025-01-15") && !marked.workoutDays.contains("2025-02-05"))
precondition(!marked.canStart(on: timerOnly) && marked.canStart(on: anotherKey))

// A completed day always opens collapsed, without changing manual choices on other days.
var cardJournal = beforeFinish
cardJournal.days[workoutKey]?.append(Exercise(name: "Тяга", sets: [eighty]))
let cards = cardJournal.days[workoutKey]!
var cardState = ExerciseCardCollapseState()
cardState.toggle(savedExercise.id, on: anotherKey)
cardState.openWorkout(on: workoutKey, in: cardJournal)
precondition(cards.allSatisfy { !cardState.isCollapsed($0.id, on: workoutKey) })
precondition(cardJournal.finishWorkout(id: workoutID, manualWeight: 78, at: instant(4500)))
cardState.openWorkout(on: workoutKey, in: cardJournal)
precondition(cards.allSatisfy { cardState.isCollapsed($0.id, on: workoutKey) })
cardState.toggle(cards[0].id, on: workoutKey)
precondition(!cardState.isCollapsed(cards[0].id, on: workoutKey))
precondition(cardState.isCollapsed(cards[1].id, on: workoutKey))
cardState.openWorkout(on: anotherKey, in: cardJournal)
precondition(cardState.isCollapsed(savedExercise.id, on: anotherKey))
cardState.openWorkout(on: workoutKey, in: cardJournal)
precondition(cards.allSatisfy { cardState.isCollapsed($0.id, on: workoutKey) })

func localTime(_ hour: Int, _ minute: Int, nextDay: Bool = false) -> Date {
    Calendar(identifier: .gregorian).date(from: DateComponents(
        year: 2025, month: 2, day: nextDay ? 16 : 15, hour: hour, minute: minute))!
}

let originalResult = calendarJournal.firstCompletion(on: workoutKey)!
let evening = localTime(18, 20)
let eveningEnd = localTime(19, 35)
var correction = calendarJournal
precondition((try? correction.editTime(of: originalResult, start: evening, end: evening)) == nil)
precondition((try? correction.editTime(of: originalResult, start: evening, end: evening.addingTimeInterval(30))) == nil)
precondition((try? correction.editTime(of: originalResult, start: eveningEnd, end: evening)) == nil)
precondition(correction.completedWorkouts == calendarJournal.completedWorkouts)
_ = try correction.editTime(of: originalResult, start: evening, end: eveningEnd)
precondition(correction.isValidWorkoutUpdate(from: calendarJournal))
correction = try reload(correction)
let corrected = correction.firstCompletion(on: workoutKey)!
precondition(corrected.intervalText == "18:20–19:35" && corrected.durationText == "1 ч 15 мин")
precondition(corrected.startedAt == evening && corrected.endedAt == eveningEnd)
precondition(corrected.retimed(start: localTime(18, 10), end: eveningEnd)?.duration == 5100)
precondition(corrected.retimed(start: evening, end: localTime(19, 20))?.duration == 3600)
precondition(corrected.id == workoutID && corrected.kilograms == originalResult.kilograms)
precondition(corrected.status == .completed && !correction.canStart(on: workoutKey))
precondition(!correction.startWorkout(on: workoutKey, manualWeight: nil, at: eveningEnd))
precondition((try? correction.editTime(of: originalResult, start: evening, end: eveningEnd)) == nil)

let midnightEnd = localTime(0, 25, nextDay: true)
let beforeMidnightEdit = correction
_ = try correction.editTime(of: corrected, start: localTime(23, 45), end: midnightEnd)
precondition(correction.isValidWorkoutUpdate(from: beforeMidnightEdit))
correction = try reload(correction)
let overnight = correction.firstCompletion(on: workoutKey)!
precondition(overnight.intervalText == "23:45–00:25 (на следующий день)")
precondition(overnight.durationText == "40 мин" && overnight.duration == 2400)
precondition(!correction.workoutDays.contains("2025-02-16") && !correction.canStart(on: workoutKey))

// Editing past a later legacy duplicate must not cause that duplicate to take over.
var fixedDuplicate = imported
precondition((try? fixedDuplicate.editTime(of: later, start: evening, end: eveningEnd)) == nil)
_ = try fixedDuplicate.editTime(of: originalResult, start: evening, end: eveningEnd)
precondition(fixedDuplicate.isValidWorkoutUpdate(from: imported))
fixedDuplicate = try reload(fixedDuplicate)
precondition(fixedDuplicate.firstCompletion(on: workoutKey) == corrected)
precondition(fixedDuplicate.completedWorkouts?.first == later)
precondition(fixedDuplicate.days[workoutKey]?.first?.sets.map(\.id) == savedExercise.sets.map(\.id))
var invalidEdit = fixedDuplicate
invalidEdit.completedWorkouts?[0].status = nil
precondition(!invalidEdit.isValidWorkoutUpdate(from: imported))

// Older cards have no usage timestamp. The newest workout supplies the spelling.
precondition(savedExercise.lastUsedAt == nil)
let oldCatalog = ExerciseCatalog(journal: savedJournal)
let oldMatches = oldCatalog.suggestions(for: "  Жим    лёжа ", group: .legs).used
precondition(oldMatches.map(\.name) == ["Жим лёжа"])
precondition(ExerciseHistory(exercise: oldMatches[0].makeExercise(), journal: savedJournal).points.count == 3)

// A committed name change replaces the draft. Reload before searching from another day.
let hammerName = "Жим в хаммере на низ"
var customJournal = JournalData()
let customDay = "2026-03-10"
let followingDay = "2026-03-11"
var customCard = ExerciseSuggestion(name: "Черновик", bodyweight: false, muscle: "Грудь").makeExercise()
customCard.sets = [LiftSet(weight: "75", reps: "8")]
customJournal.days[customDay] = [customCard]
precondition(customJournal.days[customDay]![0].rename(to: "  \(hammerName)  "))
precondition(!customJournal.days[customDay]![0].rename(to: "   "))
precondition(customJournal.startWorkout(on: customDay, manualWeight: nil, at: start))
precondition(customJournal.finishWorkout(id: customJournal.currentWorkout!.id, manualWeight: nil, at: instant(300)))
customJournal = try reload(customJournal)
let catalog = ExerciseCatalog(journal: customJournal)
precondition(catalog.suggestions(for: "   ", group: .back).used.map(\.name) == [hammerName])
precondition(catalog.suggestions(for: "черновик", group: .chest).used.isEmpty)
let hits = catalog.suggestions(for: "  ХаМмЕр ", group: .legs).used
precondition(hits.count == 1 && hits[0].name == hammerName)
precondition(catalog.suggestions(for: "в\t ХАММЕРЕ    на", group: .back).used.count == 1)
let picked = hits[0].makeExercise()
precondition(picked.id != customCard.id && picked.sets.isEmpty && picked.muscleGroup == .chest)
let priorJournal = customJournal
customJournal.days[followingDay, default: []].append(picked)
precondition(!customJournal.introducesDuplicates(comparedTo: priorJournal))
customJournal = try reload(customJournal)
let continued = ExerciseHistory(exercise: picked, journal: customJournal)
precondition(continued.latest?.source.id == customCard.sets.first?.id && continued.latest?.value == 95)
let repeated = ExerciseCatalog(journal: customJournal).suggestions(for: "хаммер", group: .chest)
precondition(repeated.used.count == 1 && repeated.standard.isEmpty)
var duplicateAttempt = customJournal
duplicateAttempt.days[followingDay]?.append(hits[0].makeExercise())
precondition(duplicateAttempt.introducesDuplicates(comparedTo: customJournal))

// Exact keys deduplicate variants, while related names stay independent.
let hammerHigh = "Жим в хаммере на верх"
customJournal.days["2026-03-12"] = [
    Exercise(name: "Жим  В Хаммере на низ", lastUsedAt: instant(10)),
    Exercise(name: hammerHigh, lastUsedAt: instant(12)),
    Exercise(name: " \t ", lastUsedAt: instant(13))
]
let both = ExerciseCatalog(journal: customJournal).suggestions(for: "хаммер", group: .chest).used
precondition(Set(both.map(\.name)) == [hammerName, hammerHigh])
precondition(ExerciseHistory(exercise: both.first { $0.name == hammerHigh }!.makeExercise(),
                             journal: customJournal).days.isEmpty)

// Recent and built-in choices never repeat the same key. Full search goes beyond the recent list.
let pullCatalog = ExerciseCatalog(journal: persistedWeights)
let pullResults = pullCatalog.suggestions(for: "подтяг", group: .back)
precondition(pullResults.used.count == 1 && pullResults.standard.isEmpty)
let newPull = pullResults.used[0].makeExercise()
precondition(newPull.bodyweight == true && ExerciseHistory(exercise: newPull, journal: persistedWeights).points.count == 5)
var many = JournalData()
many.days[customDay] = (1...9).map { Exercise(name: "Вариант \($0)", lastUsedAt: instant(Double($0))) }
let manyCatalog = ExerciseCatalog(journal: many)
let recents = manyCatalog.suggestions(for: "", group: .chest).used
precondition(recents.count == 6 && recents.first?.name == "Вариант 9")
precondition(manyCatalog.suggestions(for: "вариант 1", group: .other).used.first?.name == "Вариант 1")

// Move the complete, saved workout across a month boundary using local clock time.
let targetDay = "2025-03-01"
let targetStart = JournalDay.date(for: targetDay)!.addingTimeInterval(15 * 60)
let targetEnd = targetStart.addingTimeInterval(87 * 60)
var sourceJournal = beforeMidnightEdit
sourceJournal.notes[workoutKey] = "Темп 3–1"
sourceJournal.bodyMassByDay = [workoutKey: WorkoutBodyMass(id: UUID(), kilograms: 77.5)]
sourceJournal.days[workoutKey]?.append(pullUp)
let sourceHistory = ExerciseHistory(exercise: savedExercise, journal: sourceJournal)
var movedJournal = sourceJournal
let movedWorkout = try movedJournal.editTime(of: corrected, start: targetStart, end: targetEnd)
precondition(movedWorkout.day == targetDay && movedWorkout.id == corrected.id)
precondition(movedWorkout.status == .completed && movedWorkout.kilograms == corrected.kilograms)
precondition(movedWorkout.startedAt == targetStart && movedWorkout.endedAt == targetEnd)
precondition(movedWorkout.duration == 5220 && movedWorkout.intervalText == "00:15–01:42")
precondition(movedJournal.isValidWorkoutUpdate(from: sourceJournal))
precondition(!movedJournal.introducesDuplicates(comparedTo: sourceJournal))
movedJournal = try reload(movedJournal)
precondition(movedJournal.firstCompletion(on: workoutKey) == nil && movedJournal.days[workoutKey] == nil)
precondition(movedJournal.notes[workoutKey] == nil && movedJournal.bodyMassByDay?[workoutKey] == nil)
precondition(movedJournal.firstCompletion(on: targetDay) == movedWorkout)
precondition(movedJournal.days[targetDay] == sourceJournal.days[workoutKey])
precondition(movedJournal.notes[targetDay] == sourceJournal.notes[workoutKey])
precondition(movedJournal.bodyMassByDay?[targetDay] == sourceJournal.bodyMassByDay?[workoutKey])
precondition(movedJournal.workoutDays == sourceJournal.workoutDays.subtracting([workoutKey]).union([targetDay]))
precondition(movedJournal.canStart(on: workoutKey) && !movedJournal.canStart(on: targetDay))
let movedHistory = ExerciseHistory(exercise: savedExercise, journal: movedJournal)
precondition(movedHistory.points.map(\.source) == sourceHistory.points.map(\.source))
precondition(movedHistory.latest?.date == JournalDay.date(for: targetDay))
precondition(ExerciseHistory(exercise: pullUp, journal: movedJournal).latest?.bodyMass == 77.5)
var partialMove = movedJournal
partialMove.days = sourceJournal.days
precondition(!partialMove.isValidWorkoutUpdate(from: sourceJournal))

// Editing the end alone can cross midnight without creating a second calendar mark.
var endOnly = sourceJournal
let extended = try endOnly.editTime(of: corrected, start: corrected.startedAt, end: midnightEnd)
precondition(extended.day == workoutKey && extended.duration == 21900)
precondition(endOnly.days == sourceJournal.days && endOnly.workoutDays == sourceJournal.workoutDays)
precondition(endOnly.isValidWorkoutUpdate(from: sourceJournal))
let beforeClockEdit = endOnly
let clockEdit = try endOnly.editTime(of: extended, start: localTime(19, 0), end: localTime(20, 0))
precondition(clockEdit.day == workoutKey && clockEdit.duration == 3600)
precondition(endOnly.isValidWorkoutUpdate(from: beforeClockEdit))
precondition(endOnly.days == sourceJournal.days && endOnly.workoutDays == sourceJournal.workoutDays)

// Occupied legacy, active, and completed days reject the whole operation before any mutation.
func checkOccupied(_ original: JournalData, _ key: String) throws {
    let date = JournalDay.date(for: key)!
    var attempt = original
    do {
        _ = try attempt.editTime(of: corrected, start: date, end: date.addingTimeInterval(3600))
        preconditionFailure("An occupied workout was overwritten")
    } catch WorkoutTimeError.occupied {
        precondition(WorkoutTimeError.occupied.localizedDescription == "На эту дату уже записана тренировка")
    }
    precondition(attempt == original)
}
try checkOccupied(sourceJournal, anotherKey)
var occupied = sourceJournal
precondition(occupied.startWorkout(on: targetDay, manualWeight: 78, at: targetStart))
try checkOccupied(occupied, targetDay)
precondition(occupied.finishWorkout(id: occupied.currentWorkout!.id, manualWeight: 78, at: targetEnd))
try checkOccupied(occupied, targetDay)

// Legacy duplicates must move intact, without reviving a stale timer on either date.
var oldMove = fixedDuplicate
oldMove.days[workoutKey]?.append(savedExercise.templateCopy)
let beforeOldMove = oldMove
let visibleMove = try oldMove.editTime(of: corrected, start: targetStart, end: targetEnd)
precondition(oldMove.isValidWorkoutUpdate(from: beforeOldMove))
precondition(!oldMove.introducesDuplicates(comparedTo: beforeOldMove))
oldMove = try reload(oldMove)
precondition(oldMove.firstCompletion(on: targetDay) == visibleMove && oldMove.completions(on: targetDay).count == 2)
precondition(oldMove.currentWorkout == nil && !oldMove.workoutDays.contains(workoutKey))
precondition(oldMove.days[targetDay] == beforeOldMove.days[workoutKey])

// Feed full paths, including the final position, to the same classifier used by the scroll view.
func swipe(_ points: [(CGFloat, CGFloat)], startX: CGFloat = 195) -> DayStep? {
    guard var gesture = DaySwipe(start: CGPoint(x: startX, y: 0), width: 390),
          let end = points.last else { return nil }
    for (x, y) in points.dropLast() {
        guard gesture.track(CGPoint(x: startX + x, y: y)) else { return nil }
    }
    return gesture.finish(at: CGPoint(x: startX + end.0, y: end.1))
}

precondition(swipe([(-15, 2), (-75, 12), (-150, 17)]) == .next)
precondition(swipe([(160, -15)]) == .previous)
precondition(swipe([(-55, 1)]) == nil)
precondition(swipe([(85, 2), (25, 0), (120, 0)]) == nil)
precondition(swipe([(-80, 5), (95, 4)]) == nil)
precondition(swipe([(3, 18), (155, 20)]) == nil)
precondition(swipe([(-90, -100)]) == nil)
precondition(swipe([(120, 0)], startX: 10) == nil)
precondition(swipe([(-120, 0)], startX: 372) == nil)
for dy in stride(from: -1200, through: 1200, by: 20) {
    precondition(swipe([(CGFloat(dy) * 0.3, CGFloat(dy))]) == nil)
}

var navigation = JournalData()
let jan31 = JournalDay.date(for: "2026-01-31")!
navigation.days["2026-01-31"] = (1...35).map {
    Exercise(name: "Тяга \($0)", sets: [eighty, ninety])
}
navigation.days["2026-02-02"] = [pullUp]
navigation.days["2026-01-31"]?[0].sets[0].weight = "86"
precondition(navigation.startWorkout(on: "2026-01-31", manualWeight: 78, at: start))
let runningTimer = navigation.currentWorkout!
let feb1 = swipe([(-160, 10)])!.applying(to: jan31)
precondition(JournalDay.key(for: feb1) == "2026-02-01" && navigation.days[JournalDay.key(for: feb1)] == nil)
let feb2 = DayStep.next.applying(to: feb1)
precondition(navigation.days[JournalDay.key(for: feb2)] == [pullUp])
navigation = try reload(navigation)
let back = swipe([(90, -3)])!.applying(to: DayStep.previous.applying(to: feb2))
precondition(back == jan31 && navigation.currentWorkout == runningTimer)
precondition(navigation.currentWorkout?.day == "2026-01-31" && runningTimer.elapsed(at: instant(120)) == 120)
precondition(navigation.days[JournalDay.key(for: back)]?.first?.sets.first?.weight == "86")
print("Journal, history, workouts, calendar, exercises and day swipes passed")
