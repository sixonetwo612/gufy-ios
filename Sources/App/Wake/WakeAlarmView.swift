import SwiftUI

// A time of day shown the way the phone is set up (12 or 24 hour).
enum WakeTimeText {
    static func text(hour: Int, minute: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}

// What the editor sheet is opened for: an alarm, and whether it is brand new.
private struct EditTarget: Identifiable {
    let alarm: WakeAlarm
    let isNew: Bool
    var id: UUID { alarm.id }
}

// The "Wake-up alarm" page: the list of alarms, with a switch on each, and an Add button.
struct WakeAlarmView: View {
    @EnvironmentObject private var wake: WakeAlarmModel
    @State private var target: EditTarget?

    private var atLimit: Bool { wake.alarms.count >= WakeAlarmRules.maxAlarms }

    var body: some View {
        List {
            if wake.authorization == .denied {
                deniedNote
            }
            if wake.alarms.isEmpty {
                emptyState
            } else {
                ForEach(wake.alarms) { alarm in
                    row(alarm)
                }
                .onDelete { offsets in
                    let ids = offsets.map { wake.alarms[$0].id }
                    ids.forEach { wake.delete($0) }
                }
                ringsInLine
            }
            addButton
        }
        .listStyle(.plain)
        .velvetList(nil)
        .navigationTitle("Wake-up alarm")
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(.dark)
        .sheet(item: $target) { item in
            WakeAlarmEditor(alarm: item.alarm, isNew: item.isNew)
        }
        .alert("Wake-up alarm", isPresented: Binding(
            get: { wake.message != nil },
            set: { if !$0 { wake.clearMessage() } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(wake.message ?? "")
        }
    }

    // MARK: pieces

    // One alarm: big time, what it repeats and plays, and the on/off switch.
    private func row(_ alarm: WakeAlarm) -> some View {
        let busy = wake.preparing.contains(alarm.id)
        let timeText = WakeTimeText.text(hour: alarm.hour, minute: alarm.minute)
        return HStack(spacing: 12) {
            Button(action: { target = EditTarget(alarm: alarm, isNew: false) }) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(timeText)
                        .font(Velvet.Font.serif(44, relativeTo: .largeTitle))
                        .foregroundColor(Velvet.Color.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(WakeAlarmText.repeatText(alarm.weekdays) + " · " + alarm.sourceName)
                        .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.muted)
                        .lineLimit(1)
                    if busy {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small).tint(Velvet.Color.primary)
                            Text("Making the alarm sound…")
                                .font(Velvet.Font.medium(13, relativeTo: .footnote))
                                .foregroundColor(Velvet.Color.faint)
                        }
                    }
                }
                .opacity(alarm.isOn ? 1 : 0.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("alarmRow")

            Toggle("Alarm at \(timeText)", isOn: Binding(
                get: { alarm.isOn },
                set: { on in Task { await wake.setOn(alarm.id, on) } }
            ))
            .labelsHidden()
            .tint(Velvet.Color.primary)
            .disabled(busy)
            .accessibilityIdentifier("alarmSwitch")
        }
        .velvetRow()
    }

    // "Rings in 7 h 5 min", worked out again each minute while the page is on screen.
    private var ringsInLine: some View {
        TimelineView(.everyMinute) { context in
            if let ring = wake.nextRing(now: context.date) {
                Text(WakeAlarmText.untilText(from: context.date, to: ring))
                    .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.muted)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .accessibilityIdentifier("ringsIn")
            }
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var addButton: some View {
        VStack(spacing: 8) {
            Button(action: { target = EditTarget(alarm: WakeAlarmRules.newAlarm(), isNew: true) }) {
                Label("Add alarm", systemImage: "plus")
            }
            .buttonStyle(VelvetPillStyle(filled: true))
            .disabled(atLimit)
            .opacity(atLimit ? 0.4 : 1)
            .accessibilityIdentifier("addAlarm")
            if atLimit {
                Text("You can have up to \(WakeAlarmRules.maxAlarms) alarms.")
                    .font(Velvet.Font.medium(13, relativeTo: .footnote))
                    .foregroundColor(Velvet.Color.faint)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "alarm.fill")
                .font(.system(size: 40))
                .foregroundColor(Velvet.Color.primary)
            Text("No alarms yet")
                .font(Velvet.Font.shelfTitle)
                .foregroundColor(Velvet.Color.text)
            Text("Wake up to your own music. The alarm plays a clip of the first song, and the music keeps going after you tap Stop.")
                .font(Velvet.Font.body)
                .foregroundColor(Velvet.Color.muted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 8)
        .accessibilityIdentifier("alarmsEmpty")
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    // Shown when the person said no to alarms: they can only turn it back on in Settings.
    private var deniedNote: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Alarms are turned off for Gufy.", systemImage: "bell.slash")
                .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                .foregroundColor(Velvet.Color.text)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(VelvetPillStyle(filled: false))
            .accessibilityIdentifier("openSettings")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .velvetCard()
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
    }
}
