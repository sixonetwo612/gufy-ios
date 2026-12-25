import SwiftUI

// X-ray: Now Playing. The cover with the song's other versions stacked behind it like sheets of film, each
// labelled "V2 · OG File, CD Quality". Under it the title, one chip per version, the file facts from the tracker
// (Quality / Type / Available / Leaked), the tracker's note, the song-shape bar and the transport.
// Without a tracker row it is the cover alone and the file's own quality. Hold the background to change the look.
struct XrayNowPlayingView: View {
    let model: NowPlayingScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @State private var track = XrayTrack.none

    var body: some View {
        let accent = XrayStyle.accent(model.era.tint)
        let backs = track.backs
        let facts = XrayFact.list(row: track.row, fileQuality: model.song?.quality)
        let note = track.row?.notes.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let showChips = track.versions.count >= 2
        let hasPanel = showChips || !facts.isEmpty || !note.isEmpty
        GeometryReader { geo in
            // the cover takes what the rows below leave over
            let rows = CGFloat((facts.count + 1) / 2)
            let below = 300 + (showChips ? 56 : 0) + rows * 40 + (note.isEmpty ? 0 : 40)
            let room = geo.size.height - below - XrayStack.step * CGFloat(backs.count)
            let side = min(geo.size.width - 64, max(150, room))
            VStack(spacing: 0) {
                header
                Spacer(minLength: 4)
                XrayStack(era: model.era, backs: backs, side: side)
                Spacer(minLength: 8)
                titles(accent: accent)
                    .padding(.horizontal, XrayStyle.edge)
                if hasPanel {
                    panel(facts: facts, note: note, showChips: showChips, accent: accent)
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                }
                progress(accent: accent)
                    .padding(.horizontal, XrayStyle.edge)
                SkinTransport(model: model, tint: .white, playSize: 56)
                SkinNextPeek(next: model.next, font: XrayStyle.text(14, .medium), action: model.actions.openQueue)
                    .padding(.horizontal, XrayStyle.edge)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .foregroundStyle(XrayStyle.ink)
        .background { XrayGround(era: model.era).ignoresSafeArea() }
        .skinSwapHold(model.actions.openSwap)
        .allowsHitTesting(!thumbnail)
        // the tracker is read once per song, never in body
        .task(id: model.song?.id ?? "") {
            guard !thumbnail else { return }
            track = XrayTrack.find(model.tracker(), in: model.song)
            await model.prepareTracker()
            guard !Task.isCancelled else { return }
            track = XrayTrack.find(model.tracker(), in: model.song)
        }
    }

    // MARK: pieces

    private var header: some View {
        HStack(spacing: 0) {
            Button(action: model.actions.close) {
                Image(systemName: "chevron.down").font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Close").accessibilityIdentifier("skinClose")
            Spacer(minLength: 8)
            SkinArtView(era: model.era, slot: .logo, contentMode: .fit, skin: XrayStyle.look, titleSize: 20)
                .frame(maxWidth: 220, maxHeight: 28)
                .accessibilityHidden(true)
            Spacer(minLength: 8)
            Button(action: model.actions.openMore) {
                Image(systemName: "ellipsis").font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("More").accessibilityIdentifier("skinMore")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
    }

    private func titles(accent: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.song.map { $0.title + ($0.version.map { " [\($0)]" } ?? "") } ?? "Nothing playing")
                    .font(XrayStyle.text(28, .semibold)).tracking(-0.6)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(model.song?.credit ?? "Pick a song from Home")
                    .font(XrayStyle.text(14)).foregroundStyle(XrayStyle.dim).lineLimit(1)
            }
            Spacer(minLength: 0)
            SkinLikeButton(model: model, tint: accent)
        }
    }

    /// Version chips, the fact grid and the note, in one outlined panel.
    private func panel(facts: [XrayFact], note: String, showChips: Bool, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if showChips {
                XrayChips(versions: track.versions, current: track.row?.id, accent: accent)
            }
            if !facts.isEmpty { XrayFactGrid(facts: facts) }
            if !note.isEmpty {
                Text(note).font(XrayStyle.text(13)).foregroundStyle(XrayStyle.dim)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.black.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(XrayStyle.hair, lineWidth: 1))
    }

    private func progress(accent: Color) -> some View {
        SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
            HStack(spacing: 10) {
                Text(SkinText.clock(t)).font(XrayStyle.mono(12)).monospacedDigit()
                    .foregroundStyle(XrayStyle.dim).frame(width: 40, alignment: .leading)
                SkinShapeBar(levels: model.levels, progress: model.duration > 0 ? min(1, max(0, t / model.duration)) : 0,
                             style: .bars, accent: accent, barCount: 56,
                             onSeek: { model.actions.seek($0 * model.duration) })
                Text(SkinText.remaining(elapsed: t, duration: model.duration)).font(XrayStyle.mono(12)).monospacedDigit()
                    .foregroundStyle(XrayStyle.dim).frame(width: 48, alignment: .trailing)
            }
        }
        .frame(height: 36)
    }
}
