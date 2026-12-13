import SwiftUI

// The search page of Settings: type a word, tap a result, and Settings scrolls to that setting.
struct SettingsSearchView: View {
    // Gives the row to scroll to for a result, or nil when that setting is not on this phone.
    let resolve: (SettingsEntry) -> String?
    // Called with the row to scroll to when a result is tapped.
    let onPick: (String) -> Void

    @State private var text = ""
    @FocusState private var focused: Bool
    // The real TextField appears only once the field is tapped: a TextField built during the push
    // looped layout of the whole sheet on CI for 5-100 s (TODO.md, CI notes).
    @State private var editing = false

    private var results: [(entry: SettingsEntry, target: String)] {
        return SettingsIndex.search(text).compactMap { entry in
            resolve(entry).map { (entry: entry, target: $0) }
        }
    }

    var body: some View {
        MainThreadWatchdog.shared.countEvent("SettingsSearchView.body")
        let found = results
        return VStack(spacing: 0) {
            field
            if found.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 40, weight: .light))
                        .foregroundColor(Velvet.Color.muted)
                    Text("Nothing found")
                        .font(Velvet.Font.medium(15, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("settingsSearchEmpty")
            } else {
                List {
                    ForEach(found, id: \.entry.id) { item in
                        Button(action: { pick(item.target) }) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.entry.title)
                                    .font(Velvet.Font.medium(17, relativeTo: .body))
                                    .foregroundColor(Velvet.Color.text)
                                Text(item.entry.section)
                                    .font(Velvet.Font.medium(13, relativeTo: .footnote))
                                    .foregroundColor(Velvet.Color.muted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .velvetRow()
                        .accessibilityIdentifier("settingsSearchResult-\(item.entry.id)")
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .velvetPlayerWash()
        .navigationTitle("Search settings")
        .navigationBarTitleDisplayMode(.inline)
        // No auto-focus during the push; pick() puts the keyboard away before the page pops.
    }

    private func pick(_ target: String) {
        guard focused else { onPick(target); return }
        focused = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onPick(target) }
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(Velvet.Color.muted)
            if editing {
                TextField("Search settings", text: $text)
                    .focused($focused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .foregroundColor(Velvet.Color.text)
                    .accessibilityIdentifier("settingsSearchField")
                    .onAppear { focused = true }
            } else {
                Button(action: { editing = true }) {
                    Text("Search settings")
                        .foregroundColor(Velvet.Color.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settingsSearchField")
            }
            if !text.isEmpty {
                Button(action: { text = "" }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(Velvet.Color.muted)
                }
                .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .velvetCard()
        .padding(.horizontal, 12)    // lines up with the result cards
        .padding(.vertical, 8)
    }
}
