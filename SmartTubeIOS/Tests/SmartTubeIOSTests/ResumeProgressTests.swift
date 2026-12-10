import Testing

@testable import SmartTubeIOSCore

@Suite("ResumeProgress (fork)")
struct ResumeProgressTests {
    @Test("Card bar shows the further of the app's and YouTube's progress")
    func displayFractionTakesFurther() {
        #expect(ResumeProgress.displayFraction(local: 0.3, remote: 1.0) == 1.0)
        #expect(ResumeProgress.displayFraction(local: 0.8, remote: 0.3) == 0.8)
        #expect(ResumeProgress.displayFraction(local: nil, remote: 0.4) == 0.4)
        #expect(ResumeProgress.displayFraction(local: 0.4, remote: nil) == 0.4)
        #expect(ResumeProgress.displayFraction(local: nil, remote: nil) == nil)
    }

    @Test("Started in the app, finished on the TV: starts from the beginning")
    func finishedElsewhereStartsAtZero() {
        let start = ResumeProgress.startPosition(
            localPosition: 120, localFraction: 0.3, remoteFraction: 1.0, remoteStart: 0)
        #expect(start == 0)
    }

    @Test("Continued further on the TV: starts at YouTube's point")
    func furtherElsewhereUsesRemote() {
        let start = ResumeProgress.startPosition(
            localPosition: 120, localFraction: 0.3, remoteFraction: 0.6, remoteStart: 240)
        #expect(start == 240)
    }

    @Test("App is further along: starts at the app's own point")
    func appFurtherUsesLocal() {
        let start = ResumeProgress.startPosition(
            localPosition: 320, localFraction: 0.8, remoteFraction: 0.3, remoteStart: 120)
        #expect(start == 320)
    }

    @Test("No app state: starts at YouTube's point")
    func noLocalUsesRemote() {
        let start = ResumeProgress.startPosition(
            localPosition: nil, localFraction: nil, remoteFraction: 0.5, remoteStart: 200)
        #expect(start == 200)
    }
}
