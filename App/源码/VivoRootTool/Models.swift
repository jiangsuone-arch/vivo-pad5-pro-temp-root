import Foundation

// MARK: - 日志
enum LogLevel: String, Codable {
    case info, command, stdout, stderr, success, failure, warning

    var symbol: String {
        switch self {
        case .info: return "info.circle"
        case .command: return "chevron.right"
        case .stdout: return "arrow.right"
        case .stderr: return "exclamationmark"
        case .success: return "checkmark.circle.fill"
        case .failure: return "xmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        }
    }
}

struct LogEntry: Identifiable, Codable {
    let id: UUID
    let timestamp: Date
    let level: LogLevel
    let message: String

    init(level: LogLevel, message: String) {
        self.id = UUID()
        self.timestamp = Date()
        self.level = level
        self.message = message
    }
}

// MARK: - 流程步骤
enum StepState: String, Codable {
    case pending, running, success, failed, skipped

    var symbol: String {
        switch self {
        case .pending: return "circle"
        case .running: return "arrow.triangle.2.circlepath"
        case .success: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        case .skipped: return "minus.circle"
        }
    }
}

struct FlowStep: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let detail: String
    let command: String
    let requiresUserFile: Bool
    var state: StepState = .pending
    var output: String = ""
}

// 只做命令编排，不内置任何漏洞载荷。命令均为社区公开流程的 adb 片段。
// 用户需自行准备对应机型的 payload 文件（如 preload.so / ksu_*.ko）。
let defaultFlow: [FlowStep] = [
    FlowStep(
        id: "env",
        title: "1 · 环境自检",
        detail: "确认 adb 可用、设备已授权 USB 调试。确认型号 PA2573、内核为 d489d4ad2a70 (17.2.13.1) 再继续。",
        command: """
        adb devices
        echo "--- 型号 ---"
        adb shell getprop ro.product.model
        echo "--- 内核 ---"
        adb shell uname -r
        echo "--- 安全补丁 ---"
        adb shell getprop ro.build.version.security_patch
        echo "--- SELinux ---"
        adb shell getenforce
        """,
        requiresUserFile: false
    ),
    FlowStep(
        id: "prepare",
        title: "2 · 前置设置",
        detail: "关闭 adb 超时与安装校验。保持屏幕常亮，整套流程过程中不要锁屏/操作平板。",
        command: """
        adb shell settings put global adb_timeout 0
        adb shell settings put global package_verifier_enable 0
        echo "已下发前置设置"
        """,
        requiresUserFile: false
    ),
    FlowStep(
        id: "push",
        title: "3 · 推送载荷",
        detail: "推送 17.2.13.1 (d489) 的载荷包：own127 利用程序、由 boot_a.img 生成的 ic-syms.txt、KernelSU 模块和 handoff 脚本。",
        command: """
        adb push "{{PAYLOAD}}/." /data/local/tmp/
        adb shell 'cd /data/local/tmp && chmod 755 own127 dk guard.sh ksu_stage.sh ksu_handoff.sh new127_run.sh ic_finish.sh ic_mgr.sh ksud331'
        adb shell 'cd /data/local/tmp && chmod 644 kernelsu_patched.ko ic-syms.txt preload.so'
        adb shell 'cd /data/local/tmp && cp -f ksud331 ksud && chmod 755 ksud'
        """,
        requiresUserFile: true
    ),
    FlowStep(
        id: "trigger",
        title: "4 · 触发提权（CVE-2026-98260）",
        detail: "运行 own127 fake 链：利用 POSIX CPU timer UAF 拿到临时 root，并完成 KernelSU handoff。约 1–5 分钟，一次开机只能试一次。",
        command: """
        adb shell 'cd /data/local/tmp && sh new127_run.sh'
        """,
        requiresUserFile: false
    ),
    FlowStep(
        id: "activate",
        title: "5 · 确认 KernelSU 已加载",
        detail: "确认内核模块 kernelsu 已经 Live。own127 链在步骤 4 内已完成加载，这里只做确认。",
        command: """
        adb shell 'grep -q "^kernelsu " /proc/modules && echo KERNELSU_LIVE || { echo KERNELSU_NOT_LOADED; exit 1; }'
        """,
        requiresUserFile: false
    ),
    FlowStep(
        id: "verify",
        title: "6 · 结果验证",
        detail: "验证 su 是否可用、uid 是否为 0，并查看内核模块。重启后临时权限会失效，属预期行为。",
        command: """
        echo "--- id ---"
        adb shell 'su -c id'
        echo "--- 内核模块 ---"
        adb shell 'grep -i -E "kernelsu|sakisu" /proc/modules || echo "未检测到模块"'
        """,
        requiresUserFile: false
    )
]

// MARK: - 设备快照
struct DeviceSnapshot: Identifiable, Codable {
    var id = UUID()
    let capturedAt: Date
    let raw: String

    init(raw: String) {
        self.capturedAt = Date()
        self.raw = raw
    }
}
