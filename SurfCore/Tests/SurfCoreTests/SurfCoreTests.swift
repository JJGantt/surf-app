import Foundation
import Testing
@testable import SurfCore

/// The feed as the hub sends it, saved whole.
private func feed() throws -> Data { try Data(contentsOf: #require(Bundle.module.url(forResource: "live", withExtension: "json"))) }

private func hour(_ h: Int, rank: Int? = 1, ft: Double = 2) -> String {
    ##"{"h":\##(h),"rating":"r\##(rank ?? -1)","rating_rank":\##(rank.map(String.init) ?? "null"),"color":"#00000\##(h % 10)","ft_exact":\##(ft),"wind_kts":5}"##
}
private func live(days: Int = 3, now: Double = 12.5, hours: [String] = (6..<18).map { hour($0, ft: Double($0)) }) throws -> Live {
    let d = (0..<days).map { #"{"date":"2026-12-\#(20 + $0)","today":\#($0 == 0),"hours":[\#(hours.joined(separator: ","))]}"# }
    return try Hub.decode(Data(#"{"now_hour":\#(now),"days":[\#(d.joined(separator: ","))]}"#.utf8), status: 200)
}

@Suite struct Decoding {
    @Test func theHubsFeedIsReadWhole() throws {
        let l = try Hub.decode(feed(), status: 200)
        #expect(l.days.count == 10 && l.days[0].today && l.days.allSatisfy { $0.hours.count == 12 })
        #expect(l.wind?.kts != nil && l.sea?.wvht_ft != nil && l.now_hour != nil)
        #expect(l.weather?.cols.count == 7)
    }

    @Test func aRefusalAndAnUnreadableFeedAreToldApart() {
        #expect(throws: FeedError.status(502)) { try Hub.decode(Data(), status: 502) }
        #expect(throws: FeedError.unreadable(.init(type: "corrupted", path: []))) { try Hub.decode(Data("<html>".utf8), status: 200) }
    }

    @Test func aFeedWithNoDaysIsAFailure() {
        #expect(throws: FeedError.empty) { try live(days: 0) }
    }

    @Test func bestIsTheHighestRatedHourEarliestFirst() throws {
        let day = try live(hours: [hour(6, rank: 2), hour(7, rank: nil), hour(8, rank: 4), hour(9, rank: 4), hour(10, rank: 3)]).days[0]
        #expect(day.best?.h == 8)
    }

    @Test func rainIsReadByColumnAndHoleByHole() throws {
        let w = try JSONDecoder().decode(Live.Weather.self, from: Data(
            ##"{"cols":["a","b"],"pop":".01z\##(String(repeating: "2", count: 20))1","colors":["#0","#1","#2"]}"##.utf8))
        #expect(w.levels(column: 0) == [nil, 0, 1, nil] + Array(repeating: 2, count: 20))
        // A column the string ends inside, and one past it.
        #expect(w.levels(column: 1) == [1] + Array(repeating: nil, count: 23))
        #expect(w.levels(column: 5) == Array(repeating: nil, count: 24))
        #expect(w.percent(2) == 100 && w.percent(1) == 50)
    }

    @Test func datesAreNamed() {
        #expect(FeedDate.isSunday("2026-12-27") && !FeedDate.isSunday("2026-12-28") && !FeedDate.isSunday("x"))
        #expect(FeedDate.weekday("2026-12-27").hasSuffix("12/27"))
        #expect(FeedDate.weekday("x") == "x")
    }
}

/// Reads that answer when the test says so.
private actor Reads {
    private var waiting: [CheckedContinuation<Live, Error>] = []
    private(set) var asked = 0
    func next() async throws -> Live {
        asked += 1
        return try await withCheckedThrowingContinuation { waiting.append($0) }
    }
    func until(_ n: Int) async { while asked < n { await Task.yield() } }
    func answer(_ i: Int, _ r: Result<Live, Error>) { waiting[i].resume(with: r) }
}

/// Every control, with a network that never answers: what is on screen changes inside the press itself.
@MainActor @Suite struct Presses {
    private func shown(days: Int = 10) async throws -> Glance {
        let first = try live(days: days), once = Once()
        let g = Glance { if await once.first() { return first }; try await Task.sleep(for: .seconds(3600)); throw CancellationError() }
        g.today()
        await g.settled()
        return g
    }
    private actor Once { var n = 0; func first() -> Bool { n += 1; return n == 1 } }

    private func instant(_ press: () -> Void) { #expect(ContinuousClock().measure(press) < .milliseconds(100)) }

    @Test func aTapShowsItIsReadingAndGoesToToday() async throws {
        let g = try await shown()
        g.crown = 12; g.swiped(width: -60, height: 0)
        #expect(g.day == 3 && g.reading == .idle)
        instant { g.today() }
        #expect(g.day == 0 && g.reading == .loading && g.live != nil)
        #expect(g.pane == 2, "the pane stays where it was put")
        for _ in 0..<5 { instant { g.today() } }
        #expect(g.reading == .loading)
    }

    @Test func swipesMoveOnePaneAndStopAtTheEnds() async throws {
        let g = try await shown()
        for want in [2, 2] { instant { g.swiped(width: -40, height: 5) }; #expect(g.pane == want) }
        for want in [1, 0, 0] { instant { g.swiped(width: 40, height: 5) }; #expect(g.pane == want) }
        g.swiped(width: -40, height: 50); g.swiped(width: -20, height: 0)
        #expect(g.pane == 0, "not a swipe")
    }

    @Test func theCrownTurnsDaysAndNeverPastTheFeed() async throws {
        let g = try await shown(days: 3)
        for (crown, day) in [(1.0, 0), (2.0, 1), (4.0, 1), (6.0, 2), (99.0, 2), (-5.0, 0)] {
            instant { g.crown = crown }
            #expect(g.day == day)
        }
        #expect(g.crownEnd == 8)
        #expect(Glance { throw CancellationError() }.day == 0, "before anything is read")
    }
}

@MainActor @Suite struct Refreshing {
    @Test func theNewestReadWinsHoweverTheyLand() async throws {
        let r = Reads(), g = Glance { try await r.next() }
        g.today(); await r.until(1)
        g.today(); await r.until(2)
        await r.answer(1, .success(try live(now: 14)))
        await g.settled()
        await r.answer(0, .success(try live(now: 9)))
        for _ in 0..<50 { await Task.yield() }
        #expect(g.live?.now_hour == 14 && g.reading == .idle)
    }

    @Test func anOldFailureDoesNotCoverANewReading() async throws {
        let r = Reads(), g = Glance { try await r.next() }
        g.today(); await r.until(1)
        g.today(); await r.until(2)
        await r.answer(0, .failure(URLError(.timedOut)))
        for _ in 0..<50 { await Task.yield() }
        #expect(g.reading == .loading)
        await r.answer(1, .success(try live()))
        await g.settled()
        #expect(g.reading == .idle)
    }

    @Test func aFailureKeepsTheOldReadingsAndSaysSo() async throws {
        let r = Reads(), g = Glance { try await r.next() }
        g.today(); await r.until(1); await r.answer(0, .success(try live())); await g.settled()
        g.today(); await r.until(2); await r.answer(1, .failure(URLError(.timedOut))); await g.settled()
        #expect(g.reading == .failed && g.live != nil)
    }

    @Test func aFeedWithNoDaysKeepsTheOldReadingsAndIsReported() async throws {
        let hub = FakeHub(204), r = Reads()
        let log = FailureLog(place: "watch", file: URL.temporaryDirectory.appending(path: "surf-\(UUID().uuidString)/log.json")) { await hub.take($0) }
        let g = Glance(log: log) { try await r.next() }
        g.today(); await r.until(1); await r.answer(0, .success(try live(now: 9))); await g.settled()
        g.today(); await r.until(2); await r.answer(1, Result { try live(days: 0) }); await g.settled()
        #expect(g.reading == .failed && g.live?.now_hour == 9 && g.days.count == 3)
        #expect(await hub.got.flatMap { $0 }.map(\.ev) == ["feed-failed"])
    }

    @Test func aFirstFeedWithNoDaysEndsTheSpinner() async throws {
        let g = Glance { try live(days: 0) }
        g.today(); await g.settled()
        #expect(g.reading == .failed && g.live == nil)
    }

    @Test func aDayPickedDuringAReadIsKept() async throws {
        let r = Reads(), g = Glance { try await r.next() }
        g.today(); await r.until(1); await r.answer(0, .success(try live())); await g.settled()
        g.today(); await r.until(2)
        g.crown = 8
        await r.answer(1, .success(try live(now: 13)))
        await g.settled()
        #expect(g.day == 2 && g.live?.now_hour == 13)
    }
}

@Suite struct Face {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func oneReadCoversTheRestOfTheDay() throws {
        let t = FaceTimeline.make(live: try live(now: 12.5), kept: [], now: now)
        #expect(t.readings.map(\.ft) == [12, 13, 14, 15, 16, 17, nil])
        #expect(t.readings[1].date == now + 1800 && t.readings[2].date == now + 5400)
        #expect(t.next == now + 3600)
    }

    @Test func beforeSixAndAfterSixItShowsTheNearestHour() throws {
        let early = FaceTimeline.make(live: try live(now: 4.5), kept: [], now: now)
        #expect(early.readings.map(\.ft) == [6, 7, 8, 9, 10, nil], "six hours of it")
        #expect(early.readings[1].date == now + 2.5 * 3600)
        #expect(FaceTimeline.make(live: try live(now: 21), kept: [], now: now).readings.map(\.ft) == [17, nil])
    }

    @Test func aFailedReadKeepsShowingTheRightHourUntilTheReadIsTooOld() throws {
        let kept = FaceTimeline.make(live: try live(now: 12.5), kept: [], now: now).readings
        let later = FaceTimeline.make(live: nil, kept: kept, now: now + 2 * 3600)
        #expect(later.readings.first?.ft == 14 && later.readings.last?.ft == nil)
        #expect(later.next == now + 2 * 3600 + 1800, "sooner than after a good read")
        let old = FaceTimeline.make(live: nil, kept: kept, now: now + 7 * 3600)
        #expect(old.readings.map(\.ft) == [nil])
    }

    @Test func nothingReadAndNothingKeptIsEmpty() throws {
        for l in [nil, try live(hours: [])] {
            #expect(FaceTimeline.make(live: l, kept: [], now: now).readings == [FaceReading(date: now)])
        }
    }

    @Test func whatIsKeptSurvivesTheDisk() throws {
        let kept = FaceTimeline.make(live: try live(), kept: [], now: now).readings
        #expect(try JSONDecoder().decode([FaceReading].self, from: JSONEncoder().encode(kept)) == kept)
    }
}

/// A hub that answers as told, keeping what it was sent.
private actor FakeHub {
    var status: Int?
    private(set) var got: [[FailureLog.Line]] = []
    init(_ status: Int?) { self.status = status }
    func set(_ s: Int?) { status = s }
    func take(_ body: Data) -> Int? {
        got.append((try? JSONDecoder().decode([String: [FailureLog.Line]].self, from: body))?["lines"] ?? [])
        return status
    }
}

@Suite struct Failures {
    private let file = URL.temporaryDirectory.appending(path: "surf-\(UUID().uuidString)/log.json")
    private func log(_ hub: FakeHub) -> FailureLog { FailureLog(place: "watch", build: 7, file: file) { await hub.take($0) } }

    @Test func aFailureWaitsOnDiskForTheHubAndLeavesOnce() async {
        let hub = FakeHub(nil)
        await log(hub).failed(reading: URLError(.timedOut))
        // The app was killed; the next launch has a connection.
        await hub.set(204)
        let again = log(hub)
        await again.flush(); await again.flush()
        let got = await hub.got
        #expect(got.count == 2 && got[0] == got[1])
        #expect(got[1].first?.ev == "feed-failed" && got[1].first?.code == -1001 && got[1].first?.level == "error" && got[1].first?.build == 7)
        await log(hub).flush()
        #expect(await hub.got.count == 2)
    }

    @Test func eachKindOfFailureIsNamed() async {
        let hub = FakeHub(204), l = log(hub)
        await l.failed(reading: FeedError.unreadable(.init(type: "Double", path: ["days", "0"])))
        await l.failed(reading: FeedError.status(404))
        await l.failed(reading: URLError(.notConnectedToInternet))
        await l.failed(reading: FeedError.empty)
        let got = await hub.got.flatMap { $0 }
        #expect(got.map(\.ev) == ["feed-unreadable", "feed-failed", "feed-failed", "feed-failed"])
        #expect(got[1].status == 404 && got[2].level == "warn")
        #expect(got[3].status == 200 && got[3].level == "error")
        #expect(got[0].diagnostic?.decode?.path == ["days", "0"])
        #expect(got[2].diagnostic?.errors?.first == .init(domain: NSURLErrorDomain, code: -1009))
        #expect(got[1].diagnostic?.at?.hasPrefix("SurfCoreTests/SurfCoreTests.swift:") == true)
    }

    @Test func aCrashGoesAloneAndIsNeverFoldedIntoAnother() async throws {
        let hub = FakeHub(nil), l = log(hub)
        await l.add("feed-failed", code: 1)
        let crash = try JSONDecoder().decode(CrashReport.self, from: Data(#"{"kind":"crash","signal":5,"steps":[[1,"today"]]}"#.utf8))
        await l.add(crash); await l.add(crash)
        await l.add("feed-failed", code: 1)
        await hub.set(204)
        await l.flush()
        let sent = await hub.got.suffix(4)
        #expect(sent.map { $0.map(\.ev) } == [["feed-failed"], ["app-crashed"], ["app-crashed"], ["feed-failed"]])
        #expect(sent.dropFirst().first?.first?.diagnostic == crash)
    }

    @Test func theSameFailureAgainIsOneLineAndTheRestAreBounded() async {
        let hub = FakeHub(nil), l = log(hub)
        for _ in 0..<500 { await l.add("feed-failed", code: 1) }
        #expect(await hub.got.last?.map(\.times) == [500])
        for i in 0..<500 { await l.add("feed-failed", code: i % 2) }
        await hub.set(204)
        await l.flush()
        #expect(await hub.got.suffix(3).flatMap { $0 }.count == FailureLog.cap)
    }

    @Test(arguments: [(400, 0), (413, 0), (404, 1), (500, 1)])
    func onlyAnAnswerThatCannotChangeDropsALine(status: Int, left: Int) async {
        let hub = FakeHub(status), l = log(hub)
        await l.add("page-failed")
        await hub.set(204)
        await l.flush()
        #expect(await hub.got.count == 1 + left)
    }

    @Test func aBuildIsSentAsAWholeNumber() {
        #expect(FailureLog.buildNumber("20261227.1230") == 202612271230)
        #expect(FailureLog.buildNumber("1") == 1 && FailureLog.buildNumber(nil) == nil)
    }

    @Test func aFileThatCannotBeReadIsStartedAfresh() async throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("nope".utf8).write(to: file)
        let hub = FakeHub(204)
        await log(hub).add("page-failed")
        #expect(await hub.got.flatMap { $0 }.count == 1)
    }
}

@MainActor @Suite struct Page {
    private actor Waits { var asked: [Duration] = []; func add(_ d: Duration) { asked.append(d) } }

    @Test func aPageThatFailsIsTriedAgainUntilItIsUp() async {
        let waits = Waits()
        let p = PageLoader { await waits.add($0) }
        var loads = 0
        p.load = { loads += 1 }
        p.start()
        for n in 1...3 {
            p.failed(URLError(.timedOut))
            #expect(p.state == .failed)
            while loads < n + 1 { await Task.yield() }
            #expect(p.state == .loading)
        }
        #expect(await waits.asked == [.seconds(5), .seconds(10), .seconds(20)])
        p.finished()
        #expect(p.state == .shown)
        p.retryNow()
        #expect(loads == 4, "a page that is up is left alone")
        #expect(PageLoader.delay(1) == .seconds(5) && PageLoader.delay(50) == .seconds(300))
    }

    @Test func comingBackTriesAtOnceAndTheOldRetryIsGone() async {
        let p = PageLoader { _ in try await Task.sleep(for: .milliseconds(30)) }
        var loads = 0
        p.load = { loads += 1 }
        p.start(); p.failed(status: 404); p.retryNow()
        #expect(loads == 2 && p.state == .loading)
        p.finished()
        try? await Task.sleep(for: .milliseconds(80))
        #expect(loads == 2 && p.state == .shown)
    }

    @Test func aPageWhoseProcessEndedIsLoadedAgain() {
        let p = PageLoader()
        var loads = 0
        p.load = { loads += 1 }
        p.start(); p.finished(); p.ended()
        #expect(loads == 2 && p.state == .loading)
    }

    @Test func aPageThatEndsBeforeItIsUpWaitsLongerEachTime() async {
        let waits = Waits()
        let p = PageLoader { await waits.add($0) }
        var loads = 0
        p.load = { loads += 1 }
        p.start()
        for n in 1...3 {
            p.ended()
            #expect(p.state == .failed && loads == n, "not at once")
            while loads < n + 1 { await Task.yield() }
        }
        #expect(await waits.asked == [.seconds(5), .seconds(10), .seconds(20)])
    }

    @Test func aPageThatEndsJustAfterLoadingDoesNotLoop() async {
        let waits = Waits()
        var clock = ContinuousClock.now
        let p = PageLoader(wait: { await waits.add($0) }, now: { clock })
        var loads = 0
        p.load = { loads += 1 }
        p.start(); p.finished(); p.ended()
        #expect(loads == 2, "the first time, at once")
        for n in 2...4 {
            p.finished()
            clock += .seconds(1)
            p.ended()
            #expect(p.state == .failed && loads == n, "not at once")
            while loads < n + 1 { await Task.yield() }
        }
        #expect(await waits.asked == [.seconds(10), .seconds(20), .seconds(40)])
        // It stays up, so the next end is a new one.
        p.finished()
        clock += PageLoader.steady
        p.ended()
        #expect(loads == 6 && p.state == .loading)
    }

    @Test func comingBackTriesAPageThatEndedAtOnce() {
        let p = PageLoader { _ in try await Task.sleep(for: .seconds(3600)) }
        var loads = 0
        p.load = { loads += 1 }
        p.start(); p.ended(); p.retryNow()
        #expect(loads == 2 && p.state == .loading)
    }
}
