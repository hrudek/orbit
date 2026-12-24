import Foundation

/// The measures of the Board in a window of a given width: one centered module, or two side by side.
struct BoardLayout: Equatable {
    static let gap: CGFloat = 12
    static let corner: CGFloat = 22

    let accessibility: Bool
    let columns: Int
    let module: CGFloat
    let width: CGFloat
    /// Whether each tile gets a row of its own.
    let single: Bool
    /// From the edge of the window to the content.
    let inset: CGFloat

    init(width window: CGFloat, accessibility: Bool) {
        self.accessibility = accessibility
        let available = max(0, window - 2 * (window >= 600 ? 24 : 20))
        columns = available >= 668 && !accessibility ? 2 : 1
        width = min(available, columns == 2 ? 792 : 388)
        module = columns == 2 ? (width - 16) / 2 : width
        single = accessibility || module < 312
        inset = (window - width) / 2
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
