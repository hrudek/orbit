import SwiftUI

extension OrbitModel {
    /// What needs attention or is under way. Routine syncs are left out, so the row does not come and go on every launch.
    func activity(arrivals showsArrivals: Bool) -> ActivityStatus? {
        var items: [ActivityStatus.Item] = []
        if executor.needsSignIn {
            items.append(.init(kind: .signIn, title: "Sign in again to sync", target: .executor))
        }
        items += builds.builds.compactMap { build in
            build.activity.map { .init(kind: $0, title: build.headline, target: .build(build.id)) }
        }
        if !executor.drafts.isEmpty {
            let count = executor.drafts.count
            items.append(.init(kind: .unsaved, title: count == 1 ? "“\(executor.drafts[0].name)” is not saved yet" : "\(count) changes not saved yet",
                               target: .executor))
        }
        if !executor.needsSignIn, let failure = executor.syncFailure {
            items.append(.init(kind: .syncIssue, title: failure == .offline ? "Offline · Showing saved apps" : "Couldn’t sync", target: .executor))
        }
        if executor.isSyncing, executor.lastSync == nil, !miniApps.isEmpty {
            items.append(.init(kind: .syncing, title: "Looking for your apps…", target: .executor))
        }
        let new = self.arrivals.subtracting(builds.builds.compactMap(\.manifest?.id))
        if showsArrivals, !new.isEmpty {
            items.append(.init(kind: .new, title: "\(new.count) new in Library", target: .library))
        }
        return ActivityStatus(items)
    }
}

struct ActivityRow: View {
    let status: ActivityStatus
    let model: OrbitModel
    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let kind = status.item.kind
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            Button(action: open) {
                HStack(spacing: OrbitSpacing.s) {
                    Image(systemName: kind.symbol)
                        .foregroundStyle(kind == .failed ? Color.red : Color.orbitInk)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    Text(status.item.title)
                        .foregroundStyle(Color.orbitInk)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if status.others > 0 {
                        Text("+\(status.others)")
                            .foregroundStyle(Color.orbitSecondary)
                            .accessibilityLabel("and \(status.others) more")
                    }
                    if kind != .syncIssue {
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.orbitSecondary)
                            .accessibilityHidden(true)
                    }
                }
                .font(.subheadline)
                .padding(.horizontal, OrbitSpacing.s)
                .frame(minHeight: OrbitSpacing.minTarget)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if kind == .syncIssue {
                Button("Retry") { Task { await model.syncNow() } }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderless)
                    .padding(.horizontal, OrbitSpacing.s)
                    .frame(minHeight: OrbitSpacing.minTarget)
                    .disabled(model.executor.isSyncing)
            }
        }
        .background(Color.orbitSurface, in: .rect(cornerRadius: 14, style: .continuous))
        .onChange(of: status.item) { _, item in
            if [.waiting, .failed, .ready].contains(item.kind) { AccessibilityNotification.Announcement(item.title).post() }
        }
    }

    private func open() {
        switch status.target {
        case .executor: navigator.settings([.setup(.executor)])
        case .builds: navigator.add([.builds])
        case .build(let id): navigator.add([.build(id)])
        case .library: navigator.showLibrary()
        }
    }
}
