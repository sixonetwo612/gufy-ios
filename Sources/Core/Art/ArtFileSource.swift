import Foundation

/// Settings for the owner's art (Settings > Looks).
public enum ArtSettings {
    /// "Your art" on/off. Off = the app looks exactly as without art.
    public static let enabledKey = "art.enabled"
    public static let enabledDefault = true
    /// "Use cellular for art": videos may download on cellular / expensive networks.
    public static let cellularKey = "art.cellular"
    public static let cellularDefault = false
    /// Blob cache limit; oldest-used files are removed first.
    public static let cacheLimitBytes: Int64 = 1 << 30
    /// Launch argument: use the built-in fixture manifest and generated blobs, no server.
    public static let fakeArgument = "-FakeArt"
}

/// What the art views need from the store. `ArtStore` implements it; view tests use a fake.
/// Rule 2 (ART.md): every method returns nil instead of failing; nothing here blocks playback.
@MainActor
public protocol ArtFileSource: AnyObject {
    /// The manifest entry for an album, nil if art is off, there is no manifest, or no match.
    func album(album: String, artist: String) -> ArtAlbum?
    /// The cached file for a blob, if it is on disk now. No network, never blocks.
    func cachedFile(sha256: String, type: ArtAsset.Kind) -> URL?
    /// The cached file, downloading it first if the network rule allows:
    /// png/jpg (stills and posters) on any network; mp4 only on Wi-Fi unless "Use cellular for art".
    /// nil = not available now (off, offline, not allowed, or the download failed).
    func file(sha256: String, type: ArtAsset.Kind) async -> URL?
    /// Whether moving art may play now (art on; not Low Power / background is up to the view).
    var videoAllowed: Bool { get }
}

public extension ArtFileSource {
    func file(for asset: ArtAsset) async -> URL? { await file(sha256: asset.sha256, type: asset.type) }
    /// Poster of a moving asset, or the asset itself if it is a still.
    func posterFile(for asset: ArtAsset) async -> URL? {
        if !asset.isMoving { return await file(for: asset) }
        guard let p = asset.poster else { return nil }
        return await file(sha256: p, type: .png)
    }
}
