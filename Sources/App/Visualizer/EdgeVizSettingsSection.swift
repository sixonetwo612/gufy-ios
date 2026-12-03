import SwiftUI
import UIKit

// Settings > Mini player edge: every option of the glowing line along the top of the mini player,
// in plain words. Put inside the Settings list as one section.
struct EdgeVizSettingsSection: View {
    @EnvironmentObject private var edgeViz: EdgeVizModel

    // The neon colour as a SwiftUI colour; it is saved as "#RRGGBB" text.
    private var neonColour: Binding<Color> {
        Binding(
            get: {
                let c = EdgeHex.parse(edgeViz.settings.neonHex) ?? EdgeHex.parse(EdgeHex.defaultNeon)!
                return Color(red: c.r, green: c.g, blue: c.b)
            },
            set: { new in
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                UIColor(new).getRed(&r, green: &g, blue: &b, alpha: &a)
                edgeViz.settings.neonHex = EdgeHex.string(RGBColor(r: Double(r), g: Double(g), b: Double(b)))
            })
    }

    var body: some View {
        Section {
            Picker("Look", selection: $edgeViz.settings.style) {
                ForEach(EdgeVizStyle.allCases, id: \.self) { style in
                    Text(style.displayName).tag(style)
                }
            }
            .accessibilityIdentifier("edgeVizPicker")
            if edgeViz.settings.style != .off {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Strength")
                    Slider(value: $edgeViz.settings.intensity,
                           in: EdgeVizSettings.intensityRange,
                           step: EdgeVizSettings.intensityStep)
                        .accessibilityIdentifier("edgeVizStrength")
                }
                Picker("Motion", selection: $edgeViz.settings.motion) {
                    ForEach(EdgeVizMotion.allCases, id: \.self) { motion in
                        Text(motion.displayName).tag(motion)
                    }
                }
                .accessibilityIdentifier("edgeVizMotionPicker")
                Picker("Colour", selection: $edgeViz.settings.colour) {
                    ForEach(EdgeVizColour.allCases, id: \.self) { colour in
                        Text(colour.displayName).tag(colour)
                    }
                }
                .accessibilityIdentifier("edgeVizColourPicker")
                if edgeViz.settings.colour == .neon {
                    ColorPicker("Neon colour", selection: neonColour, supportsOpacity: false)
                        .accessibilityIdentifier("edgeVizNeonPicker")
                }
                Picker("Height", selection: $edgeViz.settings.height) {
                    ForEach(EdgeHeight.allCases, id: \.self) { height in
                        Text(height.displayName).tag(height)
                    }
                }
                .accessibilityIdentifier("edgeVizHeightPicker")
                Picker("Bar look", selection: $edgeViz.settings.barLook) {
                    ForEach(EdgeBarLook.allCases, id: \.self) { look in
                        Text(look.displayName).tag(look)
                    }
                }
                .accessibilityIdentifier("edgeVizBarLookPicker")
                Toggle("Bounce on every beat", isOn: $edgeViz.settings.beatSync)
                    .accessibilityIdentifier("edgeVizBeatToggle")
                Toggle("Glow on every kick", isOn: $edgeViz.settings.kickGlow)
                    .accessibilityIdentifier("edgeVizKickToggle")
                Toggle("Sparks on big moments", isOn: $edgeViz.settings.sparks)
                    .accessibilityIdentifier("edgeVizSparksToggle")
                Toggle("Singing line", isOn: $edgeViz.settings.voiceLine)
                    .accessibilityIdentifier("edgeVizVoiceToggle")
            }
        } header: {
            Text("Mini player edge")
        } footer: {
            Text("A glowing line along the top of the mini player that moves with the music. Bass is in the middle and the high sounds reach toward the rounded corners. Motion changes how it moves. Bounce on every beat and Glow on every kick follow the drums. Sparks fly up on big moments. The singing line is a thinner line that follows the voice (it needs your Gufy server's song info to know when someone sings; without it, it stays faint). It stops when the music stops, in the background, and is off in Low Power Mode.")
        }
    }
}
