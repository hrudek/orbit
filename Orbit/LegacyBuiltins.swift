import Foundation
#if canImport(os)
import os
#endif

/// Orbit used to ship a German "Schritte" mini-app (id `steps`) and install it into the store. Mini-apps
/// now only come from AI creation or Executor sync. An update drops the installed copy when it is still
/// the original, so Executor's `steps` can take its place; an edited copy stays as the owner's own mini-app.
enum LegacyBuiltins {
    /// Builds that shipped Schritte skipped Executor's `steps` without recording it, so the sync cursor may
    /// already be past it. While the store has (or just had) an untracked `steps`, the next sync starts from 0:
    /// Executor's `steps` then replaces the removed original, or meets an edited copy as a conflict.
    static func migrate(store: MiniAppStore, syncState: ExecutorSyncStateStore) {
        let removed = !removeUnedited(from: store).isEmpty
        var state = syncState.load()
        guard removed || store.manifest(id: steps.id) != nil, state.apps[steps.id] == nil, state.revision > 0 else { return }
        state.revision = 0
        do {
            try syncState.save(state)
        } catch {
            #if canImport(os)
            Logger.orbit.error("Resetting the sync cursor failed: \(error.localizedDescription)")
            #endif
        }
    }

    /// The last shipped Schritte manifest (version 1, the only one there was).
    static let steps = try! MiniAppManifest.decode(Data(stepsJSON.utf8))

    /// Returns the ids it removed.
    @discardableResult
    static func removeUnedited(from store: MiniAppStore) -> [String] {
        guard store.manifest(id: steps.id) == steps, (try? store.delete(id: steps.id)) != nil else { return [] }
        return [steps.id]
    }

    private static let stepsJSON = #"""
{"formatVersion":1,"id":"steps","name":"Schritte","symbol":"figure.walk","tint":"green","version":1,"summary":"Deine Schritte heute und dein Tagesziel.","dataBindings":["health.steps.today","health.steps.goal","health.steps.progress","health.steps.updated"],"layout":{"type":"vstack","spacing":28,"padding":24,"children":[{"type":"text","text":"Heute, {date.now:weekday}","style":"headline","color":"secondary"},{"type":"zstack","children":[{"type":"ring","value":"health.steps.today","goal":"health.steps.goal","lineWidth":22,"size":240,"color":"tint"},{"type":"vstack","spacing":4,"children":[{"type":"symbol","name":"figure.walk","style":"title","color":"tint"},{"type":"number","value":"health.steps.today","format":"number","style":"largeTitle","weight":"bold"},{"type":"text","text":"von {health.steps.goal:number}","style":"subheadline","color":"secondary"}]}]},{"type":"vstack","spacing":8,"alignment":"leading","children":[{"type":"hstack","children":[{"type":"text","text":"{health.steps.progress:percent} vom Tagesziel","style":"headline"},{"type":"spacer"},{"type":"text","text":"Stand {health.steps.updated:time}","style":"footnote","color":"secondary"}]},{"type":"progress","value":"health.steps.today","goal":"health.steps.goal","color":"tint"}]}]},"widgets":{"systemSmall":{"type":"zstack","expand":true,"children":[{"type":"ring","value":"health.steps.today","goal":"health.steps.goal","lineWidth":12,"color":"tint"},{"type":"vstack","spacing":2,"children":[{"type":"symbol","name":"figure.walk","style":"headline","color":"tint"},{"type":"number","value":"health.steps.today","format":"number","style":"title3","weight":"bold"},{"type":"text","text":"Schritte","style":"caption2","color":"secondary"}]}]},"systemMedium":{"type":"hstack","spacing":16,"expand":true,"children":[{"type":"zstack","children":[{"type":"ring","value":"health.steps.today","goal":"health.steps.goal","lineWidth":12,"size":120,"color":"tint"},{"type":"symbol","name":"figure.walk","style":"title","color":"tint"}]},{"type":"vstack","spacing":4,"alignment":"leading","children":[{"type":"text","text":"Schritte heute","style":"subheadline","color":"secondary"},{"type":"number","value":"health.steps.today","format":"number","style":"largeTitle","weight":"bold"},{"type":"text","text":"Ziel {health.steps.goal:number}","style":"footnote","color":"secondary"},{"type":"spacer","minLength":4},{"type":"progress","value":"health.steps.today","goal":"health.steps.goal","color":"tint"},{"type":"text","text":"{health.steps.progress:percent} geschafft","style":"caption","color":"secondary"}]}]},"accessoryCircular":{"type":"gauge","value":"health.steps.today","goal":"health.steps.goal","symbol":"figure.walk"},"accessoryRectangular":{"type":"vstack","spacing":2,"alignment":"leading","children":[{"type":"hstack","spacing":4,"children":[{"type":"symbol","name":"figure.walk","style":"headline"},{"type":"text","text":"Schritte","style":"headline"}]},{"type":"text","text":"{health.steps.today:number} / {health.steps.goal:number}","style":"body"},{"type":"progress","value":"health.steps.today","goal":"health.steps.goal"}]},"accessoryInline":{"type":"hstack","children":[{"type":"symbol","name":"figure.walk"},{"type":"text","text":"{health.steps.today:number} Schritte"}]}}}
"""#
}
