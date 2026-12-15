import Foundation

// 정원 씬 데이터. 배경 스프라이트를 그리지 않고 요소 플래그로 조합한다 —
// 티어가 7개인데 배경을 7장 그리면 계절 팔레트를 얹을 때마다 21장이 된다.

/// 배경 요소.
enum SceneFeature: String, Sendable {
    case sky, grass, fence, glass, sill, path, pond
}

/// 계절 팔레트. 배경만 갈아끼우고 스프라이트는 한 장도 다시 그리지 않는다.
struct SeasonPalette: Sendable {
    let key: String
    let name: String
    let sky: String
    let grass: String
    let grass2: String
    let path: String
    let fence: String
    let fence2: String
    let water: String
    /// 밤에는 잎도 같이 어두워져야 한다 — 배경만 어둡게 하면 나무가 형광처럼 뜬다.
    let extraHaze: Double

    static let all: [SeasonPalette] = [
        .init(key: "spring", name: L10n.text("봄 · 낮"),
              sky: "#cfe4ef", grass: "#7fbf6a", grass2: "#6aa858",
              path: "#c2a172", fence: "#a67c52", fence2: "#8a6440",
              water: "#6fb3d9", extraHaze: 0.0),
        .init(key: "autumn", name: L10n.text("가을"),
              sky: "#e8dcc0", grass: "#b09a52", grass2: "#98853f",
              path: "#c2a172", fence: "#8a6440", fence2: "#6f4f32",
              water: "#5f9dc0", extraHaze: 0.0),
        .init(key: "night", name: L10n.text("밤"),
              sky: "#2a3350", grass: "#3a5340", grass2: "#2f4535",
              path: "#5c4c3a", fence: "#4a3828", fence2: "#372a1e",
              water: "#2f5a78", extraHaze: 0.3),
    ]

    static func byKey(_ k: String) -> SeasonPalette { all.first { $0.key == k } ?? all[0] }

    /// 시스템 시간에 따라 고른다. 온실 티어부터 활성.
    static var current: SeasonPalette {
        let h = Calendar.current.component(.hour, from: Date())
        if h < 6 || h >= 19 { return byKey("night") }
        let m = Calendar.current.component(.month, from: Date())
        return (9...11).contains(m) ? byKey("autumn") : byKey("spring")
    }
}

/// 티어별 캔버스와 슬롯 좌표. 슬롯은 나무 왼쪽-아래 기준점이고,
/// **뒷줄을 먼저 그려** 앞줄이 자연스럽게 겹친다.
struct SceneLayout: Sendable {
    let key: String
    let width: Int
    let height: Int
    let features: Set<SceneFeature>
    /// (baseline, x 좌표들) — 앞 원소가 뒷줄이다.
    let rows: [(baseline: Int, xs: [Int])]

    static let all: [SceneLayout] = [
        // **땅이 얕은 게 문제였다.** 장식이 한 줄뿐이라 창가는 4자리였고, 넘치는 건
        // 마지막 칸에 포개졌다. 높이를 키워 지평선 아래에 장식 두 줄이 온전히 들어가게
        // 한다 — 뒷줄 위쪽이 지평선보다 아래여야 허공에 뜨지 않는다.
        .init(key: "sill", width: 96, height: 64,
              features: [.sill, .sky],
              rows: []),
        .init(key: "balc", width: 104, height: 68,
              features: [.sill, .sky],
              rows: [(baseline: 40, xs: [44])]),
        .init(key: "bed", width: 112, height: 72,
              features: [.grass, .sky],
              rows: [(baseline: 40, xs: [12, 48, 84])]),
        .init(key: "yard", width: 136, height: 84,
              features: [.fence, .grass, .path, .sky],
              rows: [(baseline: 44, xs: [8, 40, 72, 104]), (baseline: 56, xs: [24, 88])]),
        .init(key: "green", width: 168, height: 96,
              features: [.glass, .grass, .path],
              rows: [(baseline: 48, xs: [8, 36, 64, 92, 120, 148]), (baseline: 62, xs: [22, 78, 106, 134])]),
        // 수목원은 18그루를 담아야 한다(해금 조건). 슬롯이 그보다 적으면 이식한 그루가
        // 조용히 사라진다 — 처음 좌표는 16개뿐이었고 오른쪽 끝 하나는 캔버스를 넘겼다.
        .init(key: "arbor", width: 224, height: 112,
              features: [.fence, .grass, .pond, .sky],
              rows: [(baseline: 54, xs: [4, 26, 48, 70, 92, 114, 136, 158, 180, 202]),
                     (baseline: 72, xs: [15, 38, 61, 84, 107, 130, 153, 176, 199])]),
        .init(key: "forest", width: 272, height: 128,
              features: [.grass, .path, .pond, .sky],
              rows: [(baseline: 56, xs: [4, 29, 54, 79, 104, 129, 154, 179, 204, 229, 254]),
                     (baseline: 74, xs: [14, 39, 64, 89, 114, 139, 164, 189, 214, 239]),
                     (baseline: 92, xs: [6, 34, 62, 90, 118, 146, 174, 202, 230])]),
    ]

    static func byKey(_ k: String) -> SceneLayout { all.first { $0.key == k } ?? all[0] }

    var horizon: Int { Int(Double(height) * 0.42) }

    /// 총 슬롯 수 — 티어가 담을 수 있는 그루 수.
    var slotCount: Int { rows.reduce(0) { $0 + $1.xs.count } }
}

/// 새가 서 있는 자리. 좌표 튜플이 아니라 타입으로 둔다 — 뷰가 `onChange` 로
/// "자리가 바뀌었다"를 알아채야 하고, 튜플은 `Equatable` 이 아니다.
struct BirdSpot: Equatable, Sendable {
    var x: Int
    /// 바닥 기준선. 스프라이트는 이 줄에서 위로 16칸 올려 그린다.
    var y: Int
}

/// 새가 지금 어디에 어떤 자세로 있는가. `GardenComposer` 는 이걸 그대로 그린다.
struct BirdPose: Equatable, Sendable {
    var x: Int
    var y: Int
    /// `BirdIcon.perched` / `.flying` / `.pecking`
    var art: Int
    /// 왼쪽을 보고 있는가. 스프라이트는 **오른쪽을 보고 한 장만** 그렸다 —
    /// 좌우 반전은 그릴 때 칸 번호를 뒤집으면 되는데, 두 벌을 그리면 한쪽만 고치는 날이 온다.
    var facingLeft = false
}

/// 새 한 마리의 동선. **순수 함수다** — 목표 자리와 몇 프레임 지났는지만 주면 자세가 나온다.
///
/// 상태를 뷰에 두지 않은 이유: 정원 창과 도감 미니뷰가 둘 다 새를 그리는데,
/// 움직이는 규칙을 양쪽에 따로 쓰면 두 화면의 새가 다르게 논다.
enum BirdFlight {
    /// 날아와 내려앉기까지. 5fps 라 8프레임이면 1.6초.
    static let landing = 8
    /// 내려앉은 뒤 한 바퀴. 5fps 라 8초.
    static let idleCycle = 40

    /// `from` 이 nil 이면 **화면 밖**에서 날아온다 — 정원을 열 때마다 새가 한 번 들어온다.
    /// 모이통을 끌어다 놓으면 직전 자리에서 새 자리로 날아간다(그게 `from` 이다).
    static func pose(to: BirdSpot, from: BirdSpot?, elapsed: Int, width: Int) -> BirdPose {
        if elapsed < landing {
            let start = from ?? offscreen(to: to, width: width)
            let t = Double(min(max(elapsed + 1, 0), landing)) / Double(landing)
            // 끝에서 느려진다. 등속이면 벽에 부딪히듯 딱 멈춰서 날아온 게 아니라 순간이동으로 보인다.
            let ease = 1 - (1 - t) * (1 - t)
            return BirdPose(x: lerp(start.x, to.x, ease),
                            y: lerp(start.y, to.y, ease),
                            art: BirdIcon.flying,
                            facingLeft: to.x < start.x)
        }
        // 앉은 뒤: 대체로 가만히 있다가 두 번 쪼고, 한 번 폴짝 뛴다.
        let t = ((elapsed - landing) % idleCycle + idleCycle) % idleCycle
        let art: Int
        switch t {
        case 12...14, 18...20: art = BirdIcon.pecking
        case 32: art = BirdIcon.flying
        default: art = BirdIcon.perched
        }
        // 내려앉은 뒤에도 **날아온 방향 그대로** 본다. 착지하는 순간 고개가 홱 돌면
        // 날아온 게 아니라 다른 새로 바뀐 것처럼 보인다.
        let start = from ?? offscreen(to: to, width: width)
        return BirdPose(x: to.x, y: to.y, art: art, facingLeft: to.x < start.x)
    }

    /// 첫 등장 자리 — 목표가 왼쪽에 있으면 오른쪽 밖에서, 오른쪽에 있으면 왼쪽 밖에서 온다.
    private static func offscreen(to: BirdSpot, width: Int) -> BirdSpot {
        BirdSpot(x: to.x < width / 2 ? width + 4 : -(BirdIcon.size + 4), y: to.y - 16)
    }

    private static func lerp(_ a: Int, _ b: Int, _ t: Double) -> Int {
        Int((Double(a) + (Double(b) - Double(a)) * t).rounded())
    }
}
