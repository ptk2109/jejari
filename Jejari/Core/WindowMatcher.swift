import CoreGraphics
import Foundation

/// 매칭에 쓰는 단서. 지금 창(LiveWindow)과 방금 찍은 창(SavedWindow)이 같이 쓴다
protocol WindowClues {
    var title: String { get }
    var identifier: String { get }
    var document: String { get }
    var order: Int { get }
    var frame: CGRect { get }
    /// 브라우저 창의 탭 주소 목록 (읽었으면). 없으면 빈 목록
    var tabList: [String] { get }
    /// VS Code 창의 폴더 경로 (저장한 창만 안다). 모르면 nil이고 제목에서 폴더 이름을 찾는다
    var folder: String? { get }
}

extension LiveWindow: WindowClues {
    var folder: String? { nil }
}
extension SavedWindow: WindowClues {
    var tabList: [String] { urls ?? [] }
}

/// 저장된 창 ↔ 지금 창 매칭 (기획서 4장 창 매칭 전략)
/// macOS에는 재시작 뒤에도 유지되는 창 번호가 없고 제목도 자주 바뀌므로 여러 단서를 점수로 합친다.
enum WindowMatcher {
    /// 이 점수 이상이면 바로 배치. 미만(약한 단서만)이면 앱이 안정된 뒤에 배치
    static let strongScore = 40
    /// 창 번호로 짝지은 점수. 단서 점수로는 나올 수 없는 값
    static let idScore = 1000


    /// nil = 확실히 다른 창 (다른 파일, 다른 사이트, 다른 JetBrains 프로젝트).
    /// uniqueIdentifier: 그 식별자가 같은 앱 창들 사이에서 하나뿐인지. 모든 창이 같은 식별자를 쓰는 앱은 식별자로 가를 수 없다
    static func score(saved: SavedWindow, live: some WindowClues, uniqueIdentifier: Bool = true) -> Int? {
        var score = 0
        // 브라우저: 저장한 탭들과 지금 창의 탭들을 비교한다. 같은 주소가 많이 겹칠수록 높게 (같은 사이트 창 여러 개를 가른다).
        // 지금 창의 탭 목록을 못 읽었으면 보고 있는 탭(AXDocument)의 사이트로.
        // 저장한 뒤 보던 탭에서 다른 사이트로 가도 다른 탭이 겹치면 같은 창으로 본다 (같은 창을 하나 더 열지 않게).
        // URL이 없는 창(프로필 선택 창, 빈 창)은 저장된 브라우저 창과 짝짓지 않는다
        // VS Code 폴더 창: 지금 창의 제목에 저장한 폴더 이름 칸이 있으면 같은 창. 없으면 다른 창(다른 폴더, 폴더 없는 창).
        // 다시 연 폴더 창은 제목 앞에 파일 칸이 붙기 쉬워("CI3 — PHP" → "a.php — CI3 — PHP") 제목 전체보다 폴더 칸이 굳은 단서다.
        // 폴더가 같으면 보던 파일이 달라도 같은 창이라 아래 문서 규칙으로 가르지 않는다
        var sameFolder = false
        if VSCodeService.isVSCode(saved.bundleId), let folder = saved.folder {
            if let liveFolder = live.folder {
                guard liveFolder == folder else { return nil }
            } else {
                guard VSCodeService.titleSegments(live.title).contains((folder as NSString).lastPathComponent) else { return nil }
            }
            score += 80
            sameFolder = true
        }
        let urls = saved.tabURLs
        if !urls.isEmpty {
            let hosts = Set(urls.compactMap { URL(string: $0)?.host })
            let liveTabs = live.tabList
            if !liveTabs.isEmpty {
                let same = Set(urls).intersection(liveTabs).count
                if same > 0 {
                    score += 100 + 40 * same / max(Set(urls).union(liveTabs).count, 1)
                } else if !hosts.isDisjoint(with: liveTabs.compactMap { URL(string: $0)?.host }) {
                    score += 80
                } else {
                    return nil
                }
            } else {
                guard let host = URL(string: live.document)?.host, hosts.contains(host) else { return nil }
                score += 100
            }
        } else if !saved.document.isEmpty && !live.document.isEmpty {
            if saved.document == live.document {
                score += 100
            } else if !sameFolder && (saved.document.hasPrefix("file:") || live.document.hasPrefix("file:")) {
                return nil
            } else if let host = URL(string: saved.document)?.host, host == URL(string: live.document)?.host {
                score += 50  // 웹 주소는 페이지가 바뀌므로 사이트만 비교
            }
        }
        // 프로젝트 창은 프로젝트 창끼리만, 같은 프로젝트끼리만 (시작 화면이 프로젝트 자리로 가지 않게)
        if isProjectTitle(saved) && (!isProjectTitle(saved.bundleId, live.title) || titleKey(saved.title) != titleKey(live.title)) { return nil }
        if uniqueIdentifier && !saved.identifier.isEmpty && saved.identifier == live.identifier { score += 50 }
        if !saved.title.isEmpty && saved.title == live.title {
            score += 60
        } else if !plainTitle(saved.title).isEmpty && plainTitle(saved.title) == plainTitle(live.title) {
            score += 50  // 읽지 않은 수 "(3) ", 수정 표시 "● "만 다름
        } else if !titleKey(saved.title).isEmpty && titleKey(saved.title) == titleKey(live.title) {
            score += 40
        } else if titleWordOverlap(saved.title, live.title) >= 0.5 {
            score += 20  // 약한 단서: 단어가 절반 이상 겹침
        }
        if abs(saved.frame.width - live.frame.width) < 2 && abs(saved.frame.height - live.frame.height) < 2 { score += 10 }
        if abs(saved.frame.minX - live.frame.minX) < 2 && abs(saved.frame.minY - live.frame.minY) < 2 { score += 10 }
        score += max(0, 3 - abs(saved.order - live.order))
        return score
    }

    /// 제목 앞의 읽지 않은 수 "(3) "와 수정·알림 표시 "● " "• " "* "를 뗀 것
    static func plainTitle(_ title: String) -> String {
        var text = title.trimmingCharacters(in: .whitespaces)
        while true {
            if let range = text.range(of: #"^\(\d+\)\s*"#, options: .regularExpression) { text.removeSubrange(range); continue }
            if let first = text.first, "●•*".contains(first) { text.removeFirst(); text = text.trimmingCharacters(in: .whitespaces); continue }
            return text
        }
    }

    /// 두 제목의 단어가 겹치는 정도 (0~1)
    static func titleWordOverlap(_ a: String, _ b: String) -> Double {
        func words(_ s: String) -> Set<String> { Set(plainTitle(s).lowercased().split(whereSeparator: { $0.isWhitespace || "-–—|·:/".contains($0) }).map(String.init)) }
        let x = words(a), y = words(b)
        guard !x.isEmpty, !y.isEmpty else { return 0 }
        return Double(x.intersection(y).count) / Double(x.union(y).count)
    }

    /// 제목에서 잘 바뀌지 않는 부분. "프로젝트 – 파일"이면 프로젝트, 경로 표시 " [~/...]"는 뗀다
    static func titleKey(_ title: String) -> String {
        var key = title
        for separator in [" – ", " — "] {
            if let range = key.range(of: separator) { key = String(key[..<range.lowerBound]); break }
        }
        if key.hasSuffix("]"), let range = key.range(of: " [", options: .backwards) { key = String(key[..<range.lowerBound]) }
        return key
    }

    static func isProjectTitle(_ window: SavedWindow) -> Bool { isProjectTitle(window.bundleId, window.title) }
    static func isProjectTitle(_ bundleId: String, _ title: String) -> Bool {
        bundleId.hasPrefix("com.jetbrains.") && (title.contains(" – ") || title.contains(" ["))
    }

    /// 앱 하나 안에서 짝짓는다. 저장 창에 창 번호가 붙어 있으면(아직 떠 있는 프로세스의 번호만 붙는다. MatchCache)
    /// 번호가 같은 창을 먼저 확정하고(idScore), 나머지는 점수가 높은 쌍부터. allowWeak가 false면 약한 단서 쌍은 건너뛴다
    static func pair<Live: WindowClues>(saved: [(index: Int, window: SavedWindow)], live: [Live], id: (Live) -> CGWindowID,
                                        allowWeak: Bool) -> [(savedIndex: Int, liveIndex: Int, live: Live, score: Int)] {
        var candidates: [(savedIndex: Int, liveIndex: Int, score: Int)] = []
        // 식별자가 양쪽에서 하나뿐일 때만 단서로 쓴다
        let savedIdentifiers = Dictionary(grouping: saved.map(\.window.identifier), by: { $0 }).mapValues(\.count)
        let liveIdentifiers = Dictionary(grouping: live.map(\.identifier), by: { $0 }).mapValues(\.count)
        for item in saved {
            for (liveIndex, window) in live.enumerated() {
                let unique = savedIdentifiers[item.window.identifier] == 1 && liveIdentifiers[window.identifier] == 1
                if let savedID = item.window.windowID, savedID == id(window) {
                    candidates.append((item.index, liveIndex, idScore))
                } else if let score = score(saved: item.window, live: window, uniqueIdentifier: unique) {
                    candidates.append((item.index, liveIndex, score))
                }
            }
        }
        candidates.sort { $0.score > $1.score }
        var usedSaved = Set<Int>(), usedLive = Set<Int>(), result: [(savedIndex: Int, liveIndex: Int, live: Live, score: Int)] = []
        for candidate in candidates where !usedSaved.contains(candidate.savedIndex) && !usedLive.contains(candidate.liveIndex) {
            guard candidate.score >= strongScore || allowWeak else { continue }
            usedSaved.insert(candidate.savedIndex)
            usedLive.insert(candidate.liveIndex)
            result.append((candidate.savedIndex, candidate.liveIndex, live[candidate.liveIndex], candidate.score))
        }
        return result
    }
}

extension Snapshot {
    /// 같은 이름으로 다시 저장할 때 기존 배치(SnapshotStore.loadForMatching)에서 이어받는다: 불러올 때 설정, 뺀 앱, 창마다 포함 여부.
    /// 창은 강한 단서로 짝지어진 것만 이어받는다 (약한 단서로 엉뚱한 창을 빼지 않게). 짝이 없는 새 창은 찍은 그대로
    func inheriting(from old: Snapshot) -> Snapshot {
        var result = self
        result.otherApps = old.otherApps
        result.tidySpaces = old.tidySpaces
        result.spaceStrategy = old.spaceStrategy
        let excludedApps = Set(old.apps.filter { !$0.isIncluded }.map(\.bundleId))
        for index in result.apps.indices where excludedApps.contains(result.apps[index].bundleId) {
            result.apps[index].isIncluded = false
        }
        for bundleId in Set(old.windows.map(\.bundleId)) {
            let olds = old.windows.indices.filter { old.windows[$0].bundleId == bundleId }
            let news = result.windows.indices.filter { result.windows[$0].bundleId == bundleId }
            // 기존 배치에 마지막 불러오기의 창 번호가 붙어 있으면(앱을 끄지 않았으면) 번호로 확실히 짝짓는다
            let pairs = WindowMatcher.pair(saved: olds.map { ($0, old.windows[$0]) }, live: news.map { result.windows[$0] },
                                           id: { $0.windowID ?? 0 }, allowWeak: false)
            for pair in pairs {
                result.windows[news[pair.liveIndex]].isIncluded = old.windows[pair.savedIndex].isIncluded
            }
        }
        return result
    }
}
