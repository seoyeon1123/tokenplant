import XCTest
@testable import TokenPlant

// MARK: 0.2.8 — 전부 "고쳐놓고 연결을 안 한" 부류다.

/// 지나간 날 메우기. 엔진은 처음부터 맞게 돌았는데 앱이 이 경로를 **한 번도 안 불렀다** —
/// `AppModel.refresh()` 가 `backfillHistory` + `readToday` 만 했다.
/// 그래서 앱이 꺼져 있던 날의 토큰이 지갑·성장·스트릭 어디에도 안 들어갔다.
final class CatchUpWiringTests: XCTestCase {

    private func seeded(lastDate: String) -> PlantSave {
        var s = PlantSave()
        s.pot = PotState(speciesID: "tomato", cycleWater: 100_000)
        s.claimedTodayByProvider = [:]      // 설치 기준선은 이미 잡혔다
        s.lastDate = lastDate
        s.lastUseDay = lastDate
        s.streakDays = 1
        return s
    }

    /// 메운 날들이 **스트릭으로도** 이어져야 한다. 이게 안 되면 매일 CLI 를 쓴 사람도
    /// 앱을 안 켠 날마다 연속이 끊긴다.
    func testCatchUpKeepsTheStreakAlive() {
        var s = seeded(lastDate: "2026-09-02")
        PlantEngine.catchUp(&s, byDay: [
            "2026-09-03": ["claude": TokenDelta(output: 200_000)],
            "2026-09-04": ["claude": TokenDelta(output: 200_000)],
        ], from: "2026-09-02", today: "2026-09-05")

        XCTAssertEqual(s.lastUseDay, "2026-09-04")
        XCTAssertEqual(s.streakDays, 3, "메운 날이 스트릭에 안 들어갔다")
        XCTAssertGreaterThan(s.rawWallet, 0, "메운 날이 지갑에 안 들어갔다")
        XCTAssertGreaterThan(s.pot!.water, 0, "메운 날이 성장에 안 들어갔다")
    }

    /// **순서가 중요하다.** `ingest` 를 먼저 돌리면 `lastUseDay` 가 오늘로 찍혀
    /// `bumpStreak` 의 역행 가드에 막히고, 메운 날이 스트릭에 한 칸도 안 들어간다.
    /// 앱이 `catchUp` 을 `update` 뒤에 부르면 이 상태가 된다.
    func testIngestFirstWouldSwallowTheStreak() {
        var wrong = seeded(lastDate: "2026-09-02")
        PlantEngine.ingest(&wrong, todayByProvider: ["claude": TokenDelta(output: 10_000)],
                           today: "2026-09-05")
        PlantEngine.catchUp(&wrong, byDay: [
            "2026-09-03": ["claude": TokenDelta(output: 200_000)],
            "2026-09-04": ["claude": TokenDelta(output: 200_000)],
        ], from: "2026-09-02", today: "2026-09-05")
        XCTAssertEqual(wrong.streakDays, 1,
                       "이 순서는 스트릭을 삼킨다 — 앱은 `catchUp` 을 `update` **앞**에서 불러야 한다")
    }
}

/// `PlantStore.missedDays` — 앱이 무엇을 다시 읽어야 하는지.
@MainActor
final class MissedDaysTests: XCTestCase {

    private lazy var dir: URL = {
        let d = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("tokenplant-missed-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: d) }
        return d
    }()

    private var url: URL { dir.appendingPathComponent("state.json") }

    /// 마지막 적립일부터 **어제까지**. 오늘은 `ingest` 몫이라 빠져야 한다.
    func testCoversTheGapButNotToday() {
        let f = ISO8601DateFormatter()
        let store = PlantStore(url: url, clock: { f.date(from: "2026-09-02T04:00:00Z")! })
        store.update(todayUsageByProvider: [:], todayDate: "2026-09-02")

        XCTAssertEqual(store.missedDays(today: "2026-09-05"),
                       ["2026-09-02", "2026-09-03", "2026-09-04"])
        XCTAssertNil(store.missedDays(today: "2026-09-02"), "같은 날이면 메울 게 없다")
    }
}

/// 목마름은 `thirstyAfterIdleDays` **당일**부터 보여야 한다.
/// 램프가 그날 0 을 돌려줘서, 상수는 3일인데 실제로는 4일째부터 말랐다.
final class ThirstRampTests: XCTestCase {

    private func watered(on day: String = "2026-09-01") -> PlantSave {
        var s = PlantSave()
        s.lastWaterDay = day
        return s
    }

    func testDriesOnTheDayTheConstantSays() {
        let day = DayKey.shifted("2026-09-01", by: PlantBalance.thirstyAfterIdleDays)!
        XCTAssertGreaterThan(PlantEngine.thirstLevel(watered(), today: day), 0,
                             "상수는 \(PlantBalance.thirstyAfterIdleDays)일인데 그날 아직 안 마른다")
    }

    func testStillFreshTheDayBefore() {
        let day = DayKey.shifted("2026-09-01", by: PlantBalance.thirstyAfterIdleDays - 1)!
        XCTAssertEqual(PlantEngine.thirstLevel(watered(), today: day), 0, accuracy: 0.0001)
    }

    func testBottomsOutAtParched() {
        let day = DayKey.shifted("2026-09-01", by: PlantBalance.parchedAfterIdleDays)!
        XCTAssertEqual(PlantEngine.thirstLevel(watered(), today: day), 1, accuracy: 0.0001)
    }
}

/// 재조정이 단계를 올릴 때 `grow` 를 안 타므로 연출이 통째로 빠졌다.
/// 특히 **열매는 그루당 한 번**이라, 건너뛰면 영영 못 본다.
///
/// 이 판정이 `PlantStore` 안에 있어서 테스트가 못 붙었고, 그래서 `grow` 와 따로 노는 걸
/// 아무도 못 봤다. 엔진으로 옮긴 이유가 이것이다.
final class RefitEventTests: XCTestCase {

    /// 하루 5M 쓰는 사람 — 기본값(105M) 으로 잡힌 목표가 크게 줄어든다.
    private func lightUser() -> PlantSave {
        var s = PlantSave()
        s.pot = PotState(speciesID: "tomato", water: 30_000,
                         cycleWater: PlantBalance.legacyCycleWater)
        for back in 0..<5 {
            let d = DayKey.shifted("2026-09-09", by: -back)!
            s.dailyRaw[d] = 5_000_000
            s.dailyWater[d] = 700
        }
        s.lastDate = "2026-09-09"
        return s
    }

    func testRefitActuallyRuns() {
        var s = lightUser()
        let before = s.pot!.cycleWater
        PlantEngine.refitCycles(&s)
        XCTAssertTrue(s.pot!.cycleFitted)
        XCTAssertLessThan(s.pot!.cycleWater, before, "재조정이 안 돌았다 — 아래 단정이 전부 공허해진다")
    }

    /// 목표가 줄면서 단계가 뛰면 `levelUp` 이 쌓여야 한다. 안 쌓이면 조용히 점프한다.
    func testRefitPushesLevelUp() {
        var s = lightUser()
        PlantEngine.refitCycles(&s)
        XCTAssertGreaterThan(s.pot!.stageIndex, 0)
        XCTAssertTrue(s.pendingEvents.contains { $0.coalesceKey == "levelUp" },
                      "단계가 올랐는데 연출이 없다")
    }

    /// 9단계를 건너뛰어도 열매는 한 번 터져야 하고, 두 번은 안 된다.
    func testRefitDoesNotSwallowTheFruit() {
        var s = lightUser()
        PlantEngine.refitCycles(&s)
        XCTAssertGreaterThanOrEqual(s.pot!.stageIndex, 8, "이 표본은 열매를 지나칠 만큼 뛰어야 한다")
        XCTAssertTrue(s.pot!.fruitHarvested, "열매 표시가 안 남아 다음에 또 터진다")
        XCTAssertTrue(s.pendingEvents.contains { $0.coalesceKey == "fruit" },
                      "열매가 그루당 한 번인데 그 한 번을 건너뛰었다")
    }

    /// 재조정만으로 완주가 되면 그것도 알려야 한다.
    func testRefitAnnouncesReadyToTransplant() {
        var s = lightUser()
        PlantEngine.refitCycles(&s)
        guard s.pot!.isReadyToTransplant else { return XCTFail("이 표본은 완주해야 한다") }
        XCTAssertTrue(s.pendingEvents.contains { $0.coalesceKey == "ready" },
                      "다 자란 채로 조용히 서 있는다")
    }

    /// 자란 건 **절대** 안 줄어든다.
    func testRefitNeverLowersTheStage() {
        var s = lightUser()
        s.pot!.stageIndex = 9
        PlantEngine.refitCycles(&s)
        XCTAssertEqual(s.pot!.stageIndex, 9)
    }
}
