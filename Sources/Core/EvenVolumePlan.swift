import Foundation

// Batch 8 (B5): picks the even-volume levels for one song. Pure maths; EqualizerModel calls it.
enum EvenVolumePlan {
    // db: this song's gain in dB (0 when the option is off or the song is not measured).
    // fromDB: only for a blend item (it carries on from the song before): that song's gain in dB, so the
    // level can glide from one to the other. nil otherwise, and always nil when the option is off.
    // Examples: (off, -20, -10, true) -> (0, nil); (on, -20, -10, true) -> (6, -4);
    //   (on, -20, -10, false) -> (6, nil); (on, nil, -10, true) -> (0, -4); (on, -20, nil, true) -> (6, 0).
    static func levels(optionOn: Bool, lufs: Double?, previousLufs: Double?,
                       continuesPrevious: Bool) -> (db: Double, fromDB: Double?) {
        guard optionOn else { return (0, nil) }
        let db = EvenVolume.gainDB(lufs: lufs)
        return (db, continuesPrevious ? EvenVolume.gainDB(lufs: previousLufs) : nil)
    }
}
