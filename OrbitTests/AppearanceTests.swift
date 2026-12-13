import Foundation
import Testing

struct AppearanceTests {
    @Test func eachDesignHasItsOwnDefaultWallpaper() {
        #expect(OrbitDesign.default == .bergsee)
        #expect(Appearance.wallpaper(for: .bergsee, choice: .automatic) == .bergsee)
        #expect(Appearance.wallpaper(for: .horizon, choice: .automatic) == .orbit)
    }

    @Test func anExplicitPickWinsOverTheDesignDefault() {
        #expect(Appearance.wallpaper(for: .bergsee, choice: .motif(.dunes)) == .dunes)
        #expect(Appearance.wallpaper(for: .horizon, choice: .motif(.bergsee)) == .bergsee)
    }

    @Test func resolvesLightAndNightAssetsPerDisplay() {
        #expect(Appearance.resolve(design: .bergsee, choice: .automatic, hasPhoto: false, display: .outer, night: false)
            == .asset("wallpaper-bergsee-outer-light"))
        #expect(Appearance.resolve(design: .horizon, choice: .automatic, hasPhoto: false, display: .inner, night: true)
            == .asset("wallpaper-orbit-inner-night"))
        #expect(Appearance.resolve(design: .horizon, choice: .motif(.aurora), hasPhoto: true, display: .outer, night: true)
            == .asset("wallpaper-aurora-outer-night"))
    }

    @Test func aPhotoPickNeedsASavedPhoto() {
        #expect(Appearance.resolve(design: .bergsee, choice: .photo, hasPhoto: true, display: .outer, night: false) == .photo)
        #expect(Appearance.resolve(design: .horizon, choice: .photo, hasPhoto: false, display: .outer, night: false)
            == .asset("wallpaper-orbit-outer-light"))
    }

    @Test func wideSizesUseTheInnerImage() {
        #expect(WallpaperDisplay(width: 402, height: 874) == .outer)
        #expect(WallpaperDisplay(width: 1000, height: 704) == .inner)
    }

    @Test func choicesRoundTripThroughTheirRawValue() {
        for choice in [WallpaperChoice.automatic, .photo] + OrbitWallpaper.allCases.map(WallpaperChoice.motif) {
            #expect(WallpaperChoice(rawValue: choice.rawValue) == choice)
        }
        #expect(WallpaperChoice(rawValue: "unknown") == .automatic)
    }

    @Test func persistsDesignAndWallpaper() throws {
        let suite = "AppearanceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(Appearance.design(in: defaults) == .bergsee)
        #expect(Appearance.wallpaperChoice(in: defaults) == .automatic)
        Appearance.setDesign(.horizon, in: defaults)
        Appearance.setWallpaperChoice(.motif(.coast), in: defaults)
        #expect(Appearance.design(in: defaults) == .horizon)
        #expect(Appearance.wallpaperChoice(in: defaults) == .motif(.coast))
        defaults.set("z", forKey: Appearance.designKey)
        #expect(Appearance.design(in: defaults) == .bergsee)
    }

    @Test func storesAndRemovesThePhoto() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "AppearanceTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WallpaperPhotoStore(directory: directory)
        #expect(!store.exists)
        try store.save(Data([1, 2, 3]))
        #expect(store.exists)
        #expect(store.load() == Data([1, 2, 3]))
        try store.remove()
        #expect(!store.exists)
        try store.remove()
    }
}
