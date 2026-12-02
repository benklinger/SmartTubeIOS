import Foundation
import SmartTubeIOSCore
import os

private let avatarLog = Logger(subsystem: "com.benklinger.smarttube", category: "ChannelAvatar")

// MARK: - ChannelAvatarStore
//
// Fork addition (not upstream): the channel picture on a video card.
//
// No feed gives the channel picture of a video. This store gets it the first
// time a card of that channel shows, and keeps it (memory + UserDefaults), so
// each channel costs one request only.
//
// Two ways to get it:
//   1. The video has a channel ID (signed-out feeds, search, subscriptions):
//      `InnerTubeAPI.fetchChannelThumbnailURL`.
//   2. The video has no channel ID (the signed-in Home feed of the TV client has
//      none anywhere in its data): `InnerTubeAPI.fetchVideoOwner` asks for the
//      owner of the video. The result is kept for the channel name, so the next
//      video of that channel costs nothing.

@MainActor
final class ChannelAvatarStore {
    static let shared = ChannelAvatarStore()

    /// What the store knows about the channel of a video.
    struct Entry: Sendable {
        var url: URL?
        /// The `UC…` ID, when the feed did not give one.
        var channelId: String?
    }

    private static let urlsKey = "fork.channelAvatars"
    private static let idsKey = "fork.channelIds"
    private static let maxEntries = 2000
    private static let maxConcurrent = 4
    /// A channel that gave no picture is not asked again for this long.
    private static let retryAfter: TimeInterval = 600

    private var urls: [String: String]
    private var ids: [String: String]
    private var failedAt: [String: Date] = [:]
    private var inFlight: [String: Task<Entry, Never>] = [:]
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    private init() {
        urls = UserDefaults.standard.dictionary(forKey: Self.urlsKey) as? [String: String] ?? [:]
        ids = UserDefaults.standard.dictionary(forKey: Self.idsKey) as? [String: String] ?? [:]
    }

    /// The key of the channel of a video: the channel ID if the feed gave one,
    /// else the channel name, else the video itself.
    private static func key(for video: Video) -> String {
        if let id = video.channelId, !id.isEmpty { return id }
        let name = video.channelTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "video:" + video.id : "name:" + name
    }

    /// What is known already. Does not start a request.
    func cached(for video: Video) -> Entry {
        let key = Self.key(for: video)
        return Entry(url: urls[key].flatMap { URL(string: $0) }, channelId: ids[key])
    }

    /// The picture (and the channel ID, if the feed gave none) of the channel of
    /// a video. Starts one request if it is not known.
    func entry(for video: Video, api: InnerTubeAPI) async -> Entry {
        let key = Self.key(for: video)
        let known = cached(for: video)
        if known.url != nil { return known }
        if let failed = failedAt[key], Date().timeIntervalSince(failed) < Self.retryAfter { return known }
        if let task = inFlight[key] { return await task.value }

        let channelId = video.channelId.flatMap { $0.isEmpty ? nil : $0 }
        let videoId = video.id
        // Not tied to the card that asked: a card that scrolls away must not stop the request.
        let task = Task { () -> Entry in
            await self.acquire()
            defer { self.release() }
            return await Self.fetch(channelId: channelId, videoId: videoId, api: api)
        }
        inFlight[key] = task
        let entry = await task.value
        inFlight[key] = nil

        if let url = entry.url {
            if urls.count >= Self.maxEntries {
                urls.removeAll()
                ids.removeAll()
            }
            urls[key] = url.absoluteString
            if let id = entry.channelId {
                ids[key] = id
                urls[id] = url.absoluteString  // the same channel from a feed that gives the ID
            }
            UserDefaults.standard.set(urls, forKey: Self.urlsKey)
            UserDefaults.standard.set(ids, forKey: Self.idsKey)
        } else {
            failedAt[key] = Date()
        }
        return entry
    }

    private nonisolated static func fetch(channelId: String?, videoId: String, api: InnerTubeAPI) async -> Entry {
        if let channelId {
            do {
                if let url = try await api.fetchChannelThumbnailURL(channelId: channelId) {
                    return Entry(url: url, channelId: nil)
                }
                avatarLog.notice("no picture in the channel answer for \(channelId, privacy: .public)")
            } catch {
                avatarLog.error(
                    "channel request failed for \(channelId, privacy: .public): \(String(describing: error), privacy: .public)"
                )
            }
        }
        // No channel ID, or the channel request gave nothing: ask for the owner of the video.
        do {
            let owner = try await api.fetchVideoOwner(videoId: videoId)
            if owner.thumbnailURL == nil {
                avatarLog.notice("no owner picture in the answer for video \(videoId, privacy: .public)")
            }
            return Entry(url: owner.thumbnailURL, channelId: owner.channelId)
        } catch {
            avatarLog.error(
                "owner request failed for video \(videoId, privacy: .public): \(String(describing: error), privacy: .public)"
            )
            return Entry(url: nil, channelId: nil)
        }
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
