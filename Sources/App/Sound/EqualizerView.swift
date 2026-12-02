import SwiftUI

// Settings > Equalizer: on/off, presets, 10 band sliders, preamp, AutoEQ headphone search.
struct EqualizerView: View {
    @EnvironmentObject private var equalizer: EqualizerModel

    private var settings: EQSettings { equalizer.settings }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                toggleCard
                if let headphone = settings.headphone {
                    headphoneCard(headphone)
                } else {
                    presetsCard
                    bandsCard
                    preampCard
                }
                headphonesLink
            }
            .padding(16)
        }
        .velvetBackground(nil)
        .navigationTitle("Equalizer")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: cards

    private var toggleCard: some View {
        Toggle(isOn: Binding(get: { settings.enabled }, set: { equalizer.setEnabled($0) })) {
            Text("Equalizer")
                .font(Velvet.Font.medium(16, relativeTo: .body))
                .foregroundColor(Velvet.Color.text)
        }
        .tint(Velvet.Color.primary)
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .velvetCard()
        .accessibilityIdentifier("eqToggle")
    }

    private var presetsCard: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(EQPresets.all, id: \.name) { preset in
                    chip(preset.name, chosen: settings.preset == preset.name) {
                        equalizer.setPreset(preset.name)
                    }
                }
                if settings.preset == EQPresets.customName {
                    chip(EQPresets.customName, chosen: true) {}
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func chip(_ title: String, chosen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Velvet.Font.semibold(14, relativeTo: .subheadline))
                .foregroundColor(chosen ? Velvet.Color.ink : Velvet.Color.text)
                .padding(.horizontal, 14)
                .frame(minHeight: 40)
                .background(Capsule().fill(chosen ? Velvet.Color.text : Velvet.Color.cardRaised))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("eqPreset-\(title)")
    }

    private var bandsCard: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(0..<EQMath.bandCount, id: \.self) { band in
                bandColumn(band)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 4)
        .velvetCard()
        .opacity(settings.enabled ? 1 : 0.6)
    }

    private func bandColumn(_ band: Int) -> some View {
        let gain = settings.gains[band]
        let label = EQMath.bandLabels[band]
        return VStack(spacing: 6) {
            Text(Self.dbText(gain))
                .font(Velvet.Font.medium(10, relativeTo: .caption2))
                .foregroundColor(Velvet.Color.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .monospacedDigit()
            // A normal slider turned on its side: up is more.
            Slider(value: Binding(get: { settings.gains[band] },
                                  set: { equalizer.setGain(band: band, db: $0) }),
                   in: EQMath.gainRange, step: EQMath.gainStep)
                .tint(Velvet.Color.primary)
                .frame(width: 160)
                .rotationEffect(.degrees(-90))
                .frame(width: 30, height: 160)
                .accessibilityLabel("\(label) hertz")
                .accessibilityValue("\(Self.dbText(gain)) decibels")
                .accessibilityIdentifier("eqBand\(band)")
            Text(label)
                .font(Velvet.Font.semibold(11, relativeTo: .caption2))
                .foregroundColor(Velvet.Color.text)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
    }

    private var preampCard: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Preamp")
                    .font(Velvet.Font.medium(16, relativeTo: .body))
                    .foregroundColor(Velvet.Color.text)
                Spacer()
                Text("\(Self.dbText(settings.preamp)) dB")
                    .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.muted)
                    .monospacedDigit()
            }
            Slider(value: Binding(get: { settings.preamp },
                                  set: { equalizer.setPreamp(db: $0) }),
                   in: EQMath.preampRange, step: EQMath.gainStep)
                .tint(Velvet.Color.primary)
                .accessibilityLabel("Preamp")
                .accessibilityValue("\(Self.dbText(settings.preamp)) decibels")
                .accessibilityIdentifier("eqPreamp")
            Text("Gufy lowers the volume by itself when you boost, so the sound never distorts.")
                .font(Velvet.Font.medium(12, relativeTo: .caption))
                .foregroundColor(Velvet.Color.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
            if settings.preamp > 0 {
                Text("Above 0 dB, a limiter keeps loud parts from crackling.")
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("eqPreampLimiterHint")
            }
        }
        .padding(16)
        .velvetCard()
        .opacity(settings.enabled ? 1 : 0.6)
    }

    private func headphoneCard(_ headphone: EQHeadphone) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(headphone.name)
                .font(Velvet.Font.bold(18, relativeTo: .headline))
                .foregroundColor(Velvet.Color.text)
                .accessibilityIdentifier("eqHeadphoneName")
            Text("\(headphone.filters.count) filters, preamp \(Self.dbText(headphone.preamp)) dB")
                .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                .foregroundColor(Velvet.Color.muted)
            Button {
                equalizer.backToMyEQ()
            } label: {
                Text("Back to my EQ")
                    .font(Velvet.Font.semibold(16, relativeTo: .body))
                    .foregroundColor(Velvet.Color.ink)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Capsule().fill(Velvet.Color.text))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("eqBack")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .velvetCard()
    }

    private var headphonesLink: some View {
        NavigationLink {
            AutoEQSearchView()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Headphones (AutoEQ)")
                        .font(Velvet.Font.medium(16, relativeTo: .body))
                        .foregroundColor(Velvet.Color.text)
                    Text("Match the sound to your headphones")
                        .font(Velvet.Font.medium(13, relativeTo: .footnote))
                        .foregroundColor(Velvet.Color.muted)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(Velvet.Color.faint)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 60)
            .velvetCard()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("eqHeadphones")
    }

    // "+6", "-2.5", "0".
    static func dbText(_ db: Double) -> String {
        if db == 0 { return "0" }
        let text = db == db.rounded() ? String(Int(db)) : String(format: "%.1f", db)
        return db > 0 ? "+" + text : text
    }
}

// The headphone search page: type a name, tap a result to use its profile.
struct AutoEQSearchView: View {
    @EnvironmentObject private var equalizer: EqualizerModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var store: AutoEQStore
    @State private var query = ""
    @State private var applying: String?
    @State private var problem: String?

    init() {
        // The model is not known yet here, so the demo flag is read from the launch arguments.
        _store = StateObject(wrappedValue: AutoEQStore(fake: ProcessInfo.processInfo.arguments.contains("-FakePlex")))
    }

    private var results: [AutoEQEntry] {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            // The demo list is tiny, so show all of it; the real one is far too long.
            return equalizer.isFake ? store.entries : []
        }
        return AutoEQ.search(store.entries, query: query)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                TextField("Search headphones", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(Velvet.Font.medium(16, relativeTo: .body))
                    .foregroundColor(Velvet.Color.text)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 48)
                    .velvetCard()
                    .accessibilityIdentifier("autoeqSearch")

                if let problem = problem {
                    note(problem)
                }
                switch store.state {
                case .idle, .loading:
                    HStack(spacing: 10) {
                        ProgressView().tint(Velvet.Color.muted)
                        Text("Loading the headphone list")
                            .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                            .foregroundColor(Velvet.Color.muted)
                    }
                    .padding(.top, 8)
                    .accessibilityIdentifier("autoeqLoading")
                case .failed(let message):
                    note(message)
                    Button("Try again") { Task { await store.load() } }
                        .accessibilityIdentifier("autoeqRetry")
                case .ready:
                    if results.isEmpty {
                        note(query.trimmingCharacters(in: .whitespaces).isEmpty
                             ? "Type a headphone name, for example HD 650."
                             : "No headphones match that.")
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, entry in
                                if index > 0 {
                                    Rectangle().fill(Velvet.Color.rule).frame(height: 1).padding(.leading, 16)
                                }
                                row(entry)
                            }
                        }
                        .velvetCard()
                    }
                }
            }
            .padding(16)
        }
        .velvetBackground(nil)
        .navigationTitle("Headphones")
        .navigationBarTitleDisplayMode(.inline)
        // The list is only downloaded when this page opens.
        .task { await store.load() }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Velvet.Font.medium(14, relativeTo: .subheadline))
            .foregroundColor(Velvet.Color.muted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
    }

    private func row(_ entry: AutoEQEntry) -> some View {
        Button {
            apply(entry)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                        .font(Velvet.Font.medium(16, relativeTo: .body))
                        .foregroundColor(Velvet.Color.text)
                    if !entry.source.isEmpty {
                        Text(entry.source)
                            .font(Velvet.Font.medium(13, relativeTo: .footnote))
                            .foregroundColor(Velvet.Color.muted)
                    }
                }
                Spacer()
                if applying == entry.id { ProgressView().tint(Velvet.Color.muted) }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(applying != nil)
        .accessibilityIdentifier("autoeqResult")
    }

    private func apply(_ entry: AutoEQEntry) {
        applying = entry.id
        problem = nil
        Task {
            do {
                let profile = try await store.profile(for: entry)
                equalizer.applyHeadphone(name: entry.name, profile: profile)
                applying = nil
                dismiss()
            } catch let error as AutoEQError {
                problem = error.errorDescription
                applying = nil
            } catch {
                problem = "Could not download that profile. Check your internet connection."
                applying = nil
            }
        }
    }
}
