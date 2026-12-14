import Foundation
import Testing

struct AppearanceTests {
    @Test func bergseeIsTheDefaultWallpaper() {
        #expect(OrbitWallpaper.default == .bergsee)
        #expect(Appearance.wallpaper(for: .automatic) == .bergsee)
    }

    @Test func anExplicitPickWinsOverTheDefault() {
        #expect(Appearance.wallpaper(for: .motif(.dunes)) == .dunes)
        #expect(Appearance.wallpaper(for: .motif(.orbit)) == .orbit)
    }

    @Test func resolvesLightAndNightAssetsPerDisplay() {
        #expect(Appearance.resolve(choice: .automatic, hasPhoto: false, display: .outer, night: false)
            == .asset("wallpaper-bergsee-outer-light"))
        #expect(Appearance.resolve(choice: .automatic, hasPhoto: false, display: .inner, night: true)
            == .asset("wallpaper-bergsee-inner-night"))
        #expect(Appearance.resolve(choice: .motif(.aurora), hasPhoto: true, display: .outer, night: true)
            == .asset("wallpaper-aurora-outer-night"))
    }

    @Test func aPhotoPickNeedsASavedPhoto() {
        #expect(Appearance.resolve(choice: .photo, hasPhoto: true, display: .outer, night: false) == .photo)
        #expect(Appearance.resolve(choice: .photo, hasPhoto: false, display: .outer, night: false)
            == .asset("wallpaper-bergsee-outer-light"))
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

    @Test func persistsTheWallpaper() throws {
        let suite = "AppearanceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(Appearance.wallpaperChoice(in: defaults) == .automatic)
        Appearance.setWallpaperChoice(.motif(.coast), in: defaults)
        #expect(Appearance.wallpaperChoice(in: defaults) == .motif(.coast))
    }

    /// The retired design picker stored "e" or "f" under "OrbitDesign"; either one now shows Bergsee.
    @Test func aStoredRetiredDesignLandsOnBergsee() throws {
        let suite = "AppearanceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("f", forKey: "OrbitDesign")
        let choice = Appearance.wallpaperChoice(in: defaults)
        #expect(choice == .automatic)
        #expect(Appearance.resolve(choice: choice, hasPhoto: false, display: .outer, night: false)
            == .asset("wallpaper-bergsee-outer-light"))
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
