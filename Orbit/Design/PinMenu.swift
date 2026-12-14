import SwiftUI

/// "Pin to Dock" / "Unpin from Dock" and the same for the sidebar, for a mini-app's context and More menus.
struct PinMenuItems: View {
    let isPinned: (PinPlace) -> Bool
    let toggle: (PinPlace) -> Void

    var body: some View {
        ForEach(PinPlace.allCases, id: \.self) { place in
            let pinned = isPinned(place)
            Button(pinned ? "Unpin from \(place.title)" : "Pin to \(place.title)",
                   systemImage: pinned ? "pin.slash" : "pin") {
                toggle(place)
            }
        }
    }
}

extension View {
    /// Long-press on a pinned item (dock, arc, sidebar, rail): unpin it from there.
    func unpinMenu(from place: PinPlace, unpin: @escaping () -> Void) -> some View {
        contextMenu {
            Button("Unpin from \(place.title)", systemImage: "pin.slash", action: unpin)
        }
    }
}
