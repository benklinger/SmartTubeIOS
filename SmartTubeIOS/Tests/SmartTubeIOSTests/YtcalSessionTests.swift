import Foundation
import Testing

@testable import SmartTubeIOSCore

// Fork addition (not upstream): wall-clock watch time for the calendar sync.

@Suite("YtcalSession")
struct YtcalSessionTests {
    private let t0 = Date(timeIntervalSince1970: 1_764_700_000)
    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    private func session(_ steps: [(position: TimeInterval, at: TimeInterval)]) -> YtcalSession {
        var s = YtcalSession(session: "a", videoId: "v", now: at(0))
        for step in steps { s.advance(position: step.position, duration: 600, now: at(step.at)) }
        return s
    }

    @Test func playFromTheStartCountsEverySecond() {
        let s = session([(0.2, 0), (30.2, 30), (60.2, 60)])
        #expect(abs(s.watched - 60) < 0.001)
        #expect(s.startedAt == at(0))
    }

    @Test func resumedPositionIsNotWatchTime() {
        let s = session([(100, 5), (130, 35)])
        #expect(abs(s.watched - 30) < 0.001)
        #expect(s.startedAt == at(5))
    }

    @Test func pauseIsNotWatchTime() {
        let s = session([(0, 0), (20, 20), (20.2, 620), (50.2, 650)])
        #expect(abs(s.watched - 50.2) < 0.001)
    }

    @Test func doubleSpeedCountsWallClockTime() {
        let s = session([(0, 0), (60, 30)])
        #expect(abs(s.watched - 30) < 0.001)
    }

    @Test func signalledSeekKeepsTheTimeAroundIt() {
        var s = session([(0, 0), (10, 10)])
        s.seek(to: 300, now: at(10))
        s.advance(position: 330, duration: 600, now: at(40))
        #expect(abs(s.watched - 40) < 0.001)
        s.advance(position: 340, duration: 600, now: at(50))
        s.seek(to: 5, now: at(50))
        s.advance(position: 35, duration: 600, now: at(80))
        #expect(abs(s.watched - 80) < 0.001)
    }

    @Test func unsignalledSeekDropsOnlyThatWindow() {
        let s = session([(0, 0), (30, 30), (400, 60), (430, 90)])
        #expect(abs(s.watched - 60) < 0.001)
    }

    @Test func lateCallIsIgnored() {
        let s = session([(0, 0), (30, 30), (10, 10), (60, 60)])
        #expect(abs(s.watched - 60) < 0.001)
    }

    @Test func reportUsesTheWebhookFieldNames() throws {
        let report = YtcalReporter.Report(
            session: "a", videoId: "dQw4w9WgXcQ", startedAt: 1, updatedAt: 2, watched: 3, duration: 4, device: "iPhone")
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = String(decoding: try encoder.encode(report), as: UTF8.self)
        #expect(
            json
                == #"{"device":"iPhone","duration":4,"session":"a","started_at":1,"updated_at":2,"video_id":"dQw4w9WgXcQ","watched":3}"#
        )
    }
}
