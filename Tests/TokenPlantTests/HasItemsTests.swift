import XCTest
@testable import TokenPlant

/// 홈 문구와 창고 버튼은 **같은 질문**에 답해야 한다.
///
/// 홈은 「가지고 있나」를, 창고는 「쓸 수 있나」를 묻고 있었다. 그래서
/// 「창고에 쓸 게 있어요. 주면 더 빨리 자랍니다」를 보고 창고에 가면
/// 「이 그루엔 이미 줬어요」로 막혀 있었다 — 할 수 없는 일을 하라고 시키는 화면이다.
final class HasItemsConsistencyTests: XCTestCase {

    private let day = "2026-09-09"
    private let now = Date(timeIntervalSince1970: 1_788_000_000)

    private func save(nutrient: Int = 0, water: Int = 0, fertilizer: Int = 0,
                      nutrientUses: Int = 0) -> PlantSave {
        var s = PlantSave()
        s.pot = PotState(speciesID: "tomato", water: 10_000, cycleWater: 100_000,
                         nutrientUses: nutrientUses)
        if nutrient > 0 { s.inventory[ShopItem.nutrient.rawValue] = nutrient }
        if water > 0 { s.inventory[ShopItem.water.rawValue] = water }
        if fertilizer > 0 { s.inventory[ShopItem.fertilizer.rawValue] = fertilizer }
        s.lastWaterDay = day        // 목마름이 문구를 가로채지 않게
        return s
    }

    /// 핵심 — 이미 준 그루에 영양제만 남아 있으면 「쓸 게 있어요」라고 하면 안 된다.
    func testSpentNutrientDoesNotClaimThereIsSomethingToUse() {
        let s = save(nutrient: 1, nutrientUses: PlantBalance.nutrientUsesPerPlant)
        XCTAssertNotNil(PlantEngine.blockReason(.nutrient, s, today: day, now: now),
                        "창고는 막는다")
        XCTAssertNotEqual(PlantEngine.displayState(s, today: day, now: now), .hasItems,
                          "그런데 홈은 쓸 게 있다고 했다")
    }

    /// 아직 안 준 그루면 둘 다 "쓸 수 있다"여야 한다.
    func testFreshNutrientIsAnnounced() {
        let s = save(nutrient: 1)
        XCTAssertNil(PlantEngine.blockReason(.nutrient, s, today: day, now: now))
        XCTAssertEqual(PlantEngine.displayState(s, today: day, now: now), .hasItems)
    }

    /// 오늘 물을 다 준 날도 같다.
    func testWaterCapSilencesTheHomeLine() {
        var s = save(water: 2)
        XCTAssertEqual(PlantEngine.displayState(s, today: day, now: now), .hasItems)
        s.waterUseDay = day
        s.waterUsesToday = PlantBalance.dailyWaterUses
        XCTAssertNotNil(PlantEngine.blockReason(.water, s, today: day, now: now))
        XCTAssertNotEqual(PlantEngine.displayState(s, today: day, now: now), .hasItems,
                          "오늘 더 못 주는데 주라고 한다")
    }

    /// 두 번째 화분이 아직 안 받았으면 여전히 쓸 수 있다 — 한 그루만 보고 끄면 안 된다.
    func testSecondPotKeepsNutrientUsable() {
        var s = save(nutrient: 1, nutrientUses: PlantBalance.nutrientUsesPerPlant)
        s.pot2 = PotState(speciesID: "rose", water: 10_000, cycleWater: 100_000)
        XCTAssertEqual(PlantEngine.nutrientSlots(s), [1])
        XCTAssertNil(PlantEngine.blockReason(.nutrient, s, today: day, now: now))
        XCTAssertEqual(PlantEngine.displayState(s, today: day, now: now), .hasItems)
    }

    /// 가진 게 없으면 막을 이유도 없다 — 창고가 "못 쓴다"고 떠들면 안 된다.
    func testNothingOwnedMeansNoReason() {
        let s = save()
        for item in [ShopItem.water, .nutrient, .fertilizer] {
            XCTAssertNil(PlantEngine.blockReason(item, s, today: day, now: now), "\(item)")
            XCTAssertFalse(PlantEngine.isUsableNow(item, s, today: day, now: now), "\(item)")
        }
        XCTAssertNotEqual(PlantEngine.displayState(s, today: day, now: now), .hasItems)
    }
}

/// 「N일 뒤에 더 줄 수 있어요」는 **그날 실제로 풀려야** 한다.
///
/// `fertilizerDaysLeft` 는 내림이라 20.7일이 20 으로 보인다. 거기서 14 를 빼면 6 이 나오는데
/// 6일 뒤에도 14.7일이 남아 여전히 막힌다 — 말한 날에 눌러보면 또 안 되는 안내다.
final class FertilizerWaitTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_788_000_000)

    private func save(daysLeft: Double) -> PlantSave {
        var s = PlantSave()
        s.fertilizerExpiresAt = now.addingTimeInterval(daysLeft * 86_400)
        return s
    }

    func testWaitIsNeverOptimistic() {
        let s = save(daysLeft: 20.7)          // 화면엔 "20일" 로 보인다
        XCTAssertEqual(s.fertilizerDaysLeft(now: now), 20, "전제가 깨졌다 — 내림이 아니다")
        guard let wait = PlantEngine.fertilizerWaitDays(s, now: now) else {
            return XCTFail("막혀 있는데 기다릴 날이 없다고 한다")
        }
        let then = now.addingTimeInterval(Double(wait) * 86_400)
        XCTAssertNil(PlantEngine.fertilizerBlockReason(s, now: then),
                     "말한 날에 눌렀는데 아직 막혀 있다")
        let before = now.addingTimeInterval(Double(wait - 1) * 86_400)
        XCTAssertNotNil(PlantEngine.fertilizerBlockReason(s, now: before),
                        "하루 일찍 풀린다 — 더 당겨 말할 수 있었다")
    }

    /// 자리가 있으면 기다릴 날이 없다.
    func testNoWaitWhenThereIsRoom() {
        let room = PlantBalance.fertilizerMaxDays - PlantBalance.fertilizerDays
        let s = save(daysLeft: Double(room))
        XCTAssertNil(PlantEngine.fertilizerBlockReason(s, now: now))
        XCTAssertNil(PlantEngine.fertilizerWaitDays(s, now: now))
    }
}
