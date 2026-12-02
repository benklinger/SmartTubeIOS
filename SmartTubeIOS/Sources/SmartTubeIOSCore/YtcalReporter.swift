import Foundation
import os

private let ytcalLog = Logger(subsystem: appSubsystem, category: "Ytcal")

// MARK: - YtcalSession
//
// Fork addition (not upstream): calendar sync with a self-hosted "ytcal" server.
//
// Measures how long one playback really ran, in wall-clock seconds, from the
// player positions that WatchtimeTracker already receives. Pure logic: the
// current time is passed in.
//
// Between two calls the played time is min(position delta, wall-clock delta):
//   - a pause or a stall makes the wall-clock delta larger, the position wins;
//   - 2x speed makes the position delta larger, the wall clock wins.
// (Slower than 1x is counted low. Accepted.)

public struct YtcalSession: Codable, Sendable, Equatable {
    /// A position delta faster than this is a seek, not playback.
    static let maxRate = 4.0

    public let session: String
    public let videoId: String
    /// Wall-clock time the first counted playback began. Nil until something played.
    public private(set) var startedAt: Date?
    /// Wall-clock time of the last call that added watch time.
    public private(set) var updatedAt: Date
    /// Cumulative wall-clock seconds played.
    public private(set) var watched: TimeInterval = 0
    public private(set) var duration: TimeInterval = 0
    public private(set) var lastWall: Date
    public private(set) var lastPosition: TimeInterval?

    public init(session: String, videoId: String, now: Date) {
        self.session = session
        self.videoId = videoId
        self.updatedAt = now
        self.lastWall = now
    }

    /// Adds the time played since the previous call. The first call only sets the
    /// baseline. Returns true when `watched` grew.
    @discardableResult
    public mutating func advance(position: TimeInterval, duration: TimeInterval, now: Date) -> Bool {
        guard now >= lastWall else { return false }  // a late, out-of-order call
        defer {
            lastWall = now
            lastPosition = position
            self.duration = duration
        }
        guard let last = lastPosition else { return false }
        let wall = now.timeIntervalSince(lastWall)
        let content = position - last
        guard content > 0, content <= wall * Self.maxRate + 5 else { return false }
        let played = min(content, wall)
        guard played > 0 else { return false }
        if startedAt == nil { startedAt = now.addingTimeInterval(-played) }
        watched += played
        updatedAt = now
        return true
    }

    /// The player jumps to `position`. The jump itself is not watch time.
    public mutating func seek(to position: TimeInterval, now: Date) {
        guard now >= lastWall else { return }
        lastPosition = position
        lastWall = now
    }
}

// MARK: - YtcalReporter
//
// Receives every position checkpoint from WatchtimeTracker and POSTs the
// cumulative watch time of each playback to the ytcal webhook.
//
// The report is idempotent (cumulative `watched` per session), so the latest
// report of each session is kept in UserDefaults until the server confirms it.
// A lost connection only delays the calendar event.
//
// Does nothing until a URL and a token are set (Settings › Calendar sync).

public actor YtcalReporter {

    public static let shared = YtcalReporter()

    public enum Keys {
        public static let url = "ytcal.url"
        public static let token = "ytcal.token"
        public static let device = "ytcal.device"
        public static let lastOK = "ytcal.lastOK"
        public static let lastError = "ytcal.lastError"
        static let pending = "ytcal.pending"
    }

    public static var defaultDevice: String {
        #if os(tvOS)
        "Apple TV"
        #elseif os(macOS) || targetEnvironment(macCatalyst)
        "Mac"
        #else
        "iPhone"
        #endif
    }

    /// Minimum spacing of reports while a video plays.
    static let interval: TimeInterval = 30
    private static let maxOpenSessions = 20
    private static let maxPending = 200

    struct Report: Codable, Equatable, Sendable {
        var session: String
        var videoId: String
        var startedAt: Double
        var updatedAt: Double
        var watched: Double
        var duration: Double
        var device: String

        enum CodingKeys: String, CodingKey {
            case session, watched, duration, device
            case videoId = "video_id"
            case startedAt = "started_at"
            case updatedAt = "updated_at"
        }
    }

    private struct Config: Sendable {
        let url: URL
        let token: String
        let device: String
    }

    private enum Outcome {
        case ok
        case refused(Int)  // the server will never accept this report
        case failed(String)  // try again later
    }

    private var sessions: [String: YtcalSession] = [:]
    private var pending: [String: Report]
    private var flushing = false

    init() {
        if let data = UserDefaults.standard.data(forKey: Keys.pending),
            let saved = try? JSONDecoder().decode([String: Report].self, from: data)
        {
            pending = saved
        } else {
            pending = [:]
        }
    }

    // MARK: - Input from WatchtimeTracker

    /// One position checkpoint. `force` = the player paused, closed or is about to
    /// seek, so the report must not wait for the interval.
    public func progress(
        session rawKey: String, videoId: String, position: TimeInterval, duration: TimeInterval,
        force: Bool, seekTo: TimeInterval? = nil, now: Date = Date()
    ) {
        guard let config = Self.config() else { return }
        guard !videoId.isEmpty, duration > 0, position >= 0, position.isFinite else { return }
        let key = rawKey.isEmpty ? videoId : rawKey

        var session = sessions[key] ?? YtcalSession(session: key, videoId: videoId, now: now)
        let isBaseline = session.lastPosition == nil
        if !isBaseline, !force, now.timeIntervalSince(session.lastWall) < Self.interval {
            return
        }
        let grew = session.advance(position: position, duration: duration, now: now)
        if let seekTo { session.seek(to: seekTo, now: now) }
        sessions[key] = session
        if sessions.count > Self.maxOpenSessions,
            let oldest = sessions.values.min(by: { $0.lastWall < $1.lastWall })
        {
            sessions[oldest.session] = nil
        }

        guard grew, session.watched >= 1, let startedAt = session.startedAt else { return }
        pending[key] = Report(
            session: key, videoId: videoId,
            startedAt: startedAt.timeIntervalSince1970,
            updatedAt: session.updatedAt.timeIntervalSince1970,
            watched: (session.watched * 10).rounded() / 10,
            duration: duration, device: config.device)
        if pending.count > Self.maxPending, let oldest = pending.values.min(by: { $0.updatedAt < $1.updatedAt }) {
            pending[oldest.session] = nil
        }
        savePending()
        startFlush()
    }

    /// Checks the URL and the token (Settings › Calendar sync › Test connection).
    public func sendTest() async {
        guard let config = Self.config() else {
            Self.setStatus(error: "Set the URL and the token first")
            return
        }
        Self.record(await Self.post(Data(#"{"test":true}"#.utf8), config))
        startFlush()
    }

    // MARK: - Sending

    private func startFlush() {
        guard !flushing, !pending.isEmpty else { return }
        flushing = true
        Task { await self.flush() }
    }

    private func flush() async {
        defer { flushing = false }
        guard let config = Self.config() else { return }
        while let next = pending.values.min(by: { $0.updatedAt < $1.updatedAt }) {
            guard let body = try? JSONEncoder().encode(next) else {
                pending[next.session] = nil
                continue
            }
            let outcome = await Self.post(body, config)
            Self.record(outcome)
            if case .failed = outcome { break }
            // Sent, or refused for good. Keep a newer report that arrived meanwhile.
            if pending[next.session] == next { pending[next.session] = nil }
            savePending()
        }
    }

    private static func post(_ body: Data, _ config: Config) async -> Outcome {
        var request = URLRequest(url: config.url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            switch code {
            case 200..<300: return .ok
            case 400, 413, 422: return .refused(code)
            case 401, 403: return .failed("The server refused the token (\(code))")
            default: return .failed("The server answered \(code)")
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private static func record(_ outcome: Outcome) {
        switch outcome {
        case .ok:
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Keys.lastOK)
            setStatus(error: "")
        case .refused(let code):
            ytcalLog.error("ytcal refused a report: \(code, privacy: .public)")
            setStatus(error: "The server refused a report (\(code))")
        case .failed(let message):
            ytcalLog.notice("ytcal send failed: \(message, privacy: .public)")
            setStatus(error: message)
        }
    }

    private static func setStatus(error: String) {
        UserDefaults.standard.set(error, forKey: Keys.lastError)
    }

    private func savePending() {
        if let data = try? JSONEncoder().encode(pending) {
            UserDefaults.standard.set(data, forKey: Keys.pending)
        }
    }

    private static func config() -> Config? {
        let defaults = UserDefaults.standard
        let token = (defaults.string(forKey: Keys.token) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let text = (defaults.string(forKey: Keys.url) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, let url = URL(string: text), let scheme = url.scheme?.lowercased(),
            scheme == "https" || scheme == "http", url.host != nil
        else { return nil }
        let device = (defaults.string(forKey: Keys.device) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return Config(url: url, token: token, device: device.isEmpty ? defaultDevice : device)
    }
}
