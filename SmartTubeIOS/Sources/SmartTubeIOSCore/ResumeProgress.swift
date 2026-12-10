import Foundation

// MARK: - ResumeProgress (fork)
//
// The app saves its own position for each video (`VideoStateStore`). YouTube also keeps
// a position for the account (the red bar under a thumbnail), which other devices set.
// Upstream always used the app's own position first, so a video started in the app and
// finished on a TV still showed, and resumed at, the app's old position.
// Fork rule: the position that is further along wins.

public enum ResumeProgress {
    /// YouTube's progress at or above this fraction means "finished" (same cut-off as
    /// `VideoStateStore` and `TOSPlayerViewModel.resumeTime`).
    public static let finishedFraction = 0.95

    /// The bar under a thumbnail: the further of the app's and YouTube's progress.
    public static func displayFraction(local: Double?, remote: Double?) -> Double? {
        guard let local else { return remote }
        guard let remote else { return local }
        return max(local, remote)
    }

    /// Where playback starts, in seconds.
    /// - localPosition / localFraction: the app's own saved state, if any.
    /// - remoteFraction: YouTube's progress for the account, if any.
    /// - remoteStart: the start time made from YouTube's progress (0 when none).
    /// When YouTube is further along, the video was continued on another device: start
    /// from YouTube's point, or from the beginning when it was finished there.
    public static func startPosition(
        localPosition: Double?, localFraction: Double?, remoteFraction: Double?, remoteStart: Double
    ) -> Double {
        if let remoteFraction, remoteFraction > (localFraction ?? 0) {
            return remoteFraction >= finishedFraction ? 0 : remoteStart
        }
        if let localPosition, localPosition > 1 { return localPosition }
        return remoteStart
    }
}
