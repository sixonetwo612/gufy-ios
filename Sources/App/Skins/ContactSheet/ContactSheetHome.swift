import SwiftUI

// Contact sheet: Home. Every era is one frame of an edge-to-edge sheet, four columns with thin gaps; some frames
// are double size and carry the era's name logo on a low veil. The header floats over the sheet (artist and a
// search pill, then a "Cover of the day" chip); the dock holds the mini-player and the Home / Library / Search row.
// Not built: the checks on chosen covers (no such field on Home's model).

/// Where each era's frame sits on the four-column sheet: first free spot that fits (so short rows fill in).
struct ContactMosaic {
    struct Cell: Equatable { var column: Int; var row: Int; var span: Int }
    /// A few whole rows that no frame sticks out of, so the sheet can be built one band at a time.
    struct Band: Identifiable {
        var firstRow: Int
        var rowCount: Int
        var items: [Int]        // places in `cells`, in era order
        var id: Int { firstRow }
    }
    let cells: [Cell]
    let rows: Int
    let bands: [Band]

    init(spans: [Int]) {
        var taken: [[Bool]] = []
        var out: [Cell] = []
        var firstOpen = 0       // every row above this one is full, so the search starts here
        func free(_ c: Int, _ r: Int, _ s: Int) -> Bool {
            for rr in r..<(r + s) {
                for cc in c..<(c + s) where rr < taken.count && taken[rr][cc] { return false }
            }
            return true
        }
        for span in spans {
            var r = firstOpen
            var placed = false
            while !placed {
                while taken.count < r + span { taken.append([false, false, false, false]) }
                for c in 0...(4 - span) where free(c, r, span) {
                    for rr in r..<(r + span) { for cc in c..<(c + span) { taken[rr][cc] = true } }
                    out.append(Cell(column: c, row: r, span: span))
                    placed = true
                    break
                }
                r += 1
            }
            while firstOpen < taken.count && !taken[firstOpen].contains(false) { firstOpen += 1 }
        }
        cells = out
        rows = taken.count
        bands = ContactMosaic.cut(cells: out, rows: taken.count)
    }

    /// Cuts the sheet at every row that no double frame crosses.
    private static func cut(cells: [Cell], rows: Int) -> [Band] {
        var crossed = [Bool](repeating: false, count: rows)     // a frame reaches into this row from above
        for cell in cells where cell.span == 2 { crossed[cell.row + 1] = true }
        var bands: [Band] = []
        var bandOfRow: [Int] = []
        for row in 0..<rows {
            if crossed[row] {
                bands[bands.count - 1].rowCount += 1
            } else {
                bands.append(Band(firstRow: row, rowCount: 1, items: []))
            }
            bandOfRow.append(bands.count - 1)
        }
        for (i, cell) in cells.enumerated() { bands[bandOfRow[cell.row]].items.append(i) }
        return bands
    }

    /// Every fourth era is a double frame, and so is the playing one.
    static func spans(for eras: [HomeEra]) -> [Int] {
        eras.enumerated().map { $0.offset % 4 == 0 || $0.element.isPlaying ? 2 : 1 }
    }
}

struct ContactSheetHomeView: View {
    let model: HomeScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook
    @Environment(\.stillLook) private var still
    @State private var mosaicMemo = Memo<UUID, ContactMosaic>()
    @State private var today = CoverOfDay.day(Date())

    private var coverOfDay: HomeEra? {
        let key = CoverOfDay.pick(keys: model.eras.map(\.id), day: today)
        return model.eras.first { $0.id == key }
    }

    private var scene: SkinEraArt { model.playing ?? model.eras.first?.era ?? .sample }
    private var accent: Color { ContactStyle.accent(scene.tint) }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                if model.eras.isEmpty {
                    Text("No eras yet. Add an album and its frame lands on the sheet.")
                        .font(ContactStyle.font(ContactToken.sizeBody)).foregroundStyle(ContactStyle.ink.opacity(0.85))
                        .multilineTextAlignment(.center).padding(32)
                } else {
                    sheet(width: geo.size.width)
                }
            }
            .scrollIndicators(.hidden)
        }
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .safeAreaInset(edge: .bottom, spacing: 0) { dock }
        .foregroundStyle(ContactStyle.ink)
        .background((saverLook ? Color.black : ContactStyle.dark(scene.tint, level: 0.07)).ignoresSafeArea())
        .allowsHitTesting(!thumbnail)
        // A new day while the page is open, or while the app slept.
        .onAppear { today = CoverOfDay.day(Date()) }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            today = CoverOfDay.day(Date())
        }
    }

    // MARK: the sheet

    private func sheet(width: CGFloat) -> some View {
        let gap = ContactToken.homeGap
        let unit = (width - gap * 3) / 4
        let mosaic = mosaicMemo.value(for: model.erasID) {
            ContactMosaic(spans: ContactMosaic.spans(for: model.eras))
        }
        // Only the bands near the screen are built. Each frame sits where it did on one big sheet.
        return LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(mosaic.bands) { band in
                ZStack(alignment: .topLeading) {
                    // told apart by era, not by place, so a cover never shows on another era's frame
                    ForEach(band.items.map { (place: $0, item: model.eras[$0]) }, id: \.item.id) { entry in
                        let cell = mosaic.cells[entry.place]
                        let size = unit * CGFloat(cell.span) + gap * CGFloat(cell.span - 1)
                        tile(entry.item, number: entry.place + 1, size: size, big: cell.span == 2)
                            .offset(x: CGFloat(cell.column) * (unit + gap),
                                    y: CGFloat(cell.row - band.firstRow) * (unit + gap))
                    }
                }
                .frame(width: width, height: CGFloat(band.rowCount) * (unit + gap), alignment: .topLeading)
            }
        }
        .padding(.bottom, 8)
    }

    private func tile(_ item: HomeEra, number: Int, size: CGFloat, big: Bool) -> some View {
        Button { model.openAlbum(item.id) } label: {
            ZStack(alignment: .topLeading) {
                SkinArtView(era: item.era, slot: .cover, contentMode: .fill)
                    .frame(width: size, height: size).clipped()
                if big { veil(item, size: size) }
                Text("\(number)")
                    .font(ContactStyle.mark()).foregroundStyle(ContactStyle.ink)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Rectangle().fill(.black.opacity(0.55)))
                    .accessibilityHidden(true)
            }
            .frame(width: size, height: size)
            .contactPencil(item.isPlaying, accent: ContactStyle.accent(item.era.tint), outset: -6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.isPlaying ? "\(item.era.albumTitle), playing" : item.era.albumTitle)
        .accessibilityIdentifier("contactTile.\(item.id)")
    }

    /// The era's name on a low dark veil along the bottom of a double frame (no blur).
    private func veil(_ item: HomeEra, size: CGFloat) -> some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
            HStack(alignment: .bottom, spacing: 8) {
                SkinArtView(era: item.era, slot: .logo, skin: ContactStyle.look, titleSize: 22)
                    .frame(maxWidth: size * 0.6, maxHeight: 40, alignment: .leading)
                Spacer(minLength: 0)
                Text("\(item.songCount)")
                    .font(ContactStyle.mark(ContactToken.sizeSmall)).foregroundStyle(ContactStyle.ink.opacity(0.9))
            }
            .padding(10)
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }

    // MARK: header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            searchRow
            if let item = coverOfDay { dayChip(item) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, ContactToken.margin)
        .padding(.vertical, 6)
        .background(ContactStyle.dark(scene.tint, level: 0.07).opacity(saverLook ? 0 : 0.92))
    }

    /// Today's frame, cut from the sheet: a small numbered-film chip. Tap opens the album.
    private func dayChip(_ item: HomeEra) -> some View {
        Button { model.openAlbum(item.id) } label: {
            HStack(spacing: 10) {
                SkinArtView(era: item.era, slot: .cover, contentMode: .fill)
                    .frame(width: 36, height: 36).clipped()
                VStack(alignment: .leading, spacing: 0) {
                    Text("Cover of the day")
                        .font(ContactStyle.font(ContactToken.sizeSmall, .medium))
                        .foregroundStyle(ContactStyle.accent(item.era.tint))
                    Text(item.era.albumTitle).font(ContactStyle.font(ContactToken.sizeBody, .semibold))
                }
                .lineLimit(1)
            }
            .padding(.leading, 4).padding(.trailing, 14).padding(.vertical, 4)
            .frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 6).fill(panelFill))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.25), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cover of the day: \(item.era.albumTitle)")
        .accessibilityIdentifier("contactCoverOfDay")
    }

    private var searchRow: some View {
        HStack(spacing: 8) {
            Button(action: model.openSettings) {
                Text(model.artistName.isEmpty ? "Gufy" : model.artistName)
                    .font(ContactStyle.font(ContactToken.sizeBody, .bold)).tracking(-0.2)
                    .lineLimit(2).minimumScaleFactor(0.6).multilineTextAlignment(.center)
                    .padding(4)
                    .frame(width: 56, height: 56)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(panelFill))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("contactSettings")
            SkinShelfButton(model: model) { doorIcon("cube") }
            SkinMadeForYouButton(model: model) { doorIcon("sparkles") }
            Button(action: model.openSearch) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium))
                    Text("Search").font(ContactStyle.font(ContactToken.sizeBody)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Capsule().fill(panelFill))
                .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Search")
            .accessibilityIdentifier("contactSearch")
        }
    }

    private func doorIcon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 20, weight: .medium))
            .frame(width: 56, height: 56)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(panelFill))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 1))
    }

    /// The pills are solid (no glass): a dark tint over the sheet.
    private var panelFill: Color { saverLook ? Color.black : ContactStyle.dark(scene.tint, level: 0.16) }

    // MARK: dock

    @ViewBuilder private func panel<Inner: View>(@ViewBuilder _ makeInner: () -> Inner) -> some View {
        let inner = makeInner()
        if still {
            inner.background {
                ZStack {
                    RoundedRectangle(cornerRadius: 30, style: .continuous).fill(saverLook ? Color.black : ContactStyle.dark(scene.tint, level: 0.12))
                    RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 1)
                }
            }
        } else {
            GlassPanel(corner: 30) { inner }
        }
    }

    private var dock: some View {
        VStack(spacing: 6) {
            if let era = model.playing, let song = model.playingSong {
                panel {
                    HStack(spacing: 12) {
                        SkinHomeMiniOpen(model: model) {
                            HStack(spacing: 12) {
                                SkinArtView(era: era, slot: .cover, contentMode: .fill)
                                    .frame(width: 44, height: 44)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(song.title).font(ContactStyle.font(15, .semibold)).lineLimit(1)
                                    Text(era.albumTitle).font(ContactStyle.font(ContactToken.sizeSmall, .medium))
                                        .foregroundStyle(ContactStyle.ink.opacity(0.78)).lineLimit(1)
                                }
                                Spacer(minLength: 8)
                            }
                        }
                        SkinHomePlayPause(model: model, color: ContactStyle.ink, size: 20)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                }
            }
            panel {
                SkinHomeTabRow(model: model, font: ContactStyle.font(ContactToken.sizeMark, .medium),
                               on: accent, off: ContactStyle.ink.opacity(0.78))
                    .padding(.horizontal, 10).padding(.vertical, 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }
}
