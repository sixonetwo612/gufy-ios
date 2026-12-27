import SwiftUI

// The kinds of rule that can be added.
enum SmartRuleKind: String, CaseIterable, Identifiable {
    case title, artist, album, genre, year, plays, tempo, minutes
    case added, played, notPlayed, liked, mood, downloaded

    var id: String { rawValue }

    var title: String {
        switch self {
        case .title: return "Title"
        case .artist: return "Artist"
        case .album: return "Album"
        case .genre: return "Genre"
        case .year: return "Year"
        case .plays: return "Times played"
        case .tempo: return "Tempo"
        case .minutes: return "Length"
        case .added: return "Recently added"
        case .played: return "Recently played"
        case .notPlayed: return "Not played lately"
        case .liked: return "Liked"
        case .mood: return "Mood"
        case .downloaded: return "Downloaded"
        }
    }

    // What a freshly added rule of this kind says.
    var start: SmartRule {
        switch self {
        case .title: return .text(.title, .contains, "")
        case .artist: return .text(.artist, .contains, "")
        case .album: return .text(.album, .contains, "")
        case .genre: return .text(.genre, .contains, "")
        case .year: return .number(.year, .atLeast(2000))
        case .plays: return .number(.plays, .atLeast(1))
        case .tempo: return .number(.tempo, .atLeast(120))
        case .minutes: return .number(.minutes, .atMost(5))
        case .added: return .addedWithin(days: 30)
        case .played: return .playedWithin(days: 30)
        case .notPlayed: return .notPlayedWithin(days: 90)
        case .liked: return .liked(true)
        case .mood: return .mood(Mood.chill.rawValue)
        case .downloaded: return .downloaded(true)
        }
    }

    init(_ rule: SmartRule) {
        switch rule {
        case .text(let field, _, _):
            switch field {
            case .title: self = .title
            case .artist: self = .artist
            case .album: self = .album
            case .genre: self = .genre
            }
        case .number(let field, _):
            switch field {
            case .year: self = .year
            case .plays: self = .plays
            case .tempo: self = .tempo
            case .minutes: self = .minutes
            }
        case .addedWithin: self = .added
        case .playedWithin: self = .played
        case .notPlayedWithin: self = .notPlayed
        case .liked: self = .liked
        case .mood: self = .mood
        case .downloaded: self = .downloaded
        }
    }
}

// One rule in the editor: its name and a remove button, then the values to set.
struct SmartRuleRow: View {
    @Binding var rule: SmartRule
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(SmartRuleKind(rule).title)
                    .font(Velvet.Font.bold(15, relativeTo: .subheadline))
                Spacer()
                Button(action: remove) {
                    Image(systemName: "minus.circle")
                        .foregroundColor(Velvet.Color.muted)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove rule")
                .accessibilityIdentifier("smartRemoveRule")
            }
            values
        }
    }

    @ViewBuilder private var values: some View {
        switch rule {
        case .text(let field, let test, let text):
            choice("Match", Binding(get: { test }, set: { rule = .text(field, $0, text) })) {
                ForEach(SmartRule.TextTest.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            TextField("Text to look for", text: Binding(get: { text }, set: { rule = .text(field, test, $0) }))
                .autocorrectionDisabled()
                .frame(minHeight: 44)
                .accessibilityIdentifier("smartRuleText")
        case .number(let field, let test):
            numbers(field, test)
        case .addedWithin(let days):
            daysField(days) { rule = .addedWithin(days: $0) }
        case .playedWithin(let days):
            daysField(days) { rule = .playedWithin(days: $0) }
        case .notPlayedWithin(let days):
            daysField(days) { rule = .notPlayedWithin(days: $0) }
        case .liked(let yes):
            choice("Heart", Binding(get: { yes }, set: { rule = .liked($0) })) {
                Text("Liked").tag(true)
                Text("Not liked").tag(false)
            }
        case .mood(let raw):
            choice("Mood", Binding(get: { raw }, set: { rule = .mood($0) })) {
                // Several moods at once ("Chill or Calm") are kept until another one is picked.
                if Mood(rawValue: raw) == nil { Text(SmartRule.moodTitle(raw)).tag(raw) }
                ForEach(Mood.allCases) { Text($0.title).tag($0.rawValue) }
            }
        case .downloaded(let yes):
            choice("On this phone", Binding(get: { yes }, set: { rule = .downloaded($0) })) {
                Text("Downloaded").tag(true)
                Text("Not downloaded").tag(false)
            }
        }
    }

    private func choice<Value: Hashable, Options: View>(
        _ label: String, _ value: Binding<Value>, @ViewBuilder options: () -> Options
    ) -> some View {
        let content = options()
        return Picker(label, selection: value) { content }
            .pickerStyle(.menu)
            .frame(minHeight: 44)
    }

    // 0 = at least, 1 = at most, 2 = between.
    private static func parts(_ test: SmartRule.NumberTest) -> (how: Int, low: Int, high: Int) {
        switch test {
        case .atLeast(let n): return (0, n, n)
        case .atMost(let n): return (1, n, n)
        case .between(let a, let b): return (2, a, b)
        }
    }

    private func set(_ field: SmartRule.NumberField, _ how: Int, _ low: Int, _ high: Int) {
        rule = .number(field, how == 0 ? .atLeast(low) : how == 1 ? .atMost(low) : .between(low, high))
    }

    @ViewBuilder private func numbers(_ field: SmartRule.NumberField, _ test: SmartRule.NumberTest) -> some View {
        let now = Self.parts(test)
        choice("Compare", Binding(get: { now.how }, set: { set(field, $0, now.low, now.high) })) {
            Text("at least").tag(0)
            Text("at most").tag(1)
            Text("between").tag(2)
        }
        HStack(spacing: 12) {
            NumberBox(value: now.low) { set(field, now.how, $0, now.high) }
            if now.how == 2 {
                Text("and")
                NumberBox(value: now.high) { set(field, now.how, now.low, $0) }
            }
        }
    }

    private func daysField(_ days: Int, set: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 8) {
            Text("In the last")
            NumberBox(value: days, set: set)
            Text("days")
        }
    }
}

// A whole-number field that reports every keystroke (so the song count follows).
private struct NumberBox: View {
    let value: Int
    let set: (Int) -> Void
    @State private var text = ""

    var body: some View {
        TextField("0", text: $text)
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .frame(width: 80)
            .frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Velvet.Color.cardRaised))
            .onAppear { text = String(value) }
            .onChange(of: text) { _, new in
                // At most 6 digits, so no number gets silly.
                set(Int(new.filter { $0.isNumber }.prefix(6)) ?? 0)
            }
    }
}
