import Foundation

/// The measures of the Board in a window of a given width: one module, or two side by side, from the leading edge.
struct BoardLayout: Equatable {
    static let gap: CGFloat = 12
    static let corner: CGFloat = 22
    /// Where the large title and the lists start.
    static let margin: CGFloat = 20

    let accessibility: Bool
    let columns: Int
    let module: CGFloat
    let width: CGFloat
    /// Whether each tile gets a row of its own.
    let single: Bool

    init(width window: CGFloat, accessibility: Bool) {
        self.accessibility = accessibility
        let available = max(0, window - 2 * Self.margin)
        columns = available >= 616 && !accessibility ? 2 : 1
        width = min(available, columns == 2 ? 896 : 440)
        module = columns == 2 ? (width - 16) / 2 : width
        single = accessibility || module < 300
    }

    func size(of family: MiniAppWidgetFamily) -> CGSize {
        let small = max(0, (module - Self.gap) / 2)
        switch family {
        case .systemLarge: return CGSize(width: module, height: module)
        case .systemMedium: return CGSize(width: module, height: small)
        default:
            let side = single ? min(module, 200) : small
            return CGSize(width: side, height: side)
        }
    }
}
