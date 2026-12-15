import Foundation

struct WebPageRegistry<Page: AnyObject> {
    private var pages: [String: [WeakPage]] = [:]

    mutating func add(_ page: Page, for id: String) {
        remove(page, for: id)
        pages[id, default: []].append(WeakPage(page: page))
    }

    mutating func remove(_ page: Page, for id: String) {
        pages[id]?.removeAll { $0.page == nil || $0.page === page }
        if pages[id]?.isEmpty == true { pages[id] = nil }
    }

    func current(_ id: String) -> Page? {
        pages[id]?.last { $0.page != nil }?.page
    }

    private struct WeakPage {
        weak var page: Page?
    }
}
