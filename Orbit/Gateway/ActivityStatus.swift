import Foundation

struct ActivityStatus: Equatable, Sendable {
    enum Kind: Int, Comparable, Sendable {
        case signIn, waiting, failed, unsaved, active, ready, syncIssue, syncing, new

        static func < (left: Kind, right: Kind) -> Bool { left.rawValue < right.rawValue }

        var symbol: String {
            switch self {
            case .signIn: "person.crop.circle.badge.exclamationmark"
            case .waiting: "bubble.left.and.exclamationmark.bubble.right"
            case .failed, .syncIssue: "exclamationmark.triangle"
            case .unsaved: "tray.and.arrow.up"
            case .active: "hammer"
            case .ready: "checkmark.circle"
            case .syncing: "arrow.triangle.2.circlepath"
            case .new: "square.grid.2x2"
            }
        }
    }

    enum Target: Hashable, Sendable {
        case executor, builds, library
        case build(UUID)
    }

    struct Item: Equatable, Sendable {
        var kind: Kind
        var title: String
        var target: Target
    }

    var item: Item
    var others: Int

    var target: Target {
        if case .build = item.target, others > 0 { .builds } else { item.target }
    }

    init?(_ items: [Item]) {
        guard let first = items.enumerated().min(by: { ($0.element.kind, $0.offset) < ($1.element.kind, $1.offset) }) else { return nil }
        item = first.element
        others = items.count - 1
    }
}
