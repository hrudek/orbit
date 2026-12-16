import Foundation
import Testing

/// docs/fixtures/expressions.json, shared with integrations/executor-orbit/test/expression.test.ts.
struct ExpressionConformanceTests {
    struct Typed: Decodable {
        var number: Double?
        var text: String?
        var bool: Bool?
        var date: String?

        var value: MiniAppValue {
            if let number { return .number(number) }
            if let text { return .text(text) }
            if let bool { return .bool(bool) }
            return .date(Fixtures.date(date!))
        }

        var dataValue: DataValue {
            switch value {
            case .number(let number): .number(number)
            case .date(let date): .date(date)
            case .text(let text): .text(text)
            case .bool(let flag): .number(flag ? 1 : 0)
            }
        }
    }

    struct Case: Decodable {
        var expr: String?
        var template: String?
        var color: String?
        var data: [String: Typed]?
        var index: Int?
        var now: String?
        var timeZone: String?
        var locale: String?
        var expected: Typed?
        var error: Bool?
    }

    struct Defaults: Decodable {
        var now: String
        var timeZone: String
        var locale: String
    }

    struct File: Decodable {
        var defaults: Defaults
        var cases: [Case]
    }

    enum Outcome: Equatable {
        case value(MiniAppValue?)
        case error
    }

    @Test func sharedCases() throws {
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: Fixtures.docURL("fixtures/expressions.json")))
        #expect(file.cases.count >= 80)
        var failures: [String] = []
        for item in file.cases {
            let now = item.now ?? file.defaults.now
            let zone = item.timeZone ?? file.defaults.timeZone
            let locale = item.locale ?? file.defaults.locale
            let points = (item.data ?? [:]).mapValues { DataPoint($0.dataValue, updatedAt: Fixtures.date(now)) }
            var context = DataContext(snapshot: DataSnapshot(points: points), date: Fixtures.date(now),
                                      locale: Locale(identifier: locale), timeZone: TimeZone(identifier: zone)!)
            context.index = item.index
            let actual: Outcome
            if let color = item.color {
                let parsed = try? MiniAppColor(string: color)
                if case .computed(let computed)? = parsed, computed.error != nil {
                    actual = .error
                } else {
                    actual = parsed.map { .value($0.resolved(in: context).map { .text($0.string) }) } ?? .error
                }
            } else if let template = item.template {
                actual = (try? TextTemplate(template)).map { .value(.text($0.render(in: context))) } ?? .error
            } else {
                actual = (try? MiniAppExpression(item.expr!)).map { .value($0.evaluate(in: context)) } ?? .error
            }
            let expected: Outcome = item.error == true ? .error : .value(item.expected?.value)
            if actual != expected {
                failures.append("\(item.expr ?? item.template ?? item.color!) (\(now) \(zone) \(locale) index \(item.index.map(String.init) ?? "-")): got \(actual), expected \(expected)")
            }
        }
        #expect(failures == [])
    }
}
