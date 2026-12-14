import Foundation

/// 다른 프로그램(open, osascript, code)을 실행한다. run은 끝날 때까지 기다리고, start는 띄우기만 한다
enum ExternalCommand {
    /// 표준 출력을 돌려준다. 실행하지 못하면 nil.
    /// 출력을 다 읽은 뒤에 기다린다: 출력이 파이프 버퍼(64KB)보다 크면 먼저 기다릴 때 서로 멈추기 때문 (탭이 많은 Chrome)
    @discardableResult
    static func run(_ path: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }

    /// 띄우기만 하고 기다리지 않는다 (VS Code `code -n`: 여러 개를 한꺼번에 보낸다). 출력은 버린다. 띄우지 못하면 false
    @discardableResult
    static func start(_ path: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return (try? process.run()) != nil
    }

    /// open -g -a <앱> [파일…]: 앞으로 가져오지 않고 연다
    static func openInBackground(app: String, _ items: [String] = []) {
        run("/usr/bin/open", ["-g", "-a", app] + items)
    }
}
