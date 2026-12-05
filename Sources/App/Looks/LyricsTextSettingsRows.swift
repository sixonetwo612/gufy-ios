import SwiftUI

// The lyric text rows inside Settings > Lyrics: size, font and alignment pickers, stored under
// LookKeys.lyricsSize / lyricsFont / lyricsAlign. Row ids "lyrics.size", "lyrics.font", "lyrics.align"
// (the settings search jumps to them).
struct LyricsTextSettingsRows: View {
    @AppStorage(LookKeys.lyricsSize) private var sizeRaw = LyricsTextSize.standard.rawValue
    @AppStorage(LookKeys.lyricsFont) private var fontRaw = LyricsTextFont.serif.rawValue
    @AppStorage(LookKeys.lyricsAlign) private var alignRaw = LyricsTextAlign.leading.rawValue

    var body: some View {
        Picker("Lyric text size", selection: $sizeRaw) {
            ForEach(LyricsTextSize.allCases) { Text($0.title).tag($0.rawValue) }
        }
        .accessibilityIdentifier("lyricsSizePicker")
        .id("lyrics.size")

        Picker("Lyric font", selection: $fontRaw) {
            ForEach(LyricsTextFont.allCases) { Text($0.title).tag($0.rawValue) }
        }
        .accessibilityIdentifier("lyricsFontPicker")
        .id("lyrics.font")

        Picker("Lyric alignment", selection: $alignRaw) {
            ForEach(LyricsTextAlign.allCases) { Text($0.title).tag($0.rawValue) }
        }
        .accessibilityIdentifier("lyricsAlignPicker")
        .id("lyrics.align")

        preview
    }

    // A sample line in the chosen font, size and alignment.
    private var preview: some View {
        let size = LyricsTextSize.resolve(sizeRaw).currentLine
        let centred = LyricsTextAlign.resolve(alignRaw) == .centre
        let font: Font
        switch LyricsTextFont.resolve(fontRaw) {
        case .serif: font = Velvet.Font.make(.medium, size, .title, .newsreader)
        case .sans: font = Velvet.Font.make(.semibold, size, .title, LookStore.shared.font.text)
        case .rounded: font = Velvet.Font.make(.bold, size, .title, .sfRounded)
        }
        return Text("And the night sings back")
            .font(font)
            .foregroundColor(Velvet.Color.text)
            .multilineTextAlignment(centred ? .center : .leading)
            .frame(maxWidth: .infinity, alignment: centred ? .center : .leading)
            .accessibilityIdentifier("lyricsPreview")
    }
}
