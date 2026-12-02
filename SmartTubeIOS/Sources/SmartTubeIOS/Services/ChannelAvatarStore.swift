import Foundation
import SmartTubeIOSCore

// MARK: - ChannelAvatarStore
//
// Fork addition (not upstream): the channel picture on a video card.
//
// The feeds give a channel ID for each video, but no channel picture. This store
// gets the picture URL with `InnerTubeAPI.fetchChannelThumbnailURL` the first time
// a card of that channel shows, and keeps it (memory + UserDefaults), so each
// channel costs one request only.

@MainActor
final class ChannelAvatarStore {
    static let shared = ChannelAvatarStore()

    private static let defaultsKey = "fork.channelAvatars"
    private static let maxEntries = 2000
    private static let maxConcurrent = 4
    /// A channel that gave no picture is not asked again for this long.
    private static let retryAfter: TimeInterval = 600

    private var urls: [String: String]
    private var failedAt: [String: Date] = [:]
    private var inFlight: [String: Task<URL?, Never>] = [:]
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    private init() {
        urls = UserDefaults.standard.dictionary(forKey: Self.defaultsKey) as? [String: String] ?? [:]
    }

    /// The picture URL if it is known already. Does not start a request.
    func cached(_ channelId: String) -> URL? {
        urls[channelId].flatMap { URL(string: $0) }
    }

    /// The picture URL of the channel. Starts one request if it is not known.
    func url(for channelId: String, api: InnerTubeAPI) async -> URL? {
        if let known = cached(channelId) { return known }
        if let failed = failedAt[channelId], Date().timeIntervalSince(failed) < Self.retryAfter { return nil }
        if let task = inFlight[channelId] { return await task.value }

        // Not tied to the card that asked: a card that scrolls away must not stop the request.
        let task = Task { () -> URL? in
            await self.acquire()
            defer { self.release() }
            return try? await api.fetchChannelThumbnailURL(channelId: channelId)
        }
        inFlight[channelId] = task
        let url = await task.value
        inFlight[channelId] = nil
        if let url {
            if urls.count >= Self.maxEntries { urls.removeAll() }
            urls[channelId] = url.absoluteString
            UserDefaults.standard.set(urls, forKey: Self.defaultsKey)
        } else {
            failedAt[channelId] = Date()
        }
        return url
    }

    // MARK: - Limit of parallel requests

    private func acquire() async {
        if running < Self.maxConcurrent {
            running += 1
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func release() {
        if waiters.isEmpty {
            running -= 1
        } else {
            waiters.removeFirst().resume()
        }
    }
}
