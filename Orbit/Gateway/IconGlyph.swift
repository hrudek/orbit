enum IconGlyph {
    static let dark: UInt32 = 0x17191C
    private static let darkLuminance = 0.0085

    static func isDark(onLuminances tints: [Double]) -> Bool {
        let dark = tints.map { ($0 + 0.05) / (darkLuminance + 0.05) }.min() ?? 1
        let white = tints.map { 1.05 / ($0 + 0.05) }.min() ?? 1
        return dark > white
    }
}
