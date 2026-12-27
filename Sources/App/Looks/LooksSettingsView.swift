import SwiftUI

// Settings > Looks: Saver, theme, font, flat mode, cover tint, app icon, sideways Now Playing.
// Reads and writes LookStore.shared (theme, font, flat, coverTint), AppIconSwitcher (icon)
// and @AppStorage(NowPlayingSideways.key) (sideways, default true).
struct LooksSettingsView: View {
    @AppStorage(NowPlayingSideways.key) private var sideways = true
    @AppStorage(ArtSettings.enabledKey) private var artOn = ArtSettings.enabledDefault
    @AppStorage(ArtSettings.cellularKey) private var artCellular = ArtSettings.cellularDefault
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var artStore = ArtStore.shared
    @State private var icon = AppIconChoice.standard
    @State private var iconFailed = false

    private let columns = [GridItem(.adaptive(minimum: 80), spacing: 14)]

    var body: some View {
        // Read here so the screen redraws when a look changes.
        let store = LookStore.shared
        let flat = Binding(get: { store.flat }, set: { store.setFlat($0) })
        let tint = Binding(get: { store.coverTint }, set: { store.setCoverTint($0) })

        let followEra = Binding(get: { store.skinFollowsEra }, set: { store.setSkinFollowsEra($0) })
        let shuffle = Binding(get: { store.skinShuffle }, set: { store.setSkinShuffle($0) })
        let saver = Binding(get: { store.saver }, set: { store.setSaver($0) })

        List {
            Section {
                Toggle("Look follows the era", isOn: followEra)
                    .accessibilityIdentifier("skinFollowEraToggle")
                eraLooksLink(store)
                Toggle("Shuffle looks", isOn: shuffle)
                    .accessibilityIdentifier("skinShuffleToggle")
                WithNowPlayingModel { model in
                    LookSkinGrid(model: model, chosen: store.skin) { store.setSkin($0) }
                }
            } header: {
                Text("Look")
            } footer: {
                Text("Shuffle picks a new look each time another album starts. Eras paired to a look keep it.")
                    .footerText()
            }
            .id("looks.skin")

            Section {
                Toggle("Saver", isOn: saver)
                    .accessibilityIdentifier("saverToggle")
            } footer: {
                Text("Pure black, no glass or motion. Uses the least battery on OLED screens.")
                    .footerText()
            }
            .id("looks.saver")

            Section("Theme") {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(LookTheme.allCases) { theme in
                        themeSwatch(theme, selected: store.theme == theme) { store.setTheme(theme) }
                    }
                }
                .padding(.vertical, 6)
            }
            .id("looks.theme")

            Section("Font") {
                ForEach(LookFont.allCases) { choice in
                    fontRow(choice, selected: store.font == choice) { store.setFont(choice) }
                }
            }
            .id("looks.font")

            Section {
                Toggle("Flat look", isOn: flat)
                    .accessibilityIdentifier("flatToggle")
            } footer: {
                Text("No glows, blurs or glass: plain colours only.")
                    .footerText()
            }
            .id("looks.flat")

            Section {
                Toggle("Tint the app to the playing cover", isOn: tint)
                    .accessibilityIdentifier("coverTintToggle")
            } footer: {
                Text("Colours follow the album that's playing. Grey covers keep the theme.")
                    .footerText()
            }
            .id("looks.coverTint")

            Section {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(AppIconChoice.allCases) { choice in
                        iconPreview(choice, selected: icon == choice)
                    }
                }
                .padding(.vertical, 6)
            } header: {
                Text("App icon")
            } footer: {
                if iconFailed { Text("This copy of Gufy can't change its icon.") }
            }
            .id("looks.icon")

            Section {
                Toggle("Your art", isOn: $artOn)
                    .accessibilityIdentifier("artToggle")
                Toggle("Use cellular for art", isOn: $artCellular)
                    .disabled(!artOn)
                    .accessibilityIdentifier("artCellularToggle")
            } header: {
                Text("Your art")
            } footer: {
                Text("Moving covers, banners and name logos from your Gufy server. Off shows the usual covers and titles. Videos only download on Wi-Fi unless cellular is on.")
                    .footerText()
            }
            .id("looks.art")

            Section {
                Toggle("Turn Now Playing sideways", isOn: $sideways)
                    .accessibilityIdentifier("sidewaysToggle")
            } header: {
                Text("Now Playing")
            } footer: {
                Text("Turn your phone to see the cover and controls side by side.")
                    .footerText()
            }
            .id("looks.sideways")
        }
        .navigationTitle("Looks")
        .task { icon = AppIconSwitcher.current }
    }

    // "Looks per era": opens the pairing screen; shows how many of the library's eras are paired.
    private func eraLooksLink(_ store: LookStore) -> some View {
        let entries = EraLooksData.entries(albums: model.index.albums, artOn: artOn, byEra: store.skinByEra) {
            artStore.album(album: $0.title, artist: $0.artist)
        }
        let summary = EraPairing.summary(pairedCount: entries.filter { $0.row.paired != nil }.count)
        return NavigationLink {
            EraLooksView()
        } label: {
            HStack {
                Text("Looks per era")
                Spacer()
                Text(summary).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(EraPairingIDs.link)
        .accessibilityValue(summary)
    }

    // A small rounded square in the theme's ground colour, with a dot in its accent colour.
    private func swatch(ground: UInt32, accent: UInt32, ring: Bool, shape: some Shape) -> some View {
        ZStack {
            shape.fill(Color(hex: ground))
            Circle().fill(Color(hex: accent)).frame(width: 22, height: 22)
        }
        .frame(width: 56, height: 56)
        .overlay(shape.stroke(ring ? Color.accentColor : Color.white.opacity(0.15), lineWidth: ring ? 3 : 1))
    }

    private func themeSwatch(_ theme: LookTheme, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                swatch(ground: theme.palette.groundTop, accent: theme.palette.primary, ring: selected,
                       shape: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(theme.title).font(.footnote).foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("theme.\(theme.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func fontRow(_ f: LookFont, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.title).font(.footnote).foregroundStyle(.secondary)
                    Text("Night Drive").font(Velvet.Font.make(.medium, 20, .title2, f.titles))
                    Text("Gufy plays your music").font(Velvet.Font.make(.medium, 15, .body, f.text))
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("font.\(f.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // The icon's preview uses the matching theme's colours (the main icon is the Velvet theme).
    private func iconPreview(_ choice: AppIconChoice, selected: Bool) -> some View {
        let palette = (LookTheme(rawValue: choice.rawValue) ?? .velvet).palette
        return Button {
            Task {
                if await AppIconSwitcher.set(choice) { icon = choice } else { iconFailed = true }
            }
        } label: {
            VStack(spacing: 6) {
                swatch(ground: palette.groundTop, accent: palette.primary, ring: selected,
                       shape: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(choice.title).font(.footnote).foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("icon.\(choice.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
