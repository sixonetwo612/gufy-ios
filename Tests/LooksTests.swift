import XCTest
@testable import GufyPlayer

// Pins the Looks rules (Sources/Core/Looks.swift, Sources/App/Looks/LookStore.swift).
final class LooksTests: XCTestCase {

    // MARK: themes

    func testVelvetThemeIsTheOriginalLook() {
        let original = LookPalette(groundTop: 0x1A1420, groundFoot: 0x0E0B12, bar: 0x1E1A24, text: 0xF4F1F8,
                                   muted: 0xB2ACBD, faint: 0x6F677D, primary: 0xFF5266, ink: 0x120F16,
                                   card: 0.045, cardRaised: 0.10, rule: 0.07)
        XCTAssertEqual(LookTheme.velvet.palette, original)
    }

    func testEveryThemeIsDarkWithLightText() {
        func brightest(_ hex: UInt32) -> Double {
            Double(max((hex >> 16) & 0xFF, (hex >> 8) & 0xFF, hex & 0xFF)) / 255
        }
        for theme in LookTheme.allCases {
            let p = theme.palette
            XCTAssertLessThan(brightest(p.groundTop), 0.2, theme.title)
            XCTAssertLessThan(brightest(p.groundFoot), 0.2, theme.title)
            XCTAssertGreaterThan(brightest(p.text), 0.9, theme.title)
        }
    }

    func testThemeTitlesAreUnique() {
        XCTAssertEqual(Set(LookTheme.allCases.map(\.title)).count, LookTheme.allCases.count)
    }

    func testUnknownValuesFallBackToTheOriginalLook() {
        XCTAssertEqual(LookTheme.resolve(nil), .velvet)
        XCTAssertEqual(LookTheme.resolve("neon"), .velvet)
        XCTAssertEqual(LookTheme.resolve("midnight"), .midnight)
        XCTAssertEqual(LookFont.resolve(nil), .velvet)
        XCTAssertEqual(LookFont.resolve("comic"), .velvet)
        XCTAssertEqual(LookFont.resolve("rounded"), .rounded)
        XCTAssertEqual(LyricsTextSize.resolve(nil), .standard)
        XCTAssertEqual(LyricsTextSize.resolve("tiny"), .standard)
        XCTAssertEqual(LyricsTextFont.resolve(nil), .serif)
        XCTAssertEqual(LyricsTextFont.resolve("mono"), .serif)
        XCTAssertEqual(LyricsTextAlign.resolve(nil), .leading)
        XCTAssertEqual(LyricsTextAlign.resolve("right"), .leading)
        XCTAssertEqual(LyricsTextAlign.resolve("centre"), .centre)
    }

    // MARK: fonts

    func testFontFamilies() {
        XCTAssertEqual(LookFont.velvet.text, .manrope)
        XCTAssertEqual(LookFont.velvet.titles, .newsreader)
        XCTAssertEqual(LookFont.system.text, .sf)
        XCTAssertEqual(LookFont.system.titles, .sf)
        XCTAssertEqual(LookFont.rounded.text, .sfRounded)
        XCTAssertEqual(LookFont.rounded.titles, .sfRounded)
        XCTAssertEqual(LookFont.classic.text, .sf)
        XCTAssertEqual(LookFont.classic.titles, .newYork)
    }

    // MARK: cover tint

    func testUsefulCoverColours() {
        XCTAssertTrue(CoverTintRule.isUseful(RGBColor(r: 0.8, g: 0.2, b: 0.2)))
        XCTAssertTrue(CoverTintRule.isUseful(RGBColor(r: 0.6, g: 0.45, b: 0.3)))
        XCTAssertFalse(CoverTintRule.isUseful(RGBColor(r: 0.5, g: 0.5, b: 0.5)))
        XCTAssertFalse(CoverTintRule.isUseful(RGBColor(r: 0.6, g: 0.55, b: 0.5)))
        XCTAssertFalse(CoverTintRule.isUseful(RGBColor(r: 0.1, g: 0.05, b: 0.05)))
        XCTAssertFalse(CoverTintRule.isUseful(RGBColor(r: 0, g: 0, b: 0)))
        XCTAssertFalse(CoverTintRule.isUseful(RGBColor(r: .nan, g: 0.5, b: 0.5)))
    }

    func testAppTintNeedsTheSettingAPlayingSongAndAUsefulColour() {
        let red = RGBColor(r: 0.8, g: 0.2, b: 0.2)
        let grey = RGBColor(r: 0.5, g: 0.5, b: 0.5)
        XCTAssertNil(CoverTintRule.appTint(enabled: false, playing: red))
        XCTAssertNil(CoverTintRule.appTint(enabled: true, playing: nil))
        XCTAssertNil(CoverTintRule.appTint(enabled: true, playing: grey))
        XCTAssertEqual(CoverTintRule.appTint(enabled: true, playing: red), red)
    }

    // MARK: lyric text

    func testLyricSizes() {
        XCTAssertEqual(LyricsTextSize.standard.currentLine, 30, accuracy: 0.001)
        XCTAssertEqual(LyricsTextSize.standard.otherLine, 26, accuracy: 0.001)
        XCTAssertEqual(LyricsTextSize.standard.subLine, 16, accuracy: 0.001)
        XCTAssertEqual(LyricsTextSize.small.currentLine, 24, accuracy: 0.001)
        XCTAssertEqual(LyricsTextSize.small.otherLine, 20.8, accuracy: 0.001)
        XCTAssertEqual(LyricsTextSize.large.currentLine, 37.5, accuracy: 0.001)
        XCTAssertEqual(LyricsTextSize.huge.currentLine, 45, accuracy: 0.001)
        XCTAssertEqual(LyricsTextSize.huge.otherLine, 39, accuracy: 0.001)
        XCTAssertEqual(LyricsTextSize.huge.subLine, 24, accuracy: 0.001)
    }

    // MARK: app icons

    func testAppIconNames() {
        XCTAssertNil(AppIconChoice.standard.iconName)
        XCTAssertEqual(AppIconChoice.midnight.iconName, "AppIcon-Midnight")
        XCTAssertEqual(AppIconChoice.slate.iconName, "AppIcon-Slate")
        for choice in AppIconChoice.allCases {
            XCTAssertEqual(AppIconChoice.from(iconName: choice.iconName), choice)
        }
        XCTAssertEqual(AppIconChoice.from(iconName: nil), .standard)
        XCTAssertEqual(AppIconChoice.from(iconName: "AppIcon-Gone"), .standard)
    }

    // MARK: sideways

    func testSidewaysWhenWiderThanTall() {
        XCTAssertTrue(NowPlayingSideways.isSideways(width: 844, height: 390))
        XCTAssertFalse(NowPlayingSideways.isSideways(width: 390, height: 844))
        XCTAssertFalse(NowPlayingSideways.isSideways(width: 500, height: 500))
        XCTAssertFalse(NowPlayingSideways.isSideways(width: 0, height: 0))
    }

    // MARK: LookStore

    private func freshDefaults() -> UserDefaults {
        let name = "LooksTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testStoreStartsWithTheOriginalLook() {
        let store = LookStore(defaults: freshDefaults())
        XCTAssertEqual(store.theme, .velvet)
        XCTAssertEqual(store.font, .velvet)
        XCTAssertFalse(store.flat)
        XCTAssertFalse(store.coverTint)
        XCTAssertNil(store.appTint)
        XCTAssertEqual(store.palette, LookTheme.velvet.palette)
    }

    func testStoreRemembersChoices() {
        let defaults = freshDefaults()
        let store = LookStore(defaults: defaults)
        store.setTheme(.forest)
        store.setFont(.classic)
        store.setFlat(true)
        store.setCoverTint(true)
        let again = LookStore(defaults: defaults)
        XCTAssertEqual(again.theme, .forest)
        XCTAssertEqual(again.font, .classic)
        XCTAssertTrue(again.flat)
        XCTAssertTrue(again.coverTint)
        XCTAssertEqual(again.palette, LookTheme.forest.palette)
    }

    func testAppTintFollowsTheSettingAndThePlayingCover() {
        let store = LookStore(defaults: freshDefaults())
        let red = RGBColor(r: 0.8, g: 0.2, b: 0.2)
        store.setPlayingTint(red)
        XCTAssertNil(store.appTint, "off by default")
        store.setCoverTint(true)
        XCTAssertEqual(store.appTint, red, "turning it on uses the cover already playing")
        store.setPlayingTint(RGBColor(r: 0.5, g: 0.5, b: 0.5))
        XCTAssertNil(store.appTint, "a grey cover keeps the theme")
        store.setPlayingTint(red)
        XCTAssertEqual(store.appTint, red)
        store.setPlayingTint(nil)
        XCTAssertNil(store.appTint, "nothing playing")
        store.setPlayingTint(red)
        store.setCoverTint(false)
        XCTAssertNil(store.appTint, "turning it off")
    }
}
