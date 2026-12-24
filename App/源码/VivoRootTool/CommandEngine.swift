import Foundation
import SwiftUI

// MARK: - 命令执行结果
struct CommandResult {
    let stdout: String
    let stderr: String
    let exitCode: Int32

    var merged: String {
        [stdout, stderr].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

// MARK: - 命令执行器（Process 封装）
enum CommandRunner {
    static func findADB() -> String? {
        let candidates = [
            "/opt/homebrew/bin/adb",
            "/usr/local/bin/adb",
            "/usr/bin/adb",
            NSString(string: "~/Library/Android/sdk/platform-tools/adb").expandingTildeInPath,
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func run(_ command: String, adbPath: String) -> CommandResult {
        let process = Process()
        let outPipe = Pipe()
        let errPipe = Pipe()

        let adbDir = (adbPath as NSString).deletingLastPathComponent
        let env = ProcessInfo.processInfo.environment
        var path = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        path = "\(adbDir):\(path)"

        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-l", "-c", command]
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.environment = env.merging(["PATH": path]) { _, new in new }

        do {
            try process.run()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return CommandResult(
                stdout: String(decoding: outData, as: UTF8.self),
                stderr: String(decoding: errData, as: UTF8.self),
                exitCode: process.terminationStatus
            )
        } catch {
            return CommandResult(stdout: "", stderr: "启动失败：\(error.localizedDescription)", exitCode: -1)
        }
    }
}

// MARK: - 引擎
@MainActor
final class CommandEngine: ObservableObject {
    @Published var steps: [FlowStep] = defaultFlow
    @Published var logs: [LogEntry] = []
    @Published var adbPath: String = CommandRunner.findADB() ?? "/opt/homebrew/bin/adb"
    @Published var payloadPath: String = ""
    @Published var isRunning = false
    @Published var selectedStepID: String?
    @Published var deviceInfo: String = ""
    @Published var showLogExporter = false

    private let prefs = UserDefaults.standard

    init() {
        loadPrefs()
    }

    // MARK: 日志
    func log(_ level: LogLevel, _ message: String) {
        logs.append(LogEntry(level: level, message: message))
    }

    func clearLogs() {
        logs.removeAll()
        log(.info, "日志已清空")
    }

    var logText: String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return logs.map { e in
            "[\(fmt.string(from: e.timestamp))] [\(e.level.rawValue.uppercased())] \(e.message)"
        }.joined(separator: "\n")
    }

    // MARK: 命令解析
    func resolved(_ command: String) -> String {
        var c = command.replacingOccurrences(of: "{{PAYLOAD}}", with: escaped(payloadPath))
        c = c.replacingOccurrences(of: "{{ADB}}", with: escaped(adbPath))
        return c
    }

    private func escaped(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    // MARK: 执行单步
    func runStep(_ step: FlowStep) async {
        guard !isRunning else { return }

        if step.requiresUserFile && payloadPath.isEmpty {
            updateState(for: step.id, state: .failed, output: "未选择载荷文件")
            log(.failure, "步骤「\(step.title)」缺少载荷文件，已跳过")
            return
        }

        isRunning = true
        selectedStepID = step.id
        updateState(for: step.id, state: .running, output: "")
        log(.info, "开始执行：\(step.title)")

        let raw = resolved(step.command)
        log(.command, raw)

        let path = adbPath
        let result = await Task.detached(priority: .userInitiated) {
            CommandRunner.run(raw, adbPath: path)
        }.value

        if !result.stdout.isEmpty {
            log(.stdout, result.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if !result.stderr.isEmpty {
            log(.stderr, result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let ok = result.exitCode == 0
        updateState(for: step.id, state: ok ? .success : .failed, output: result.merged)
        log(ok ? .success : .failure, "\(step.title) \(ok ? "完成" : "退出码 \(result.exitCode)")")
        isRunning = false
        savePrefs()
    }

    // MARK: 顺序执行全部
    func runAll() async {
        guard !isRunning else { return }
        log(.warning, "===== 开始执行完整流程 =====")
        for step in steps {
            await runStep(step)
        }
        log(.warning, "===== 流程结束 =====")
    }

    // MARK: 设备信息
    func refreshDeviceInfo() async {
        let cmd = """
        adb devices
        echo "---"
        adb shell getprop ro.product.model 2>/dev/null
        adb shell getprop ro.product.brand 2>/dev/null
        adb shell uname -r 2>/dev/null
        adb shell getprop ro.build.version.security_patch 2>/dev/null
        adb shell getenforce 2>/dev/null
        """
        log(.command, "读取设备信息")
        let path = adbPath
        let result = await Task.detached(priority: .userInitiated) {
            CommandRunner.run(cmd, adbPath: path)
        }.value
        deviceInfo = result.merged
        log(result.exitCode == 0 ? .success : .failure, "设备信息已刷新")
    }

    // MARK: 恢复默认
    func resetFlow() {
        steps = defaultFlow
        savePrefs()
        log(.info, "流程已恢复默认")
    }

    // MARK: 步骤状态
    func updateState(for id: String, state: StepState, output: String? = nil) {
        guard let idx = steps.firstIndex(where: { $0.id == id }) else { return }
        steps[idx].state = state
        if let output { steps[idx].output = output }
    }

    // MARK: 持久化
    func savePrefs() {
        prefs.set(adbPath, forKey: "adbPath")
        prefs.set(payloadPath, forKey: "payloadPath")
        if let data = try? JSONEncoder().encode(steps) {
            prefs.set(data, forKey: "steps")
        }
    }

    private func loadPrefs() {
        if let s = prefs.string(forKey: "adbPath"), !s.isEmpty { adbPath = s }
        if let s = prefs.string(forKey: "payloadPath"), !s.isEmpty { payloadPath = s }
        if let d = prefs.data(forKey: "steps"),
           let decoded = try? JSONDecoder().decode([FlowStep].self, from: d) {
            steps = decoded
        }
    }
}
