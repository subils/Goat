import XCTest
@testable import HerdrKit

final class RecentWorkTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private var window: TimeInterval { RecentWork<ClaudeTask>.window }

    private func task(_ id: String, _ status: ClaudeTask.Status, modified: Date? = nil) -> ClaudeTask {
        ClaudeTask(id: id, subject: "Task \(id)", status: status, modified: modified)
    }

    private func list(_ tasks: [ClaudeTask]) -> ClaudeTaskList { ClaudeTaskList(tasks: tasks, source: .taskFolder) }

    func testWindowIsFiveMinutes() {
        XCTAssertEqual(window, 300)
    }

    func testOpenTasksFirstInProgressThenPendingInOrder() {
        let tasks = list([task("1", .pending), task("2", .completed), task("3", .inProgress), task("4", .pending), task("5", .inProgress)])
        var times = FinishTimes()
        times.observe(RecentWork<ClaudeTask>.items(tasks), now: start)
        let work = RecentWork(tasks, times: times, now: start)
        XCTAssertEqual(work.open.map(\.id), ["3", "5", "1", "4"])
    }

    func testDoneWhileWatchedIsRecentNewestFirstThenFolds() {
        var tasks = list([task("1", .inProgress), task("2", .pending), task("3", .pending)])
        var times = FinishTimes()
        times.observe(RecentWork<ClaudeTask>.items(tasks), now: start)
        // 1 finishes, then 2 a minute later; no file dates (transcript replay).
        tasks.tasks[0].status = .completed
        tasks.tasks[1].status = .inProgress
        times.observe(RecentWork<ClaudeTask>.items(tasks), now: start.addingTimeInterval(10))
        tasks.tasks[1].status = .completed
        times.observe(RecentWork<ClaudeTask>.items(tasks), now: start.addingTimeInterval(70))

        var work = RecentWork(tasks, times: times, now: start.addingTimeInterval(80))
        XCTAssertEqual(work.open.map(\.id), ["3"])
        XCTAssertEqual(work.recent.map(\.id), ["2", "1"])
        XCTAssertEqual(work.older, [])
        // The next change is 1 crossing five minutes, not a tick.
        XCTAssertEqual(work.nextChange, start.addingTimeInterval(10 + window))

        // Just before and at the mark.
        work = RecentWork(tasks, times: times, now: start.addingTimeInterval(10 + window - 0.001))
        XCTAssertEqual(work.recent.map(\.id), ["2", "1"])
        work = RecentWork(tasks, times: times, now: start.addingTimeInterval(10 + window))
        XCTAssertEqual(work.recent.map(\.id), ["2"])
        XCTAssertEqual(work.older.map(\.id), ["1"])
        XCTAssertEqual(work.nextChange, start.addingTimeInterval(70 + window))

        work = RecentWork(tasks, times: times, now: start.addingTimeInterval(70 + window))
        XCTAssertEqual(work.recent, [])
        XCTAssertEqual(work.older.map(\.id), ["2", "1"])
        XCTAssertNil(work.nextChange)
        XCTAssertEqual(work.shown.map(\.id), ["3"])
    }

    func testFirstSeenTimeSticksAcrossLaterReads() {
        var tasks = list([task("1", .inProgress)])
        var times = FinishTimes()
        times.observe(RecentWork<ClaudeTask>.items(tasks), now: start)
        tasks.tasks[0].status = .completed
        times.observe(RecentWork<ClaudeTask>.items(tasks), now: start.addingTimeInterval(5))
        // A later edit of the file (its subject) moves its date; the time doesn't move.
        tasks.tasks[0].modified = start.addingTimeInterval(200)
        times.observe(RecentWork<ClaudeTask>.items(tasks), now: start.addingTimeInterval(200))
        XCTAssertEqual(times.finished("1"), start.addingTimeInterval(5))
    }

    func testFileDateWhenFirstSeenDone() {
        // The app opens: one task finished two minutes ago, one an hour ago (file dates).
        let now = start
        let tasks = list([
            task("1", .completed, modified: now.addingTimeInterval(-3_600)),
            task("2", .completed, modified: now.addingTimeInterval(-120)),
            task("3", .pending),
        ])
        var times = FinishTimes()
        times.observe(RecentWork<ClaudeTask>.items(tasks), now: now)
        let work = RecentWork(tasks, times: times, now: now)
        XCTAssertEqual(work.recent.map(\.id), ["2"])
        XCTAssertEqual(work.older.map(\.id), ["1"])
        XCTAssertEqual(work.nextChange, now.addingTimeInterval(-120 + window))
    }

    func testFileDateBeatsWhenSeen() {
        // Done while another session was on screen: the file says when, not the moment seen.
        var tasks = list([task("1", .inProgress)])
        var times = FinishTimes()
        times.observe(RecentWork<ClaudeTask>.items(tasks), now: start)
        tasks.tasks[0].status = .completed
        tasks.tasks[0].modified = start.addingTimeInterval(30)
        times.observe(RecentWork<ClaudeTask>.items(tasks), now: start.addingTimeInterval(600))
        XCTAssertEqual(times.finished("1"), start.addingTimeInterval(30))
    }

    func testDoneOnFirstReadWithoutDateIsOld() {
        let tasks = ClaudeTaskList(tasks: [task("1", .completed), task("2", .inProgress)], source: .todoWrite)
        var times = FinishTimes()
        times.observe(RecentWork<ClaudeTask>.items(tasks), now: start)
        let work = RecentWork(tasks, times: times, now: start)
        XCTAssertEqual(work.recent, [])
        XCTAssertEqual(work.older.map(\.id), ["1"])
        XCTAssertNil(work.nextChange)
    }

    func testReopenedTaskLosesItsTime() {
        var tasks = list([task("1", .inProgress)])
        var times = FinishTimes()
        times.observe(RecentWork<ClaudeTask>.items(tasks), now: start)
        tasks.tasks[0].status = .completed
        times.observe(RecentWork<ClaudeTask>.items(tasks), now: start.addingTimeInterval(1))
        tasks.tasks[0].status = .inProgress
        times.observe(RecentWork<ClaudeTask>.items(tasks), now: start.addingTimeInterval(2))
        XCTAssertNil(times.finished("1"))
        tasks.tasks[0].status = .completed
        times.observe(RecentWork<ClaudeTask>.items(tasks), now: start.addingTimeInterval(400))
        XCTAssertEqual(times.finished("1"), start.addingTimeInterval(400))
    }

    func testSameTimeKeepsLaterTaskFirst() {
        let date = start.addingTimeInterval(-10)
        let tasks = list([task("1", .completed, modified: date), task("2", .completed, modified: date)])
        var times = FinishTimes()
        times.observe(RecentWork<ClaudeTask>.items(tasks), now: start)
        XCTAssertEqual(RecentWork(tasks, times: times, now: start).recent.map(\.id), ["2", "1"])
    }

    func testAgentsWorkingFirstThenEndedByLastRecord() {
        let now = start
        func agent(_ id: String, _ status: ClaudeAgentSummary.Status, ended: TimeInterval) -> ClaudeAgentSummary {
            ClaudeAgentSummary(id: id, name: id, status: status, started: now.addingTimeInterval(-4_000), lastActivity: now.addingTimeInterval(ended))
        }
        let agents = [
            agent("a", .done, ended: -900),
            agent("b", .working, ended: 0),
            agent("c", .interrupted, ended: -60),
            agent("d", .done, ended: -10),
            agent("e", .working, ended: 0),
            agent("f", .stopped, ended: -400),
        ]
        var clock = RecentSessionClock()
        let snapshot = ClaudeSessionSnapshot(agents: agents, found: true)
        clock.observe(snapshot, now: now)
        let work = clock.work(snapshot, now: now).agents
        XCTAssertEqual(work.open.map(\.id), ["b", "e"])
        XCTAssertEqual(work.recent.map(\.id), ["d", "c"])
        XCTAssertEqual(work.older.map(\.id), ["f", "a"])
        XCTAssertEqual(work.nextChange, now.addingTimeInterval(-60 + window))
    }

    func testSessionNextChangeIsTheSooner() {
        let now = start
        let snapshot = ClaudeSessionSnapshot(
            tasks: list([task("1", .completed, modified: now.addingTimeInterval(-250))]),
            agents: [ClaudeAgentSummary(id: "x", name: "x", status: .done, lastActivity: now.addingTimeInterval(-100))],
            found: true
        )
        var clock = RecentSessionClock()
        clock.observe(snapshot, now: now)
        XCTAssertEqual(clock.work(snapshot, now: now).nextChange, now.addingTimeInterval(50))
    }

    func testTaskFolderReadsModificationDate() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("goat-recent-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("1.json")
        try Data(#"{"id":"1","subject":"Ship it","status":"completed","blocks":[],"blockedBy":[]}"#.utf8).write(to: file)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
        let list = try XCTUnwrap(ClaudeTaskFolder(url: folder).read())
        XCTAssertEqual(list.tasks.first?.modified, date)
    }
}
