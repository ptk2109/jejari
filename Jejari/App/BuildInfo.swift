import AppKit

/// 개발판·배포판 구분과 빌드 정보.
/// 두 판은 번들 ID가 같아(권한·데이터를 같이 쓴다) 겉으로 구분되지 않는다. 개발판은 메뉴바 아이콘과 메뉴 맨 위에 표시하고,
/// 켠 뒤에 다시 빌드됐거나 다른 판이 같이 떠 있으면 어느 판이든 경고한다 (`jejari://status`에도 같은 줄)
enum BuildInfo {
    #if DEBUG
    static let isDevelopment = true
    #else
    static let isDevelopment = false
    #endif

    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?" }

    /// 빌드 시각 = 앱 안 실행 파일의 수정 시각. 개발판은 코드가 Jejari.debug.dylib에 있어서 둘 중 늦은 것
    static var builtAt: Date? {
        let macOS = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS")
        let files = [Bundle.main.executableURL, macOS.appendingPathComponent("Jejari.debug.dylib")].compactMap { $0 }
        return files.compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }.max()
    }

    /// 켠 뒤에 디스크의 앱이 다시 빌드됐다 = 지금 도는 것은 옛 코드
    static var isStale: Bool {
        guard let built = builtAt, let launched = NSRunningApplication.current.launchDate else { return false }
        return built.timeIntervalSince(launched) > 2
    }

    /// 이 프로세스 말고 같은 번들 ID로 떠 있는 Jejari의 경로 (URL 명령이 어느 쪽으로 갈지 모른다)
    static var otherInstances: [String] {
        let me = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier && $0.processIdentifier != me }
            .map { $0.bundleURL?.path ?? "pid \($0.processIdentifier)" }
    }

    /// "개발판 · 0.8.0 · 12-14 10:17 빌드" / "0.8.0"
    static var summary: String {
        guard isDevelopment else { return version }
        return ["개발판", version, builtAt.map { "\($0.listStamp) 빌드" }].compactMap { $0 }.joined(separator: " · ")
    }

    static var warnings: [String] {
        var lines: [String] = []
        if isStale { lines.append("켠 뒤에 다시 빌드됨: 앱을 다시 켜야 새 코드가 돈다") }
        lines += otherInstances.map { "Jejari가 하나 더 떠 있음: \($0)" }
        return lines
    }
}
