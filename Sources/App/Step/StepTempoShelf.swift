import SwiftUI

// Batch 9e (Step tempo): the Home card. Shown only when Batch9Keys.stepTempo is on.
// When off its body is an empty VStack, not a Group, so its .task still runs.
struct StepTempoShelf: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var automix: AutoMixModel
    @ObservedObject private var steps = StepTempoModel.shared
    @AppStorage(Batch9Keys.stepTempo) private var stepTempo = Batch9Keys.stepTempoDefault

    private var stateText: String {
        switch steps.state {
        case .off: return "Plays songs that match your steps"
        case .needsPermission: return "Motion access is off"
        case .unavailable: return "Not available on this phone"
        case .waiting: return "Waiting for steps…"
        case .running(let spm):
            return "\(spm) steps a minute"
        }
    }

    private var isActive: Bool {
        switch steps.state {
        case .waiting, .running: return true
        default: return false
        }
    }

    var body: some View {
        VStack {
            if stepTempo { card }
        }
        .task(id: stepTempo) {
            if stepTempo {
                steps.attach(player: player, automix: automix, tracks: { model.index.tracks })
            } else if steps.state != .off {
                steps.stop()
            }
        }
    }

    private var card: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Step tempo")
                    .font(Velvet.Font.medium(17, relativeTo: .headline))
                    .foregroundColor(.white)
                Text(stateText)
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.muted)
                if steps.noSongsFit, case .running = steps.state {
                    Text("No songs fit this pace yet")
                        .font(Velvet.Font.medium(12, relativeTo: .caption))
                        .foregroundColor(Velvet.Color.muted)
                }
                if steps.state == .needsPermission {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .accessibilityIdentifier("stepTempoSettings")
                }
            }
            Spacer()
            Button(isActive ? "Stop" : "Start") {
                steps.attach(player: player, automix: automix, tracks: { model.index.tracks })
                if isActive { steps.stop() } else { steps.start() }
            }
            .font(Velvet.Font.medium(15, relativeTo: .body))
            .foregroundColor(.white)
            .accessibilityIdentifier("stepTempoStart")
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: Velvet.Shape.card, style: .continuous)
                .fill(Color.white.opacity(0.06))
        )
        .padding(.horizontal, 20)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stepTempoCard")
    }
}
