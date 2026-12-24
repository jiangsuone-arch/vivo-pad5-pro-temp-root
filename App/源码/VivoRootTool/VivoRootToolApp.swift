import SwiftUI

@main
struct VivoRootToolApp: App {
    @StateObject private var engine = CommandEngine()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(engine)
                .frame(minWidth: 980, minHeight: 680)
                .task {
                    // 无人值守自检：VIVOROOT_AUTORUN=1 启动时自动顺序执行全部步骤
                    if ProcessInfo.processInfo.environment["VIVOROOT_AUTORUN"] == "1" {
                        await engine.runAll()
                    }
                }
        }
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}
