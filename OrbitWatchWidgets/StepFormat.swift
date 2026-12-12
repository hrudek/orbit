import Foundation

enum StepFormat {
    /// Abbreviated where the locale has a short form (6.4K, 1.9万) and rounded down so the goal never shows early.
    /// Locales without one for this value (German thousands) get the exact count with their grouping.
    static func compact(_ steps: Int, locale: Locale = .current) -> String {
        let short = steps.formatted(.number.notation(.compactName)
            .precision(.significantDigits(1...2)).rounded(rule: .down).locale(locale))
        return short.contains(where: \.isLetter) ? short : steps.formatted(.number.locale(locale))
    }
}
