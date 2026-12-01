import Foundation
import AVFoundation

// Lets the player start a song while it is still downloading.
//
// How it works, in plain words:
// - The song is downloaded once, in one go, into a file (see `SongDownload`).
// - The player is given a made-up address (gufy-song://...) instead of the real one. When it
//   asks for bytes of that address, this class answers from the file on disk, as soon as
//   those bytes have arrived. Bytes that are not there yet make the player wait.
// - So there is only ever one download per song, and the radio can sleep once it is done.
final class SongStreamLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let scheme = "gufy-song"

    private let download: SongDownload
    private let contentType: String
    // The player's questions are answered on this one queue (the delegate queue).
    private let queue = DispatchQueue(label: "xyz.gufy.songloader")
    private var pending: [AVAssetResourceLoadingRequest] = []
    private var reader: FileHandle?

    init(download: SongDownload) {
        self.download = download
        self.contentType = SongStreamLoader.contentType(forExtension: download.source.fileExtension)
        super.init()
        // Whenever new bytes arrive, see if a waiting question can be answered now.
        download.onProgress = { [weak self] in
            guard let self = self else { return }
            self.queue.async { self.serve() }
        }
    }

    // Why the download failed, if it did (for the log and for choosing a fallback).
    var downloadError: Error? { download.progress().error }

    // The player item's asset: it carries the made-up address and asks this class for the bytes.
    func makeAsset() -> AVURLAsset {
        let address = URL(string: "\(SongStreamLoader.scheme)://song/\(download.source.cacheKey).\(download.source.fileExtension)")!
        let asset = AVURLAsset(url: address)
        asset.resourceLoader.setDelegate(self, queue: queue)
        return asset
    }

    // The file type the player is told about (a UTType identifier), from the file ending.
    static func contentType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "flac": return "org.xiph.flac"
        case "mp3": return "public.mp3"
        case "m4a", "mp4", "alac": return "com.apple.m4a-audio"
        case "aac": return "public.aac-audio"
        case "wav", "wave": return "com.microsoft.waveform-audio"
        case "aif", "aiff": return "public.aiff-audio"
        case "ogg", "oga": return "org.xiph.ogg-audio"   // iOS cannot play it; the failure is logged
        default: return "public.audio"
        }
    }

    // MARK: AVAssetResourceLoaderDelegate (called on `queue`)

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        pending.append(loadingRequest)
        serve()
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        pending.removeAll { $0 === loadingRequest }
    }

    // MARK: answering

    // Answers every waiting question as far as the file allows; the rest keep waiting.
    private func serve() {
        let state = download.progress()
        var stillWaiting: [AVAssetResourceLoadingRequest] = []
        for request in pending where !request.isFinished && !request.isCancelled {
            if !answer(request, state: state) { stillWaiting.append(request) }
        }
        pending = stillWaiting
    }

    // Returns true when the question is completely answered (or failed).
    private func answer(_ request: AVAssetResourceLoadingRequest, state: SongDownload.Progress) -> Bool {
        if let error = state.error {
            request.finishLoading(with: error)
            return true
        }
        // The full size: sent by the server, or the final size once everything is in.
        // (A transcode has no size up front, so those songs start when the download ends.)
        guard let length = state.total ?? (state.finished ? state.bytes : nil) else { return false }

        if let info = request.contentInformationRequest {
            info.contentType = contentType
            info.contentLength = length
            info.isByteRangeAccessSupported = true
        }
        guard let data = request.dataRequest else {
            request.finishLoading()
            return true
        }

        var position = data.currentOffset
        let end = data.requestsAllDataToEndOfResource
            ? length
            : min(length, data.requestedOffset + Int64(data.requestedLength))
        while position < end {
            let available = state.bytes - position
            if available <= 0 { break }
            let size = Int(min(available, end - position, 256 * 1024))
            guard let chunk = read(at: position, count: size, from: state.file), !chunk.isEmpty else { break }
            data.respond(with: chunk)
            position += Int64(chunk.count)
        }
        if position >= end {
            request.finishLoading()
            return true
        }
        if state.finished && position >= state.bytes {
            request.finishLoading(with: URLError(.badServerResponse))   // the file is shorter than promised
            return true
        }
        return false    // wait for more bytes
    }

    private func read(at offset: Int64, count: Int, from file: URL) -> Data? {
        if reader == nil { reader = try? FileHandle(forReadingFrom: file) }
        guard let reader = reader else { return nil }
        do {
            try reader.seek(toOffset: UInt64(offset))
            return try reader.read(upToCount: count)
        } catch {
            return nil
        }
    }
}
