import Foundation
import Testing

struct SleepAnalysisTests {
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Fixtures.berlin
        return calendar
    }

    func sample(_ start: String, _ end: String, _ stage: SleepSample.Stage) -> SleepSample {
        SleepSample(start: Fixtures.date("2026-12-\(start):00+01:00"), end: Fixtures.date("2026-12-\(end):00+01:00"), stage: stage)
    }

    /// The Watch records stages, the iPhone a coarse in-bed and asleep span over the same night.
    var night: [SleepSample] {
        [
            sample("11T22:30", "12T07:00", .inBed),
            sample("11T23:00", "12T06:30", .asleepUnspecified),
            sample("11T23:00", "12T01:00", .core),
            sample("12T01:00", "12T02:30", .deep),
            sample("12T02:30", "12T03:00", .awake),
            sample("12T03:00", "12T05:00", .rem),
            sample("12T05:00", "12T06:30", .core),
        ]
    }

    @Test func overlappingSourcesCountEachMomentOnce() throws {
        let sessions = SleepAnalysis.sessions(from: night)
        #expect(sessions.count == 1)
        let session = try #require(sessions.first)
        #expect(session.start == Fixtures.date("2026-12-11T22:30:00+01:00"))
        #expect(session.end == Fixtures.date("2026-12-12T07:00:00+01:00"))
        #expect(session.duration(.core) == 3.5 * 3600)
        #expect(session.duration(.deep) == 1.5 * 3600)
        #expect(session.duration(.rem) == 2 * 3600)
        #expect(session.duration(.awake) == 0.5 * 3600)
        #expect(session.duration(.asleepUnspecified) == 0)
        #expect(session.asleep == 7 * 3600)
        #expect(session.inBed == 8.5 * 3600)
    }

    @Test func awakeFromOneSourceWinsOverAnotherSourcesStage() throws {
        let samples = [sample("11T23:00", "12T03:00", .core), sample("12T01:00", "12T01:30", .awake)]
        let session = try #require(SleepAnalysis.sessions(from: samples).first)
        #expect(session.duration(.awake) == 30 * 60)
        #expect(session.duration(.core) == 3.5 * 3600)
        #expect(session.asleep == 3.5 * 3600)
    }

    @Test func duplicateSamplesFromTwoSourcesDoNotAddUp() {
        let twice = [sample("11T23:00", "12T07:00", .asleepUnspecified), sample("11T23:00", "12T07:00", .asleepUnspecified)]
        #expect(SleepAnalysis.sessions(from: twice).map(\.asleep) == [8 * 3600])
    }

    @Test func aLongGapStartsANewSession() {
        let split = [sample("12T14:00", "12T14:30", .asleepUnspecified), sample("12T16:00", "12T16:20", .asleepUnspecified),
                     sample("12T16:50", "12T17:00", .asleepUnspecified)]
        #expect(SleepAnalysis.sessions(from: split).map(\.asleep) == [30 * 60, 30 * 60])
    }

    @Test func lastNightIsTheLatestMainSleepNotAnAfternoonNap() throws {
        let nap = sample("12T14:00", "12T14:40", .asleepUnspecified)
        let previous = [sample("10T23:00", "11T06:00", .asleepUnspecified)]
        let samples = previous + night + [nap]
        let evening = try #require(SleepAnalysis.lastNight(from: samples, now: Fixtures.date("2026-12-12T21:00:00+01:00")))
        #expect(evening.asleep == 7 * 3600)
        let afterMidnight = try #require(SleepAnalysis.lastNight(from: samples, now: Fixtures.date("2026-12-13T01:00:00+01:00")))
        #expect(afterMidnight.end == Fixtures.date("2026-12-12T07:00:00+01:00"))
        let nextMorning = try #require(SleepAnalysis.lastNight(from: samples, now: Fixtures.date("2026-12-13T08:00:00+01:00")))
        #expect(nextMorning.asleep.rounded() == 40 * 60)
        #expect(SleepAnalysis.lastNight(from: samples, now: Fixtures.date("2026-12-13T15:00:00+01:00")) == nil)
        #expect(SleepAnalysis.lastNight(from: [], now: Fixtures.date("2026-12-12T21:00:00+01:00")) == nil)
    }

    @Test func anOngoingNightDoesNotCountBeforeItEnds() {
        let now = Fixtures.date("2026-12-12T05:00:00+01:00")
        #expect(SleepAnalysis.lastNight(from: night, now: now) == nil)
    }

    @Test func weeklyAverageTakesTheLongestSessionPerDay() throws {
        let samples = night + [
            sample("12T14:00", "12T14:40", .asleepUnspecified),
            sample("10T23:00", "11T06:00", .asleepUnspecified),
            sample("01T23:00", "02T09:00", .asleepUnspecified),
        ]
        let average = SleepAnalysis.averageAsleep(from: samples, now: Fixtures.date("2026-12-12T21:00:00+01:00"), calendar: calendar)
        #expect(average.map { $0.rounded() } == 25_200.0)
        #expect(SleepAnalysis.averageAsleep(from: [], now: .now, calendar: calendar) == nil)
    }

    @Test func sleepPointsExpireADayAfterWaking() throws {
        let windows = HealthWindows(now: Fixtures.date("2026-12-12T21:00:00+01:00"), calendar: calendar)
        let points = HealthAggregates.sleep(night, windows: windows)
        #expect(points["health.sleep.asleep"]?.value == .number(7 * 3600))
        #expect(points["health.sleep.bedtime"]?.value == .date(Fixtures.date("2026-12-11T22:30:00+01:00")))
        #expect(points["health.sleep.wakeTime"]?.expiresAt == Fixtures.date("2026-12-13T07:00:00+01:00"))
        #expect(points["health.sleep.asleepAvg7d"]?.value == .number(7 * 3600))
        #expect(points.count == SleepField.allCases.count)
        let context = DataContext(snapshot: DataSnapshot(points: points), date: Fixtures.date("2026-12-13T07:00:00+01:00"))
        #expect(context.value(for: "health.sleep.asleep") == nil)
        #expect(HealthAggregates.sleep([], windows: windows).isEmpty)
    }
}

struct CategoryAggregateTests {
    var windows: HealthWindows {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Fixtures.berlin
        return HealthWindows(now: Fixtures.date("2026-12-12T18:00:00+01:00"), calendar: calendar)
    }

    func entry(_ start: String, minutes: Double, value: Int = 0) -> CategoryEntry {
        let date = Fixtures.date("2026-12-\(start):00+01:00")
        return CategoryEntry(start: date, end: date.addingTimeInterval(minutes * 60), value: value)
    }

    @Test func mindfulMinutesCountOverlapsOnce() throws {
        let type = try #require(DataCatalog.healthType(id: "mindfulSession"))
        let entries = [entry("12T07:00", minutes: 10), entry("12T07:05", minutes: 10), entry("11T23:55", minutes: 10),
                       entry("10T08:00", minutes: 20)]
        #expect(HealthAggregates.category(type, .durationToday, entries: entries, windows: windows) == .number(20 * 60))
        #expect(HealthAggregates.category(type, .countToday, entries: entries, windows: windows) == .number(2))
        #expect(HealthAggregates.category(type, .count7d, entries: entries, windows: windows) == .number(2))
        #expect(HealthAggregates.category(type, .duration7d, entries: entries, windows: windows) == .number(25 * 60))
        #expect(HealthAggregates.category(type, .latestDate, entries: entries, windows: windows)
            == .date(Fixtures.date("2026-12-12T07:05:00+01:00")))
    }

    @Test func standHoursCountOnlyHoursStood() throws {
        let type = try #require(DataCatalog.healthType(id: "appleStandHour"))
        let entries = [entry("12T08:00", minutes: 60, value: 0), entry("12T09:00", minutes: 60, value: 1),
                       entry("12T10:00", minutes: 60, value: 0)]
        #expect(HealthAggregates.category(type, .countToday, entries: entries, windows: windows) == .number(2))
    }

    @Test func symptomsMarkedNotPresentDoNotCount() throws {
        let type = try #require(DataCatalog.healthType(id: "headache"))
        let entries = [entry("12T08:00", minutes: 0, value: 1), entry("12T09:00", minutes: 0, value: 3)]
        #expect(HealthAggregates.category(type, .countToday, entries: entries, windows: windows) == .number(1))
        #expect(HealthAggregates.category(type, .latestDate, entries: [entry("12T08:00", minutes: 0, value: 1)], windows: windows) == nil)
    }

    @Test func todayValuesReadZeroAfterMidnightAndWeekValuesExpire() {
        let today = windows.point(.number(3), for: .countToday)
        #expect(today.expiresAt == Fixtures.date("2026-12-13T00:00:00+01:00"))
        #expect(today.expiredValue == .number(0))
        #expect(windows.point(.number(3), for: .avg7d).expiredValue == nil)
        #expect(windows.point(.number(3), for: .latest).expiresAt == nil)
        #expect(windows.range(for: .sum7d) == Fixtures.date("2026-12-05T00:00:00+01:00")..<Fixtures.date("2026-12-12T00:00:00+01:00"))
    }
}

struct StateOfMindAndActivityTests {
    var windows: HealthWindows {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Fixtures.berlin
        return HealthWindows(now: Fixtures.date("2026-12-12T18:00:00+01:00"), calendar: calendar)
    }

    func mood(_ day: String, _ valence: Double, labels: [String] = []) -> MoodEntry {
        MoodEntry(date: Fixtures.date("2026-12-\(day):00+01:00"), valence: valence, feeling: "angenehm", kind: "Gefühl",
                  labels: labels, associations: [])
    }

    @Test func stateOfMindShowsTheLatestEntryAndTheWeekBeforeToday() {
        let latest = mood("12T08:00", 0.5, labels: ["Ruhig", "Dankbar"])
        let week = [mood("05T09:00", -0.25), mood("10T21:00", 0.75), mood("04T23:00", 1)]
        let points = HealthAggregates.stateOfMind(latest: latest, week: week + [latest], windows: windows)
        #expect(points["health.stateOfMind.latest.valence"]?.value == .number(0.5))
        #expect(points["health.stateOfMind.latest.feeling"]?.value == .text("angenehm"))
        #expect(points["health.stateOfMind.latest.labels"]?.value == .text("Ruhig, Dankbar"))
        #expect(points["health.stateOfMind.latest.associations"] == nil)
        #expect(points["health.stateOfMind.count7d"]?.value == .number(2))
        #expect(points["health.stateOfMind.valenceAvg7d"]?.value == .number(0.25))
    }

    @Test func withoutEntriesOnlyTheWeekCountIsKnown() {
        let points = HealthAggregates.stateOfMind(latest: nil, week: [], windows: windows)
        #expect(points.keys.sorted() == ["health.stateOfMind.count7d"])
    }

    func rings(movesInTime: Bool) -> ActivityRings {
        ActivityRings(movesInTime: movesInTime, activeEnergy: 300, activeEnergyGoal: 600, moveTime: 1800, moveTimeGoal: 2400,
                      exerciseTime: 900, exerciseGoal: 1800, standHours: 6, standGoal: 12)
    }

    @Test func moveRingFollowsTheCalorieMode() {
        let points = HealthAggregates.activity(rings(movesInTime: false), windows: windows)
        #expect(points["health.activity.move"]?.value == .number(300))
        #expect(points["health.activity.moveProgress"]?.value == .number(0.5))
        #expect(points["health.activity.moveTime"] == nil)
        #expect(points["health.activity.move"]?.expiredValue == .number(0))
    }

    @Test func moveRingFollowsTheMoveTimeMode() {
        let points = HealthAggregates.activity(rings(movesInTime: true), windows: windows)
        #expect(points["health.activity.move"] == nil)
        #expect(points["health.activity.moveGoal"] == nil)
        #expect(points["health.activity.moveTime"]?.value == .number(1800))
        #expect(points["health.activity.moveTimeGoal"]?.value == .number(2400))
        #expect(points["health.activity.moveProgress"]?.value == .number(0.75))
        #expect(points["health.activity.standGoal"]?.expiresAt == nil)
    }
}

struct HealthNoticeTests {
    let sleep = try! MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("examples/sleep.miniapp.json")))

    @Test func asksForAccessUntilItWasRequested() throws {
        let context = DataContext(snapshot: DataSnapshot())
        #expect(HealthNotice.notice(for: sleep, state: .notRequested, recordsRequested: false, readKeys: [], context: context) == .request)
        #expect(HealthNotice.notice(for: sleep, state: .unavailable, recordsRequested: false, readKeys: [], context: context) == nil)
        let hello = try ManifestExtractor.manifest(from: AIFixtures.manifestJSON).get()
        #expect(HealthNotice.notice(for: hello, state: .notRequested, recordsRequested: false, readKeys: [], context: context) == nil)
    }

    @Test func namesSourcesThatHadNoData() {
        let context = DataContext(snapshot: DataSnapshot())
        #expect(HealthNotice.notice(for: sleep, state: .requested, recordsRequested: false, readKeys: [], context: context) == nil)
        let read = Set(sleep.dataBindings)
        #expect(HealthNotice.notice(for: sleep, state: .requested, recordsRequested: false, readKeys: read, context: context) == .noData(["Keine Schlafdaten"]))
        let points = Dictionary(uniqueKeysWithValues: sleep.dataBindings.map { ($0, DataPoint(.number(1), updatedAt: .now)) })
        #expect(HealthNotice.notice(for: sleep, state: .requested, recordsRequested: false, readKeys: read,
                                    context: DataContext(snapshot: DataSnapshot(points: points))) == nil)
    }

    @Test func medicationsAskForTheirOwnSharingFromTheFirstLaunch() {
        var pills = sleep
        pills.dataBindings = ["health.medications.today.taken", "health.visionPrescription.latest.type"]
        let context = DataContext(snapshot: DataSnapshot())
        let records = ["Keine Medikamente freigegeben", "Keine Sehhilfen-Rezepte freigegeben"]
        // A fresh install has read nothing yet and still offers the step.
        #expect(HealthNotice.notice(for: pills, state: .notRequested, recordsRequested: false, readKeys: [], context: context)
            == .shareRecords(records: records, noData: []))
        // Once asked, only records that were read and are still empty show the card.
        #expect(HealthNotice.notice(for: pills, state: .notRequested, recordsRequested: true, readKeys: [], context: context) == nil)
        #expect(HealthNotice.notice(for: pills, state: .notRequested, recordsRequested: true, readKeys: Set(pills.dataBindings),
                                    context: context) == .shareRecords(records: records, noData: []))
        pills.dataBindings.append("health.sleep.asleep")
        #expect(HealthNotice.notice(for: pills, state: .notRequested, recordsRequested: false, readKeys: [], context: context) == .request)
        // Other sources without data keep their settings hint next to the sharing step.
        #expect(HealthNotice.notice(for: pills, state: .requested, recordsRequested: false, readKeys: ["health.sleep.asleep"],
                                    context: context) == .shareRecords(records: records, noData: ["Keine Schlafdaten"]))
    }
}

struct MedicationTests {
    var windows: HealthWindows {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Fixtures.berlin
        return HealthWindows(now: Fixtures.date("2026-12-12T18:00:00+01:00"), calendar: calendar)
    }

    func dose(_ time: String, _ name: String?, scheduled: Bool = true, _ status: MedicationDose.Status) -> MedicationDose {
        let date = Fixtures.date("2026-12-\(time):00+01:00")
        return MedicationDose(scheduledDate: scheduled ? date : nil, loggedAt: date, name: name, scheduled: scheduled, status: status)
    }

    @Test func countsTodaysDosesAndFindsTheLastOneTaken() {
        let doses = [
            dose("11T20:00", "Ibuprofen", .taken),
            dose("12T08:00", "Vitamin D", .taken),
            dose("12T12:00", "Ibuprofen", .skipped),
            dose("12T14:00", "Ibuprofen", .missed),
            dose("12T15:00", "Ibuprofen", scheduled: false, .taken),
            dose("12T17:00", "Vitamin D", .open),
        ]
        let points = HealthAggregates.medications(active: ["Ibuprofen", "Vitamin D"], doses: doses, windows: windows)
        #expect(points["health.medications.active.count"]?.value == .number(2))
        #expect(points["health.medications.active.names"]?.value == .text("Ibuprofen, Vitamin D"))
        #expect(points["health.medications.today.scheduled"]?.value == .number(4))
        #expect(points["health.medications.today.taken"]?.value == .number(2))
        #expect(points["health.medications.today.skipped"]?.value == .number(1))
        #expect(points["health.medications.today.missed"]?.value == .number(1))
        #expect(points["health.medications.today.taken"]?.expiredValue == .number(0))
        #expect(points["health.medications.lastTaken.name"]?.value == .text("Ibuprofen"))
        #expect(points["health.medications.lastTaken.date"]?.value == .date(Fixtures.date("2026-12-12T15:00:00+01:00")))
    }

    @Test func scheduledDosesCountForTheDayTheyWereDue() {
        let lateLog = MedicationDose(scheduledDate: Fixtures.date("2026-12-11T23:30:00+01:00"),
                                     loggedAt: Fixtures.date("2026-12-12T00:10:00+01:00"), name: "Ibuprofen", scheduled: true, status: .taken)
        let early = MedicationDose(scheduledDate: Fixtures.date("2026-12-12T08:00:00+01:00"),
                                   loggedAt: Fixtures.date("2026-12-11T23:50:00+01:00"), name: "Vitamin D", scheduled: true, status: .taken)
        let asNeeded = MedicationDose(scheduledDate: nil, loggedAt: Fixtures.date("2026-12-12T13:00:00+01:00"), name: "Ibuprofen",
                                      scheduled: false, status: .taken)
        let points = HealthAggregates.medications(active: ["Ibuprofen"], doses: [lateLog, early, asNeeded], windows: windows)
        #expect(points["health.medications.today.scheduled"]?.value == .number(1))
        #expect(points["health.medications.today.taken"]?.value == .number(2))
    }

    @Test func lastTakenShowsWhenTheDoseWasTakenNotWhenItWasDue() {
        func taken(due: String, at: String, _ name: String) -> MedicationDose {
            MedicationDose(scheduledDate: Fixtures.date("2026-12-\(due):00+01:00"), loggedAt: Fixtures.date("2026-12-\(at):00+01:00"),
                           name: name, scheduled: true, status: .taken)
        }
        let late = HealthAggregates.medications(active: ["Ibuprofen"], doses: [taken(due: "12T08:00", at: "12T10:30", "Ibuprofen")],
                                                windows: windows)
        #expect(late["health.medications.lastTaken.date"]?.value == .date(Fixtures.date("2026-12-12T10:30:00+01:00")))
        // Due after now (18:00) but already taken: it counts, at the time it was taken.
        let early = HealthAggregates.medications(active: ["Vitamin D"], doses: [taken(due: "12T20:00", at: "12T17:00", "Vitamin D")],
                                                 windows: windows)
        #expect(early["health.medications.lastTaken.date"]?.value == .date(Fixtures.date("2026-12-12T17:00:00+01:00")))
        #expect(early["health.medications.lastTaken.name"]?.value == .text("Vitamin D"))
    }

    @Test func dosesNotLoggedYetAreNotMissed() {
        let points = HealthAggregates.medications(active: ["Ibuprofen"], doses: [dose("12T12:00", "Ibuprofen", .open)], windows: windows)
        #expect(points["health.medications.today.missed"]?.value == .number(0))
        #expect(points["health.medications.today.scheduled"]?.value == .number(1))
    }

    @Test func withoutActiveMedicationsTheNamesAreMissing() {
        let points = HealthAggregates.medications(active: [], doses: [], windows: windows)
        #expect(points["health.medications.active.count"]?.value == .number(0))
        #expect(points["health.medications.active.names"] == nil)
        #expect(points["health.medications.lastTaken.date"] == nil)
    }
}
