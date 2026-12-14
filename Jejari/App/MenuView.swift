import SwiftUI

/// 메뉴바 메뉴 (기획서 2장)
struct MenuView: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var updates = UpdateService.shared

    var body: some View {
        // 개발판이면 판과 빌드 시각, 어느 판이든 옛 코드가 돌거나 하나 더 떠 있으면 경고 (BuildInfo)
        let warnings = BuildInfo.warnings
        if BuildInfo.isDevelopment || !warnings.isEmpty {
            if BuildInfo.isDevelopment { Text("🛠 \(BuildInfo.summary)") }
            ForEach(warnings, id: \.self) { Text("⚠️ \($0)") }
            Divider()
        }
        // 불러오기가 끝난 뒤 늦게 뜰 창을 지켜보는 중이면 맨 위에 한 줄 (목록은 하위 메뉴)
        if let deadline = state.lateDeadline, !state.lateWatching.isEmpty {
            Menu("⏳ 늦게 뜰 창 \(state.lateWatching.count)개 기다리는 중 · \(deadline.clockStamp)까지") {
                ForEach(state.lateWatching, id: \.self) { Text($0) }
                Divider()
                Button("그만 기다리기") { state.stopLateWatching() }
            }
        }
        if !state.lateWaiting.isEmpty {
            Button("늦게 뜬 창 \(state.lateWaiting.count)개 제자리로") { state.placeLateWindows() }
                .disabled(state.busy)
        }
        if !state.lateWatching.isEmpty || !state.lateWaiting.isEmpty { Divider() }

        Button("📸 현재 배치 저장…") { state.startSave() }
            .disabled(state.busy)

        Menu("📂 불러오기") {
            if state.snapshots.isEmpty {
                Text("저장된 배치 없음")
            }
            // 기획서 12.1: 스냅샷 ▸ ② 전체 복원(기본) / ① 배치만
            ForEach(state.snapshotNames, id: \.self) { name in
                Menu(name) {
                    Button("② 전체 복원 (앱 실행 포함)") { state.restore(name, mode: .full) }
                    Button("① 배치만 (열린 창만 옮기기, 불러올 때 설정 무시)") { state.restore(name, mode: .arrange) }
                }
            }
        }
        .disabled(state.busy)

        Button("↩️ 되돌리기") { state.undo() }
            .disabled(state.busy || !state.canUndo)

        Button("🗂 배치 관리…") { state.open(.manage) }

        Menu("🧰 정리하기") {
            Button("🧲 한 화면으로 모으기 (가상화면을 지우고 창을 한 곳에)") { state.collapse() }
            Button("🧹 깨끗하게 비우기 (가상화면을 지우고 앱 종료)") { state.wipe() }
        }
        .disabled(state.busy)

        Divider()

        if !state.status.isEmpty {
            Text(state.status)
        }
        Button("마지막 결과 보기") { state.open(.result) }
            .disabled(state.lastReport == nil)

        Divider()

        Button(state.attentionTitle.map { "⚠️ \($0)을 켜 주세요…" } ?? "⚙️ 설정…") {
            state.reload()
            state.open(.settings)
        }
        if UpdateService.isAvailable {
            Button("업데이트 확인…") { UpdateService.shared.checkNow() }
                .disabled(!updates.canCheck)
        }

        Divider()

        Button("제자리 종료") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
