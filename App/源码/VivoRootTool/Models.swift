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
        detail: "确认 adb 可用、USB 调试已授权；型号 PA2573、内核 g817ec2b044e8 (17.2.14.1)。内核不匹配会被拒绝。",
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
        K=$(adb shell uname -r)
        case "$K" in
          *g817ec2b044e8*) echo "KERNEL_OK" ;;
          *) echo "WRONG_KERNEL: $K"; exit 1 ;;
        esac
        """,
        requiresUserFile: false
    ),
    FlowStep(
        id: "prepare",
        title: "2 · 前置设置",
        detail: "关闭 adb 超时与安装校验，清掉旧端口转发。保持屏幕常亮，整套流程过程中不要锁屏/操作平板。",
        command: """
        adb shell settings put global adb_timeout 0
        adb shell settings put global package_verifier_enable 0
        adb forward --remove tcp:14444 >/dev/null 2>&1 || true
        echo "已下发前置设置"
        """,
        requiresUserFile: false
    ),
    FlowStep(
        id: "push",
        title: "3 · 推送载荷",
        detail: "推送 17.2.14.1 (g817ec2b) 的 CVE-2026-143466 载荷：uar143466 利用程序、root payload、gate loader 和 mac_17214.py。",
        command: """
        adb push "{{PAYLOAD}}/." /data/local/tmp/
        adb shell 'cd /data/local/tmp && chmod 755 cve143466_x cve143466_p exploit-vivo301'
        adb shell 'ls -la /data/local/tmp/cve143466_x /data/local/tmp/cve143466_p /data/local/tmp/exploit-vivo301'
        """,
        requiresUserFile: true
    ),
    FlowStep(
        id: "trigger",
        title: "4 · 触发提权（CVE-2026-143466）",
        detail: "CVE-2026-143466（IPv6 socket UAF）。等开机满 60 秒后启动 cve143466_x，等 PWN_SUCCESS 后会在 127.0.0.1:14444 开一个 root shell。约 1–3 分钟；一次开机只能试一次。",
        command: """
        python3 "{{PAYLOAD}}/mac_17214.py" exploit "{{ADB}}"
        """,
        requiresUserFile: false
    ),
    FlowStep(
        id: "activate",
        title: "5 · 加载 KernelSU（gate loader）",
        detail: "通过 127.0.0.1:14444 的 root shell 运行 gate loader，加载官方 KernelSU 3.3.2 (uapi 7) 模块。约 40 秒；之后确认 kernelsu Live 且 su -c id = uid 0。",
        command: """
        python3 "{{PAYLOAD}}/mac_17214.py" handoff "{{ADB}}"
        """,
        requiresUserFile: false
    ),
    FlowStep(
        id: "verify",
        title: "6 · 结果验证",
        detail: "验证 su 是否可用、uid 是否为 0，并查看 KernelSU 与内核模块。重启后临时权限会失效，属预期行为。",
        command: """
        echo "--- id ---"
        adb shell 'su -c id'
        echo "--- KernelSU info ---"
        adb shell 'su -c "/data/adb/ksud debug info"'
        echo "--- 内核模块 ---"
        adb shell 'grep -i kernelsu /proc/modules'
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
