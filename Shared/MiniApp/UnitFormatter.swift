import Foundation

struct UnitFormatter {
    var locale: Locale

    private static let nbsp = "\u{00A0}"

    private var usesMiles: Bool {
        locale.measurementSystem != .metric
    }

    private var isUS: Bool {
        locale.measurementSystem == .us
    }

    func string(_ value: Double, display: DataDisplay, symbol: String?) -> String {
        switch display {
        case .count:
            return number(value, digits: 0...0)
        case .decimal:
            return number(value, digits: 1...1)
        case .percent:
            return value.formatted(.percent.precision(.fractionLength(0...1)).locale(locale))
        case .duration:
            return duration(value)
        case .distance:
            return usesMiles ? unit(value / 1609.344, "mi", digits: 0...2) : unit(value / 1000, "km", digits: 0...2)
        case .height:
            guard isUS || locale.measurementSystem == .uk else { return unit(value, "m", digits: 2...2) }
            let inches = (value / 0.0254).rounded()
            return "\(Int(inches / 12))′\(Self.nbsp)\(Int(inches.truncatingRemainder(dividingBy: 12)))″"
        case .length:
            if usesMiles { return unit(value / 0.0254, "in", digits: 0...1) }
            return value < 1 ? unit(value * 100, "cm", digits: 0...1) : unit(value, "m", digits: 0...2)
        case .weight:
            return isUS ? unit(value / 0.45359237, "lb", digits: 0...1) : unit(value, "kg", digits: 0...1)
        case .energy:
            return unit(value, "kcal", digits: 0...0)
        case .temperature:
            let (degrees, symbol) = temperature(value)
            return unit(degrees, symbol, digits: 0...1)
        case .speed:
            return usesMiles ? unit(value * 3600 / 1609.344, "mph", digits: 0...1) : unit(value * 3.6, "km/h", digits: 0...1)
        case .water:
            if isUS { return unit(value / 29.5735295625, "fl oz", digits: 0...1) }
            return value < 1000 ? unit(value, "ml", digits: 0...0) : unit(value / 1000, "l", digits: 0...2)
        case .swimDistance:
            return isUS ? unit(value / 0.9144, "yd", digits: 0...0) : unit(value, "m", digits: 0...0)
        case .depth:
            return isUS ? unit(value / 0.3048, "ft", digits: 0...1) : unit(value, "m", digits: 0...1)
        case .symbol:
            return symbol.map { unit(value, $0, digits: 0...1) } ?? number(value, digits: 0...1)
        }
    }

    private func temperature(_ celsius: Double) -> (Double, String) {
        isUS ? (celsius * 9 / 5 + 32, "°F") : (celsius, "°C")
    }

    func weatherTemperature(_ celsius: Double, withUnit: Bool) -> String {
        let (degrees, symbol) = withUnit ? temperature(celsius) : (celsius, "")
        let lower = degrees.rounded(.down)
        let rounded = degrees - lower >= 0.5 ? lower + 1 : lower
        return withUnit ? unit(rounded, symbol, digits: 0...0) : number(rounded, digits: 0...0)
    }

    private func number(_ value: Double, digits: ClosedRange<Int>) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).locale(locale))
    }

    private func unit(_ value: Double, _ symbol: String, digits: ClosedRange<Int>) -> String {
        number(value, digits: digits) + Self.nbsp + symbol
    }

    private func duration(_ seconds: Double) -> String {
        let rounded = (max(seconds, 0) / 60).rounded() * 60
        let units: Set<Duration.UnitsFormatStyle.Unit> = rounded >= 3600 ? [.hours, .minutes] : [.minutes]
        return Duration.seconds(rounded).formatted(.units(allowed: units, width: .abbreviated).locale(locale))
    }
}
