import SwiftUI
import UIKit

// Batch 9d: the saved song moments (moments.json in Application Support/Gufy, MomentList rules).
// One shared copy, so Now Playing's "Save moment" row needs no new environment object. Builder B3.
@MainActor
final class MomentsModel: ObservableObject {
    static let shared = MomentsModel()

    @Published private(set) var list = MomentList()

    private let file: URL

    // `file` is only given by tests; the app uses Application Support/Gufy/moments.json.
    init(file: URL? = nil) {
        self.file = file ?? MomentsModel.defaultFile()
        if let data = try? Data(contentsOf: self.file),
           let saved = try? JSONDecoder().decode(MomentList.self, from: data) {
            list = saved
        }
    }

    static func defaultFile() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Gufy", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("moments.json")
    }

    // Saves the 15 s around what is playing now (MomentMath.window), gives a light haptic and
    // a VoiceOver announcement "Moment saved". Does nothing without a playing song.
    func saveNow(player: PlayerModel) {
        guard let track = player.currentTrack else { return }
        let length = player.duration > 0 ? player.duration : Double(track.durationMs ?? 0) / 1000.0
        guard let window = MomentMath.window(position: player.elapsed(), duration: length) else { return }
        let moment = Moment(id: UUID().uuidString, trackKey: track.key, title: track.title,
                            artist: track.artist, album: track.album, albumKey: track.albumKey,
                            start: window.start, length: window.length,
                            created: Int(Date().timeIntervalSince1970))
        list.add(moment)
        save()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        UIAccessibility.post(notification: .announcement, argument: "Moment saved")
    }

    func delete(id: String) {
        list.remove(id: id)
        save()
    }

    // Writes the whole list in one go (atomic: a crash never leaves half a file).
    private func save() {
        guard let data = try? JSONEncoder().encode(list) else { return }
        try? data.write(to: file, options: .atomic)
    }

    // "0:48–1:03" for a moment's start and end.
    static func range(of moment: Moment) -> String {
        func clock(_ seconds: Double) -> String {
            let whole = Int(seconds.rounded())
            return "\(whole / 60):" + String(format: "%02d", whole % 60)
        }
        return clock(moment.start) + "–" + clock(moment.start + moment.length)
    }

    // The cover picture of a moment's song: saved with a download first, else from the server.
    static func coverImage(for moment: Moment, model: AppModel) async -> UIImage? {
        let thumb = model.index.albums.first(where: { $0.id == moment.albumKey })?.thumb
            ?? model.index.tracks.first(where: { $0.key == moment.trackKey })?.thumb
        guard let thumb = thumb else { return nil }
        if let saved = DownloadStore.shared.coverFile(thumb: thumb),
           let data = try? Data(contentsOf: saved), let picture = UIImage(data: data) {
            return picture
        }
        guard !model.isFake, let server = model.server else { return nil }
        return await CoverStore.shared.image(thumb: thumb, side: 600, server: server)
    }
}
