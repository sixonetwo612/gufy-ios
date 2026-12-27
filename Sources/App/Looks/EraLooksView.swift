import SwiftUI

// Settings > Looks > Looks per era: pair each era with a look. Pairings live in LookStore.shared
// (skinByEra); they draw when "Look follows the era" is on. The pure parts (ids, rows, picker groups)
// are in Sources/Core/EraPairing.swift. Nothing on this screen animates.

/// One era on the pairing screen: its row plus the art of its first album (for the cover).
struct EraLooksEntry: Identifiable {
    var row: EraPairingRow
    var era: SkinEraArt
    var id: String { row.id }
}

enum EraLooksData {
    /// The library's eras, newest first, one entry per era title, with the saved pairings applied.
    static func entries(albums: [Album], artOn: Bool, byEra: [String: String],
                        art: (Album) -> ArtAlbum?) -> [EraLooksEntry] {
        let homeEras = SkinModelFactory.homeEras(albums: albums, playingAlbumID: nil, artOn: artOn, art: art)
        let rows = EraPairing.rows(eras: homeEras.map { ($0.era.title, $0.id) }, byEra: byEra)
        return rows.compactMap { row in
            guard let first = homeEras.first(where: { $0.id == row.albumIDs[0] }) else { return nil }
            return EraLooksEntry(row: row, era: first.era)
        }
    }
}

struct EraLooksView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var artStore = ArtStore.shared
    @AppStorage(ArtSettings.enabledKey) private var artOn = ArtSettings.enabledDefault
    @State private var picking: EraLooksEntry?
    @State private var confirmClear = false
    // The choice made in the picker. It is saved once the sheet has fully closed, so the list
    // changes only after the sheet is gone (nothing is tapped through a closing sheet).
    @State private var choice: EraChoice?
    @State private var picks = 0

    var body: some View {
        let store = LookStore.shared
        let follow = Binding(get: { store.skinFollowsEra }, set: { store.setSkinFollowsEra($0) })
        let entries = EraLooksData.entries(albums: model.index.albums, artOn: artOn, byEra: store.skinByEra) {
            artStore.album(album: $0.title, artist: $0.artist)
        }

        Group {
            if entries.isEmpty {
                ContentUnavailableView("No eras yet", systemImage: "square.stack",
                                       description: Text("Eras come from your albums. Once the library loads, pair each one with a look."))
                    .accessibilityIdentifier(EraPairingIDs.empty)
            } else {
                List {
                    Section {
                        Toggle("Look follows the era", isOn: follow)
                            .accessibilityIdentifier(EraPairingIDs.follow)
                    } footer: {
                        Text("Paired eras draw their own look. Everything else uses your main look (\(store.skin.title)).")
                            .footerText()
                    }

                    Section("Eras") {
                        ForEach(entries) { entry in
                            EraRow(entry: entry) { picking = entry }
                        }
                    }

                    if entries.contains(where: { $0.row.paired != nil }) {
                        Section {
                            Button("Clear all pairings", role: .destructive) { confirmClear = true }
                                .accessibilityIdentifier(EraPairingIDs.clearAll)
                        }
                    }
                }
                .confirmationDialog("Remove the look from every era?", isPresented: $confirmClear,
                                    titleVisibility: .visible) {
                    Button("Clear pairings", role: .destructive) {
                        for entry in entries { store.setSkin(nil, forEra: entry.row.title) }
                    }
                    Button("Cancel", role: .cancel) {}
                }
            }
        }
        .navigationTitle("Looks per era")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $picking, onDismiss: applyChoice) { entry in
            EraPickerSheet(entry: entry) { choice = EraChoice(title: entry.row.title, skin: $0) }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sensoryFeedback(.selection, trigger: picks)
    }
}

extension EraLooksView {
    /// Saves the picker's choice: the pairing, and "Look follows the era" switched on when needed.
    fileprivate func applyChoice() {
        guard let c = choice else { return }
        choice = nil
        let store = LookStore.shared
        let r = EraPairing.pick(c.skin, followOn: store.skinFollowsEra)
        store.setSkin(r.skin, forEra: c.title)
        if r.turnFollowOn { store.setSkinFollowsEra(true) }
        picks += 1
    }
}

private struct EraChoice {
    var title: String
    var skin: LookSkin?
}

/// The look's number as two digits: "07".
private func twoDigits(_ skin: LookSkin) -> String { String(format: "%02d", skin.number) }

private struct EraRow: View {
    let entry: EraLooksEntry
    let action: () -> Void

    private var subtitle: String {
        let count = entry.row.albumIDs.count
        if count > 1 { return "\(count) albums" }
        let era = entry.era
        return era.albumTitle != entry.row.title ? era.albumTitle : era.artist
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                SkinArtView(era: entry.era, slot: .cover, contentMode: .fill)
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.row.title).font(.body).foregroundStyle(.primary)
                        .lineLimit(1).truncationMode(.tail)
                    Text(subtitle).font(.footnote).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.tail)
                }
                Spacer(minLength: 8)
                if let skin = entry.row.paired {
                    DividerTab(skin: skin)
                } else {
                    Text(EraPairingIDs.mainLook).font(.subheadline).foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(EraPairingIDs.row(entry.row.key))
        .accessibilityValue(entry.row.paired?.title ?? EraPairingIDs.mainLook)
    }
}

/// The signature element: a small tab with the look's number, then its name in its own font.
private struct DividerTab: View {
    let skin: LookSkin

    var body: some View {
        HStack(spacing: 8) {
            Text(twoDigits(skin)).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            Text(skin.title).font(.skin(skin, size: 15, weight: .medium, relativeTo: .subheadline))
                .foregroundStyle(.primary).lineLimit(1)
        }
        .padding(.vertical, 6).padding(.horizontal, 10)
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .stroke(Color.secondary.opacity(0.4), lineWidth: 1))
    }
}

private struct EraPickerSheet: View {
    let entry: EraLooksEntry
    let onPick: (LookSkin?) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let store = LookStore.shared
        let groups = EraPairing.pickerGroups(art: entry.era.available)
        let current = store.skinByEra[entry.row.key].flatMap(LookSkin.init(rawValue:))

        List {
            Section {
                HStack(spacing: 16) {
                    SkinArtView(era: entry.era, slot: .cover, contentMode: .fill)
                        .frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.row.title).font(.title3.weight(.semibold)).lineLimit(2)
                        Text("Pick the look this era draws in.").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }

            Section {
                Button { choose(nil) } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(EraPairingIDs.mainLook).font(.body).foregroundStyle(.primary)
                            Text("No pairing: uses \(store.skin.title)").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        if current == nil { check }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(EraPairingIDs.pickMain)
                .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                .accessibilityAddTraits(current == nil ? .isSelected : [])
            }

            if !groups.fits.isEmpty {
                Section(EraPairingIDs.fitsValue) {
                    ForEach(groups.fits) { lookRow($0, value: EraPairingIDs.fitsValue, current: current) }
                }
            }
            if !groups.others.isEmpty {
                Section {
                    ForEach(groups.others) { lookRow($0, value: EraPairingIDs.missingArtValue, current: current) }
                } header: {
                    Text(EraPairingIDs.missingArtValue)
                } footer: {
                    Text("These still work here, with stand-ins for the missing art.")
                        .footerText()
                }
            }
        }
    }

    private var check: some View {
        Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
    }

    private func lookRow(_ skin: LookSkin, value: String, current: LookSkin?) -> some View {
        Button { choose(skin) } label: {
            HStack(spacing: 12) {
                Text(twoDigits(skin)).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(minWidth: 24, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    Text(skin.title).font(.skin(skin, size: 17, weight: .medium, relativeTo: .body))
                        .foregroundStyle(.primary).lineLimit(1)
                    Text(skin.tagline).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 8)
                if current == skin { check }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(EraPairingIDs.pick(skin))
        .accessibilityValue(value)
        .accessibilityAddTraits(current == skin ? .isSelected : [])
        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
    }

    private func choose(_ skin: LookSkin?) {
        onPick(skin)
        dismiss()
    }
}
