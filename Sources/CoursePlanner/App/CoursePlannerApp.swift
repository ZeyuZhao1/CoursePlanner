import AppKit
import SwiftUI

@main
struct CoursePlannerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var launch = Launch()
    var body: some Scene {
        WindowGroup("排课助手", id: "planner") {
            if let planner = launch.planner {
                ContentView(store: planner).id(planner.db.identifier)
            } else {
                ContentUnavailableView {
                    Label("选择本地课程库", systemImage: "calendar.badge.plus")
                } description: {
                    Text(launch.error ?? "导入 JSON 文件后即可排课。课程库和设置仅保存在本机。")
                } actions: {
                    Button("选择课程库…") { launch.choose() }
                        .buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
                }
                .frame(minWidth: 540, minHeight: 320)
            }
        }
        .defaultSize(width: 1210, height: 796)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("打开课程库…") { launch.choose() }
                    .keyboardShortcut("o")
                    .disabled(launch.planner?.panel != nil)
                if let s = launch.planner {
                    Button("添加课程…") { s.panel = .add }.keyboardShortcut("n")
                    Button("排课规则…") { s.panel = .rules }.keyboardShortcut(",", modifiers: .command)
                    Divider()
                    Button("导出课表图片…") { s.export(.png) }.keyboardShortcut("e", modifiers: [.command, .shift])
                        .disabled(
                            s.plan?.count == 0 || s.busy)
                    Button("导出课程明细…") { s.export(.csv) }.disabled(s.plan?.count == 0 || s.busy)
                    Divider()
                    Button("导出设置与收藏…") { s.export(.backup) }
                    Button("导入备份…") { s.importFile() }
                }
            }
            CommandMenu("排课") {
                if let s = launch.planner {
                    Button("智能排课") { s.calculate() }.keyboardShortcut(.return).disabled(
                        s.busy || s.panel != nil)
                    Button("深入搜索（30 秒）") { s.calculate(deep: true) }.disabled(s.busy || s.panel != nil)
                    Button("完整搜索（不限时）") { s.calculate(unlimited: true) }.disabled(s.busy || s.panel != nil)
                    Button("对比方案…") { s.panel = .compare }.keyboardShortcut("k").disabled(
                        s.busy || s.panel != nil || s.groups.isEmpty)
                    Button("收藏夹…") { s.panel = .saved }.keyboardShortcut("l")
                    Divider()
                    Button("撤销上次修改") { s.undo() }.keyboardShortcut("z", modifiers: [.command, .option])
                        .disabled(
                            s.history.isEmpty || s.panel != nil)
                }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
