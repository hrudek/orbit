import Foundation
import Testing

struct DataCatalogTests {
    @Test func fixedKeysKeepTheirKindsAndSources() throws {
        #expect(DataCatalog.binding(for: "health.steps.today")?.source == .steps)
        #expect(DataCatalog.binding(for: "date.now")?.kind == .date)
        let asleep = try #require(DataCatalog.binding(for: "health.sleep.asleep"))
        #expect(asleep.kind == .number)
        #expect(asleep.display == .duration)
        #expect(asleep.source == .health(.sleep(.asleep)))
        #expect(DataCatalog.binding(for: "health.workout.last.type")?.kind == .text)
        #expect(DataCatalog.key(for: .workout(.weekCount)) == "health.workout.week.count")
        #expect(DataCatalog.key(for: .characteristic(.bloodType)) == "health.characteristic.bloodType")
    }

    @Test func healthTypesGetTheAggregationsOfTheirClass() throws {
        let resting = try #require(DataCatalog.binding(for: "health.restingHeartRate.latest"))
        #expect(resting.display == .symbol)
        #expect(resting.symbol == "/min")
        #expect(DataCatalog.binding(for: "health.restingHeartRate.latestDate")?.kind == .date)
        #expect(DataCatalog.binding(for: "health.restingHeartRate.today") == nil)

        let energy = try #require(DataCatalog.binding(for: "health.activeEnergyBurned.today"))
        #expect(energy.display == .energy)
        #expect(DataCatalog.binding(for: "health.distanceWalkingRunning.avg7d")?.display == .distance)
        #expect(DataCatalog.binding(for: "health.flightsClimbed.sum7d")?.kind == .number)
        #expect(DataCatalog.binding(for: "health.flightsClimbed.latest") == nil)

        #expect(DataCatalog.binding(for: "health.mindfulSession.durationToday")?.display == .duration)
        #expect(DataCatalog.binding(for: "health.headache.countToday")?.display == .count)
        #expect(DataCatalog.binding(for: "health.headache.today") == nil)
        #expect(DataCatalog.binding(for: "health.headache.latestValue")?.kind == .text)
        #expect(DataCatalog.binding(for: "health.menopausalState.latestValue")?.kind == .text)
        #expect(DataCatalog.binding(for: "health.mindfulSession.latestValue") == nil)

        #expect(DataCatalog.binding(for: "health.sleepAnalysis.countToday") == nil)
        #expect(DataCatalog.binding(for: "health.unknownType.latest") == nil)
        #expect(DataCatalog.binding(for: "health.heartRate") == nil)
        #expect(DataCatalog.binding(for: "calendar.events.today") == nil)
    }

    @Test func categoryValuesCountOnlyWhatTheTypeSays() throws {
        let stand = try #require(DataCatalog.healthType(id: "appleStandHour"))
        #expect(stand.counts(categoryValue: 0))
        #expect(!stand.counts(categoryValue: 1))
        let headache = try #require(DataCatalog.healthType(id: "headache"))
        #expect(headache.counts(categoryValue: 3))
        #expect(!headache.counts(categoryValue: 1))
        #expect(try #require(DataCatalog.healthType(id: "mindfulSession")).counts(categoryValue: 0))
    }

    @Test func schemaAndDocsListEveryKey() throws {
        let schema = try AIFixtures.schema()
        let doc = try String(contentsOf: Fixtures.docURL("miniapp-format.md"), encoding: .utf8)
        let anyOf = try #require(schema["$defs"]?["dataKey"]?["anyOf"]?.array)
        let fixed = Set(anyOf.first?["enum"]?.array?.compactMap(\.string) ?? [])
        let patterns = try anyOf.dropFirst().compactMap { $0["pattern"]?.string }.map { try Regex($0) }
        func schemaAccepts(_ key: String) -> Bool {
            fixed.contains(key) || patterns.contains { key.wholeMatch(of: $0) != nil }
        }
        for binding in DataCatalog.sourceKeys {
            #expect(fixed.contains(binding.key))
            #expect(doc.contains("| `\(binding.key)` |"))
        }
        for type in DataCatalog.healthTypes {
            #expect(doc.contains("| `\(type.id)` |"))
            for spec in type.aggregations {
                #expect(schemaAccepts("health.\(type.id).\(spec.aggregation.rawValue)"))
            }
        }
        #expect(!schemaAccepts("health.restingHeartRate.today"))
        #expect(!schemaAccepts("health.sleepAnalysis.countToday"))
        #expect(!schemaAccepts("health.mindfulSession.latestValue"))
        let formats = schema["$defs"]?["format"]?["enum"]?.array?.compactMap(\.string)
        #expect(formats?.contains("duration") == true)
        #expect(formats?.contains("unit") == true)
    }

    @Test func noDataTexts() throws {
        #expect(DataCatalog.noDataText(for: .health(.sleep(.asleep))) == "No sleep data")
        let resting = try #require(DataCatalog.healthType(id: "restingHeartRate"))
        #expect(DataCatalog.noDataText(for: .health(.sample(resting, .latest))) == "No data for “Resting heart rate”")
        #expect(DataCatalog.availableSummary.hasPrefix("Date and time, Steps, Sleep"))
    }
}

struct UnitFormatterTests {
    func context(_ locale: String, _ points: [String: DataValue]) -> DataContext {
        let now = Fixtures.date("2026-12-12T09:00:00Z")
        return DataContext(snapshot: DataSnapshot(points: points.mapValues { DataPoint($0, updatedAt: now) }),
                           date: now, locale: Locale(identifier: locale), timeZone: Fixtures.berlin)
    }

    let sample: [String: DataValue] = [
        "health.sleep.asleep": .number(7 * 3600 + 32 * 60),
        "health.sleep.deep": .number(45 * 60),
        "health.distanceWalkingRunning.today": .number(4200),
        "health.activeEnergyBurned.today": .number(420.4),
        "health.bodyTemperature.latest": .number(36.6),
        "health.bodyMass.latest": .number(72.5),
        "health.height.latest": .number(1.8),
        "health.oxygenSaturation.latest": .number(0.97),
        "health.restingHeartRate.latest": .number(58),
        "health.dietaryWater.today": .number(1500),
        "health.walkingSpeed.latest": .number(1.25),
        "health.workout.last.type": .text("Running"),
        "health.distanceSwimming.today": .number(1500),
        "health.underwaterDepth.latest": .number(12.5),
    ]

    func render(_ locale: String, _ template: String) -> String {
        TextTemplate.render(template, in: context(locale, sample))
            .replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    @Test func weatherTemperaturesRoundTiesTowardPositiveInfinity() {
        let keys = ["weather.temperature", "weather.high", "weather.low"] + (1...6).map { "weather.hour\($0).temperature" }
        for (degrees, expected) in [(6.5, "7"), (7.5, "8"), (-6.5, "-6"), (0.5, "1"), (-0.5, "0"), (-0.0, "0"), (6.4, "6"), (-6.6, "-7")] {
            let celsius = context("de_DE", Dictionary(uniqueKeysWithValues: keys.map { ($0, DataValue.number(degrees)) }))
            let converted = (degrees - 32) * 5 / 9
            let fahrenheit = context("en_US", Dictionary(uniqueKeysWithValues: keys.map { ($0, DataValue.number(converted)) }))
            for key in keys {
                #expect(celsius.format(.binding(key), as: .number) == expected)
                #expect(celsius.format(key: key, as: .plain) == expected)
                #expect(TextTemplate.render("{\(key)}°", in: celsius) == "\(expected)°")
                #expect(celsius.format(key: key, as: .unit) == "\(expected)\u{00A0}°C")
                #expect(fahrenheit.format(key: key, as: .unit) == "\(expected)\u{00A0}°F")
            }
        }
    }

    @Test func weatherRoundingPreservesRawValuesAndOtherDisplays() {
        let data = context("en_US", ["weather.low": .number(6.5), "weather.precipitation": .number(0.5),
                                     "health.bodyTemperature.latest": .number(36.5), "health.steps.today": .number(6.5)])
        #expect(TextTemplate.render("T: {weather.low:number}°", in: data) == "T: 7°")
        #expect(data.format(key: "weather.low", as: .unit) == "44\u{00A0}°F")
        #expect(data.number(.binding("weather.low")) == 6.5)
        #expect(data.format(key: "weather.low", as: .decimal) == "6.5")
        let zero = context("en_US", ["weather.temperature": .number(-0.0)])
        #expect(zero.format(key: "weather.temperature", as: .decimal) == "0.0")
        #expect(data.format(key: "weather.precipitation", as: .unit) == "50%")
        #expect(data.format(key: "health.bodyTemperature.latest", as: .unit) == "97.7\u{00A0}°F")
        #expect(data.format(key: "health.steps.today", as: .number) == "6")
        #expect(data.format(.constant(6.5), as: .number) == "6")
    }

    @Test func germanUsesMetricUnitsAndGermanDurations() {
        #expect(render("de_DE", "{health.sleep.asleep:duration}") == "7 Std., 32 Min.")
        #expect(render("de_DE", "{health.sleep.deep:unit}") == "45 Min.")
        #expect(render("de_DE", "{health.distanceWalkingRunning.today:unit}") == "4,2 km")
        #expect(render("de_DE", "{health.activeEnergyBurned.today:unit}") == "420 kcal")
        #expect(render("de_DE", "{health.bodyTemperature.latest:unit}") == "36,6 °C")
        #expect(render("de_DE", "{health.bodyMass.latest:unit}") == "72,5 kg")
        #expect(render("de_DE", "{health.height.latest:unit}") == "1,80 m")
        #expect(render("de_DE", "{health.oxygenSaturation.latest:unit}") == "97 %")
        #expect(render("de_DE", "{health.restingHeartRate.latest:unit}") == "58 /min")
        #expect(render("de_DE", "{health.dietaryWater.today:unit}") == "1,5 l")
        #expect(render("de_DE", "{health.walkingSpeed.latest:unit}") == "4,5 km/h")
        #expect(render("de_DE", "{health.workout.last.type}") == "Running")
        #expect(render("de_DE", "{health.distanceSwimming.today:unit}") == "1.500 m")
        #expect(render("de_DE", "{health.underwaterDepth.latest:unit}") == "12,5 m")
        #expect(render("de_DE", "{health.distanceWalkingRunning.today:number}") == "4.200")
    }

    @Test func usEnglishUsesImperialUnits() {
        #expect(render("en_US", "{health.sleep.asleep:duration}") == "7 hr, 32 min")
        #expect(render("en_US", "{health.distanceWalkingRunning.today:unit}") == "2.61 mi")
        #expect(render("en_US", "{health.bodyTemperature.latest:unit}") == "97.9 °F")
        #expect(render("en_US", "{health.bodyMass.latest:unit}") == "159.8 lb")
        #expect(render("en_US", "{health.height.latest:unit}") == "5′ 11″")
        #expect(render("en_US", "{health.dietaryWater.today:unit}") == "50.7 fl oz")
        #expect(render("en_US", "{health.walkingSpeed.latest:unit}") == "2.8 mph")
        #expect(render("en_US", "{health.distanceSwimming.today:unit}") == "1,640 yd")
        #expect(render("en_US", "{health.underwaterDepth.latest:unit}") == "41 ft")
    }

    @Test func otherRegionsFollowTheirOwnFormats() {
        #expect(render("fr_FR", "{health.sleep.asleep:duration}") == "7 h et 32 min")
        #expect(render("fr_FR", "{health.distanceWalkingRunning.today:unit}") == "4,2 km")
        #expect(render("en_GB", "{health.distanceWalkingRunning.today:unit}") == "2.61 mi")
        #expect(render("en_GB", "{health.bodyMass.latest:unit}") == "72.5 kg")
        #expect(render("en_GB", "{health.bodyTemperature.latest:unit}") == "36.6 °C")
        #expect(render("ja_JP", "{health.sleep.asleep:duration}") == "7時間 32分")
    }

    @Test func constantsAndUnknownKeysStayPlain() {
        let context = context("de_DE", sample)
        #expect(context.format(.constant(28_800), as: .unit) == "28.800")
        #expect(context.format(.constant(28_800), as: .duration) == "8 Std.")
        #expect(context.format(.binding("health.sleep.rem"), as: .unit) == "–")
    }
}
