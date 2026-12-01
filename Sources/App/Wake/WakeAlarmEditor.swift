import SwiftUI

// The sheet for adding or changing one alarm.
struct WakeAlarmEditor: View {
    @EnvironmentObject private var wake: WakeAlarmModel
    @Environment(\.dismiss) private var dismiss

    private let isNew: Bool
    @State private var alarm: WakeAlarm
    @State private var time: Date          // the wheel works with a Date; hour and minute are read from it on Save
    @State private var saving = false

    init(alarm: WakeAlarm, isNew: Bool) {
        self.isNew = isNew
        _alarm = State(initialValue: alarm)
        let date = Calendar.current.date(bySettingHour: alarm.hour, minute: alarm.minute, second: 0, of: Date()) ?? Date()
        _time = State(initialValue: date)
    }

    // What the picker offers: the model's choices, plus the alarm's current one if it is not in there.
    private var options: [WakeChoice] {
        var list = wake.choices()
        if !list.contains(where: { $0.source == alarm.source }) {
            list.insert(WakeChoice(source: alarm.source, name: alarm.sourceName), at: 0)
        }
        return list
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                        .velvetCard()
                        .accessibilityIdentifier("alarmTimePicker")

                    daysCard
                    optionsCard

                    if !isNew {
                        Button(role: .destructive) {
                            wake.delete(alarm.id)
                            dismiss()
                        } label: {
                            Text("Delete alarm")
                                .font(Velvet.Font.semibold(16, relativeTo: .body))
                                .foregroundColor(.red)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .velvetCard()
                        }
                        .accessibilityIdentifier("deleteAlarm")
                    }
                }
                .padding(16)
            }
            .velvetBackground(nil)
            .navigationTitle(isNew ? "New alarm" : "Change alarm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("alarmCancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(saving)
                        .accessibilityIdentifier("alarmSave")
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
    }

    // MARK: pieces

    private var daysCard: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(WakeAlarmRules.weekdayOrder, id: \.self) { day in
                    dayButton(day)
                }
            }
            Text(WakeAlarmText.repeatText(alarm.weekdays))
                .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                .foregroundColor(Velvet.Color.muted)
                .accessibilityIdentifier("repeatText")
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .velvetCard()
    }

    // One round day button: filled when the day is chosen.
    private func dayButton(_ day: Int) -> some View {
        let chosen = alarm.weekdays.contains(day)
        return Button(action: {
            if chosen {
                alarm.weekdays.removeAll { $0 == day }
            } else {
                alarm.weekdays = (alarm.weekdays + [day]).sorted()
            }
        }) {
            Text(WakeAlarmText.dayLetter(day))
                .font(Velvet.Font.bold(15, relativeTo: .subheadline))
                .foregroundColor(chosen ? Velvet.Color.ink : Velvet.Color.text)
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
                .background(Circle().fill(chosen ? Velvet.Color.text : Velvet.Color.cardRaised))
                .frame(maxWidth: 46)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("day\(day)")
    }

    private var optionsCard: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Wake up to")
                    .font(Velvet.Font.medium(16, relativeTo: .body))
                    .foregroundColor(Velvet.Color.text)
                Spacer()
                Picker("Wake up to", selection: Binding(
                    get: { alarm.source },
                    set: { source in
                        alarm.source = source
                        if let choice = options.first(where: { $0.source == source }) {
                            alarm.sourceName = choice.name
                        }
                    }
                )) {
                    ForEach(options) { choice in
                        Text(choice.name).tag(choice.source)
                    }
                }
                .pickerStyle(.menu)
                .tint(Velvet.Color.muted)
                .accessibilityIdentifier("alarmSource")
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            divider
            toggleRow("Snooze (\(WakeAlarmRules.snoozeMinutes) min)", isOn: $alarm.snooze, id: "alarmSnooze")
            divider
            toggleRow("Keep playing after Stop", isOn: $alarm.keepPlaying, id: "alarmKeepPlaying")
        }
        .velvetCard()
    }

    private var divider: some View {
        Rectangle().fill(Velvet.Color.rule).frame(height: 1).padding(.leading, 16)
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>, id: String) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(Velvet.Font.medium(16, relativeTo: .body))
                .foregroundColor(Velvet.Color.text)
        }
        .tint(Velvet.Color.primary)
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .accessibilityIdentifier(id)
    }

    // Takes hour and minute from the wheel, saves, then closes.
    private func save() {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        alarm.hour = parts.hour ?? alarm.hour
        alarm.minute = parts.minute ?? alarm.minute
        saving = true
        Task {
            await wake.save(alarm)
            dismiss()
        }
    }
}
