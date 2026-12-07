import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins

// A QR code for a text, drawn sharp (no smoothing) at any size.
struct QRCodeView: View {
    let text: String
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
            } else {
                Color.clear
            }
        }
        .task(id: text) { image = Self.make(text) }
    }

    // CoreImage makes a tiny picture (one pixel per square); it is enlarged here so the squares stay hard-edged.
    static func make(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let small = filter.outputImage else { return nil }
        let big = small.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        guard let picture = CIContext().createCGImage(big, from: big.extent) else { return nil }
        return UIImage(cgImage: picture)
    }
}

// The host's screen: the code and QR for guests, the queue (votes decide the order), the guests, and ending the party.
struct PartyHostView: View {
    @EnvironmentObject private var party: PartyModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmEnd = false
    @State private var kicking: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                invite
                settings
                queue
                guests
                if let message = party.message {
                    Text(message)
                        .font(Velvet.Font.medium(13, relativeTo: .footnote))
                        .foregroundColor(Velvet.Color.muted)
                        .accessibilityIdentifier("partyMessage")
                }
                Button(role: .destructive) { confirmEnd = true } label: { Text("End party") }
                    .buttonStyle(VelvetPillStyle(filled: false))
                    .accessibilityIdentifier("partyEnd")
            }
            .padding(20)
        }
        .background(VelvetBackground(tint: nil))
        .navigationTitle("Party")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: party.role) { _, role in if role == .none { dismiss() } }
        .confirmationDialog("End the party for everyone?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End party", role: .destructive) { Task { await party.endParty() } }
            Button("Keep going", role: .cancel) {}
        }
        .confirmationDialog("Remove this guest?", isPresented: Binding(get: { kicking != nil }, set: { if !$0 { kicking = nil } }),
                            titleVisibility: .visible) {
            Button("Kick \(kicking ?? "")", role: .destructive) {
                if let name = kicking { Task { await party.kick(name) } }
                kicking = nil
            }
            Button("Cancel", role: .cancel) { kicking = nil }
        } message: {
            Text("Their songs and votes go, and they can't join again.")
        }
    }

    // The big QR code, the code in large letters and Share.
    private var invite: some View {
        VStack(spacing: 14) {
            if let link = party.pageLink {
                QRCodeView(text: link.absoluteString)
                    .frame(width: 220, height: 220)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("QR code for the party page")
                    .accessibilityIdentifier("partyQR")
            }
            Text(party.code ?? "")
                .font(Velvet.Font.extraBold(44, relativeTo: .largeTitle))
                .tracking(6)
                .foregroundColor(Velvet.Color.text)
                .accessibilityIdentifier("partyCode")
            if let link = party.pageLink {
                ShareLink(item: link) { Label("Share the page link", systemImage: "square.and.arrow.up") }
                    .buttonStyle(VelvetPillStyle(filled: false))
                    .accessibilityIdentifier("partyShare")
            } else {
                Text("Set your server address in Settings to get a link for guests.")
                    .font(Velvet.Font.medium(13, relativeTo: .footnote))
                    .foregroundColor(Velvet.Color.muted)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .velvetCard(radius: Velvet.Shape.hero)
    }

    private var settings: some View {
        let perGuest = party.view?.perGuest ?? 3
        return Stepper(value: Binding(get: { perGuest }, set: { number in Task { await party.setPerGuest(number) } }), in: 1...10) {
            Text("Songs per guest: \(perGuest)")
                .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                .foregroundColor(Velvet.Color.text)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .velvetCard()
        .accessibilityIdentifier("partyPerGuest")
    }

    private var queue: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Up next")
                .font(Velvet.Font.shelfTitle)
                .foregroundColor(Velvet.Color.text)
            let items = party.view?.items ?? []
            if items.isEmpty {
                Text("Nothing yet. Guests add songs and vote.")
                    .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.muted)
            }
            LazyVStack(spacing: 8) {
                ForEach(items) { item in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                                .foregroundColor(Velvet.Color.text)
                                .lineLimit(1)
                            Text("\(item.artist) · added by \(item.by)")
                                .font(Velvet.Font.medium(12, relativeTo: .caption))
                                .foregroundColor(Velvet.Color.muted)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text("\(item.votes)")
                            .font(Velvet.Font.bold(16, relativeTo: .body))
                            .foregroundColor(Velvet.Color.primary)
                            .accessibilityLabel("\(item.votes) votes")
                        Button { Task { await party.remove(item) } } label: {
                            Image(systemName: "xmark.circle")
                                .font(.title3)
                                .foregroundColor(Velvet.Color.muted)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel("Remove \(item.title)")
                        .accessibilityIdentifier("partyRemove_\(item.id)")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .velvetCard()
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("partyItem_\(item.id)")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("partyQueue")
        }
    }

    private var guests: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Guests")
                .font(Velvet.Font.shelfTitle)
                .foregroundColor(Velvet.Color.text)
            let names = party.view?.guests ?? []
            if names.isEmpty {
                Text("No guests yet.")
                    .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.muted)
            }
            ForEach(names, id: \.self) { name in
                HStack {
                    Text(name)
                        .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.text)
                    Spacer()
                    Button("Kick") { kicking = name }
                        .font(Velvet.Font.semibold(14, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.muted)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("partyKick_\(name)")
                }
                .padding(.horizontal, 14)
                .velvetCard()
            }
        }
    }
}
