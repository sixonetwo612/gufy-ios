import SwiftUI

// Behind a Home screen's bottom bar: solid ground down to the screen edge and a 16 pt fade above it,
// so the list never shows through, between or under the bar.
struct SkinBarGround: ViewModifier {
    let ground: Color

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity)
            .padding(.top, 16)
            .background {
                VStack(spacing: 0) {
                    LinearGradient(colors: [ground.opacity(0), ground], startPoint: .top, endPoint: .bottom)
                        .frame(height: 16)
                    ground
                }
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
            }
    }
}
