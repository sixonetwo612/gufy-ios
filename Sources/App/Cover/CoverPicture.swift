import SwiftUI
import UIKit

// What was picked from the cover's menu (or with a pinch). Now Playing opens it.
enum CoverChoice {
    case fullSize   // the cover on its own, with zoom
    case songInfo   // the Song info sheet
    case share      // the song share card
}

// The song's cover as one big picture, for the full-size viewer and the share cards.
// Never fails: without a picture it draws the same kind of coloured tile CoverView shows.
enum CoverPicture {
    @MainActor
    static func load(track: Track, model: AppModel) async -> UIImage {
        // LockScreenStill also finds covers saved with a download, so this works with no network.
        if !model.isFake, let thumb = track.thumb, let server = model.server,
           let image = await LockScreenStill.load(thumb: thumb, server: server) {
            return image
        }
        return placeholder(title: track.album)
    }

    @MainActor
    static func placeholder(title: String, side: CGFloat = 1000) -> UIImage {
        let hue = CGFloat(Format.fnv1a64(title) % 360) / 360
        let top = UIColor(hue: hue, saturation: 0.55, brightness: 0.85, alpha: 1)
        let bottom = UIColor(hue: hue, saturation: 0.75, brightness: 0.45, alpha: 1)
        let letter = title.first.map { String($0).uppercased() } ?? "♪"
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: side, height: side)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let colours = [top.cgColor, bottom.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours, locations: [0, 1]) {
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: side, y: side), options: [])
            }
            let text = NSAttributedString(string: letter, attributes: [
                .font: UIFont.systemFont(ofSize: side * 0.42, weight: .bold),
                .foregroundColor: UIColor.white.withAlphaComponent(0.9),
            ])
            let box = text.size()
            text.draw(at: CGPoint(x: (side - box.width) / 2, y: (side - box.height) / 2))
        }
    }
}
