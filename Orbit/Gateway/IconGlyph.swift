enum IconGlyph {
    static let dark: UInt32 = 0x17191C

    static func isDark(onLuminance tile: Double) -> Bool {
        1.05 / (tile + 0.05) < 3
    }
}
