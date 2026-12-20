import SwiftUI
import UIKit

// Case: the booklet. A slim row on the album page opens a sheet that reads like a CD booklet:
// the covers to page through, the era story, the credits. Plain paper-like pages, no blur, no animation.

/// The row between the header and Play/Shuffle: "Booklet: 4 covers, credits" and a chevron.
struct CaseBookletRow: View {
    let line: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(line)
                    .font(CaseStyle.font(13))
                    .foregroundStyle(CaseStyle.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CaseStyle.ink.opacity(0.72))
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.14)).frame(height: 1) }
            .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.14)).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(line)
        .accessibilityIdentifier("caseBooklet")
    }
}

/// The booklet sheet.
struct CaseBookletView: View {
    let era: SkinEraArt
    let booklet: SkinBooklet
    @Environment(\.dismiss) private var dismiss
    @Environment(\.saverLook) private var saverLook

    var body: some View {
        ZStack(alignment: .topTrailing) {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    covers
                    if !booklet.story.isEmpty { story }
                    if !booklet.credits.isEmpty { credits }
                }
                .padding(.top, 72)
                .padding(.bottom, 40)
                .foregroundStyle(CaseStyle.ink)
            }
            GlassCircleButton(systemImage: "xmark", size: 44, label: "Close", id: "caseBookletClose") { dismiss() }
                .padding(.trailing, 16).padding(.top, 16)
        }
        .background((saverLook ? Color.black : CaseStyle.dark(era.tint, level: 0.1)).ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("caseBookletSheet")
    }

    // MARK: covers

    private var covers: some View {
        let count = booklet.covers.count
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 16) {
                ForEach(Array(booklet.covers.enumerated()), id: \.element.id) { i, cover in
                    VStack(alignment: .leading, spacing: 8) {
                        Color.clear
                            .aspectRatio(1, contentMode: .fit)
                            .overlay { picture(cover.picture) }
                            .clipShape(RoundedRectangle(cornerRadius: 2))
                            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(.white.opacity(0.2), lineWidth: 1))
                        HStack {
                            Text(cover.caption)
                                .font(CaseStyle.font(13, .medium))
                            Spacer(minLength: 8)
                            Text("\(i + 1) of \(count)")
                                .font(CaseStyle.font(13).monospacedDigit())
                                .foregroundStyle(CaseStyle.ink.opacity(0.72))
                        }
                    }
                    .containerRelativeFrame(.horizontal) { width, _ in width - 48 }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(cover.caption), \(i + 1) of \(count)")
                    .accessibilityIdentifier("caseBookletCover.\(i)")
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, 24, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
    }

    @ViewBuilder
    private func picture(_ p: SkinBookletCover.Picture) -> some View {
        switch p {
        case .main:
            SkinArtView(era: era, slot: .cover, contentMode: .fill)
        case .art(let asset):
            ArtAssetView(asset: asset, source: ArtStore.shared, contentMode: .fill) {
                CaseStyle.dark(era.tint, level: 0.15)
            }
        case .file(let url):
            CaseBookletFilePicture(url: url)
        }
    }

    // MARK: story

    private var story: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(era.title)
                .font(CaseStyle.font(22, .bold))
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(booklet.story.enumerated()), id: \.offset) { _, paragraph in
                Text(paragraph)
                    .font(CaseStyle.font(15))
                    .lineSpacing(5)
                    .foregroundStyle(CaseStyle.ink.opacity(0.92))
            }
            if let timeline = booklet.timeline {
                Text(timeline)
                    .font(CaseStyle.font(13))
                    .foregroundStyle(CaseStyle.ink.opacity(0.72))
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("caseBookletStory")
    }

    // MARK: credits

    private var credits: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Credits")
                .font(CaseStyle.font(22, .bold))
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 8)
            ForEach(booklet.credits) { credit in
                VStack(alignment: .leading, spacing: 2) {
                    Text(credit.song)
                        .font(CaseStyle.font(15, .semibold))
                    Text(credit.line)
                        .font(CaseStyle.font(13))
                        .foregroundStyle(CaseStyle.ink.opacity(0.72))
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.14)).frame(height: 1) }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 24)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("caseBookletCredits")
    }
}

/// One of the owner's own pictures, loaded off the main thread.
private struct CaseBookletFilePicture: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.black.opacity(0.3)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .task(id: url) {
            let file = url
            image = await Task.detached(priority: .utility) { AltCoverStore.loadImage(at: file, maxPixel: 1200) }.value
        }
    }
}
