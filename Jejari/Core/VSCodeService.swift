import Foundation

/// VS Code 창의 폴더 찾기와 폴더로 창 열기.
/// 파일을 앱에 넘기면(open -a) 폴더 없는 창 하나에 모여 열려서, 폴더 창은 저장할 때 폴더 경로를 남기고 `code -n <폴더>`로 다시 연다.
/// 창 제목은 "파일 — 폴더 — 프로필"(파일·프로필 칸은 없을 수 있음)이라 제목만으로는 경로를 모른다. VS Code가 남기는 폴더 목록에서 이름으로 찾는다
enum VSCodeService {
    /// 번들 ID → ~/Library/Application Support 안의 데이터 폴더 이름. 같은 형식인 VS Code 계열 앱은 여기에 더하면 된다
    private static let supportFolders: [String: String] = ["com.microsoft.VSCode": "Code"]

    static func isVSCode(_ bundleId: String) -> Bool { supportFolders[bundleId] != nil }

    /// 제목을 " — "로 나눈 칸. 앞의 수정 표시 "● " 등은 뗀다
    static func titleSegments(_ title: String) -> [String] {
        title.components(separatedBy: " — ").map { WindowMatcher.plainTitle($0) }.filter { !$0.isEmpty }
    }

    /// 폴더 이름 → 경로. 저장할 때 한 번 만든다
    struct FolderIndex {
        /// storage.json backupWorkspaces.folders: 지금 세션에서 연 폴더(닫은 폴더는 VS Code를 다시 켤 때까지 남는다). 이름 하나에 경로가 둘 이상일 수 있다
        var current: [String: Set<String>] = [:]
        /// workspaceStorage/*/workspace.json: 예전에 연 폴더. 이름이 같으면 최근 것
        var past: [String: String] = [:]

        enum Lookup {
            case found(String)
            case ambiguous(String)   // 같은 이름의 폴더가 둘 이상
            case none
        }

        /// 제목의 칸 중 아는 폴더 이름과 같은 첫 칸의 경로. 지금 세션 목록을 먼저 보고, 없으면 예전 목록
        func lookup(title: String) -> Lookup {
            let segments = VSCodeService.titleSegments(title)
            if let name = segments.first(where: { current[$0] != nil }), let paths = current[name] {
                return paths.count == 1 ? .found(paths.first!) : .ambiguous(name)
            }
            if let name = segments.first(where: { past[$0] != nil }), let path = past[name] { return .found(path) }
            return .none
        }
    }

    static func folderIndex(bundleId: String) -> FolderIndex {
        guard let support = supportFolders[bundleId] else { return FolderIndex() }
        let user = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/\(support)/User")
        var index = FolderIndex()
        if let data = try? Data(contentsOf: user.appendingPathComponent("globalStorage/storage.json")),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let folders = (json["backupWorkspaces"] as? [String: Any])?["folders"] as? [[String: Any]] {
            for item in folders {
                guard let path = localPath(item["folderUri"] as? String) else { continue }
                index.current[(path as NSString).lastPathComponent, default: []].insert(path)
            }
        }
        let storage = user.appendingPathComponent("workspaceStorage")
        let entries = (try? FileManager.default.contentsOfDirectory(at: storage, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        var newest: [String: Date] = [:]
        for entry in entries {
            let file = entry.appendingPathComponent("workspace.json")
            guard let data = try? Data(contentsOf: file),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let path = localPath(json["folder"] as? String), isDirectory(path) else { continue }
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let name = (path as NSString).lastPathComponent
            if modified > newest[name] ?? .distantPast {
                newest[name] = modified
                index.past[name] = path
            }
        }
        return index
    }

    /// 같은 이름의 폴더가 둘 이상이라 경로를 남기지 못한 VS Code 창의 폴더 이름. 저장할 때 알린다 (불러올 때 예전처럼 파일로 연다)
    static func ambiguousFolders(in snapshot: Snapshot) -> [String] {
        var names = Set<String>()
        for bundleId in Set(snapshot.windows.map(\.bundleId)) where isVSCode(bundleId) {
            let index = folderIndex(bundleId: bundleId)
            for window in snapshot.windows where window.bundleId == bundleId && window.folder == nil {
                if case .ambiguous(let name) = index.lookup(title: window.title) { names.insert(name) }
            }
        }
        return names.sorted()
    }

    /// 저장 결과에 붙이는 알림. 없으면 nil
    static func ambiguityNote(_ names: [String]) -> String? {
        names.isEmpty ? nil : "VS Code 창의 폴더를 가를 수 없음: 같은 이름의 폴더가 여러 개 (\(names.joined(separator: ", "))). 불러올 때 폴더로 다시 열지 않음"
    }

    /// file: 주소만 경로로. 원격(vscode-remote:) 폴더는 다시 열 수 없어 뺀다
    private static func localPath(_ uri: String?) -> String? {
        guard let uri, let url = URL(string: uri), url.isFileURL else { return nil }
        let path = url.standardizedFileURL.path
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    private static func isDirectory(_ path: String) -> Bool {
        var directory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &directory) && directory.boolValue
    }

    /// 다시 열 수 있는 폴더 (VS Code 창이고, 지금도 있는 폴더). 없으면 nil이라 예전처럼 파일로 연다
    static func openableFolder(_ window: SavedWindow) -> String? {
        guard isVSCode(window.bundleId), let folder = window.folder, folder.hasPrefix("/"), isDirectory(folder) else { return nil }
        return folder
    }

    /// 앱 안의 명령줄 도구. 앱 위치에서 찾는다
    private static func command(appPath: String) -> String? {
        let path = (appPath as NSString).appendingPathComponent("Contents/Resources/app/bin/code")
        return FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }

    /// 폴더마다 `code -n <폴더>`로 새 창을 연다. 이미 열린 폴더는 창이 더 생기지 않는다. Code가 꺼져 있으면 그 창만 띄운다(지난 세션 창은 안 열림).
    /// 한꺼번에 보내도 다 열려서 기다리지 않고 보낸다. 셸을 거치지 않는다. 보낸 폴더를 돌려준다
    @discardableResult
    static func open(folders: [String], appPath: String) -> [String] {
        guard let code = command(appPath: appPath) else { return [] }
        return folders.filter { folder in
            guard folder.hasPrefix("/"), isDirectory(folder) else { return false }
            return ExternalCommand.start(code, ["-n", folder])
        }
    }
}
