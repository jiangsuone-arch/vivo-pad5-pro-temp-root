import SwiftUI
import UniformTypeIdentifiers

enum SidebarItem: String, CaseIterable, Identifiable {
    case flow, log, settings
    var id: String { rawValue }

    var label: String {
        switch self {
        case .flow: return "提权流程"
        case .log: return "执行日志"
        case .settings: return "设置"
        }
    }
    var symbol: String {
        switch self {
        case .flow: return "list.number"
        case .log: return "doc.plaintext"
        case .settings: return "gearshape"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var engine: CommandEngine
    @State private var selection: SidebarItem? = .flow

    var body: some View {
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $selection) { item in
                NavigationLink(value: item) {
                    Label(item.label, systemImage: item.symbol)
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("vivo临时root")
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("vivo / iQOO 天玑提权命令编排器")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("载荷自备 · 不内置漏洞代码")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(12)
            }
        } detail: {
            Group {
                switch selection {
                case .flow: FlowView()
                case .log: LogView()
                case .settings: SettingsView()
                case nil: Text("请选择左侧项目").foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - 流程页
struct FlowView: View {
    @EnvironmentObject var engine: CommandEngine
    @State private var showPayloadPicker = false

    var body: some View {
        VStack(spacing: 0) {
            // 顶部说明
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 3) {
                    Text("只做命令编排，不内置任何漏洞载荷")
                        .font(.subheadline.weight(.semibold))
                    Text("载荷需自行准备并指定路径。提权仅对自有设备使用；失败可能导致重启或系统异常，操作前请备份。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(14)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))

            Divider()

            // 载荷栏
            HStack {
                Label("载荷文件", systemImage: "doc.badge.gearshape")
                    .font(.subheadline.weight(.medium))
                Text(engine.payloadPath.isEmpty ? "未选择" : (engine.payloadPath as NSString).lastPathComponent)
                    .font(.caption)
                    .foregroundStyle(engine.payloadPath.isEmpty ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("选择…") { showPayloadPicker = true }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            // 步骤列表
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(engine.steps) { step in
                        StepCard(step: step)
                    }
                }
                .padding(16)
            }

            Divider()

            // 底部操作栏
            HStack {
                Button {
                    Task { await engine.refreshDeviceInfo() }
                } label: {
                    Label("读取设备信息", systemImage: "arrow.clockwise")
                }
                .disabled(engine.isRunning)

                Spacer()

                Button("恢复默认流程") {
                    engine.resetFlow()
                }
                .disabled(engine.isRunning)

                Button {
                    Task { await engine.runAll() }
                } label: {
                    Label(engine.isRunning ? "执行中…" : "顺序执行全部", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(engine.isRunning)
            }
            .padding(14)
        }
        .navigationTitle("提权流程")
        .fileImporter(
            isPresented: $showPayloadPicker,
            allowedContentTypes: [.data, .item],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    engine.payloadPath = url.path
                    engine.savePrefs()
                    engine.log(.info, "已选择载荷：\(url.lastPathComponent)")
                }
            case .failure(let err):
                engine.log(.failure, "选择文件失败：\(err.localizedDescription)")
            }
        }
    }
}

struct StepCard: View {
    @EnvironmentObject var engine: CommandEngine
    let step: FlowStep

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: step.state.symbol)
                    .foregroundStyle(stateColor)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 3) {
                    Text(step.title)
                        .font(.headline)
                    Text(step.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button {
                    Task { await engine.runStep(step) }
                } label: {
                    Label("运行", systemImage: "play")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(engine.isRunning)
            }

            // 命令预览
            Text(engine.resolved(step.command))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 6))

            if !step.output.isEmpty {
                Text(step.output)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.2), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(.quaternary, lineWidth: 1)
        }
    }

    private var stateColor: Color {
        switch step.state {
        case .pending: return .secondary
        case .running: return .accentColor
        case .success: return .green
        case .failed: return .red
        case .skipped: return .orange
        }
    }
}

// MARK: - 日志页
struct LogView: View {
    @EnvironmentObject var engine: CommandEngine
    @State private var searchText = ""

    var filtered: [LogEntry] {
        if searchText.isEmpty { return engine.logs }
        return engine.logs.filter { $0.message.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(filtered) { entry in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: entry.level.symbol)
                                .foregroundStyle(color(for: entry.level))
                                .frame(width: 18)
                            Text(timeString(entry.timestamp))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.tertiary)
                            Text(entry.message)
                                .font(.system(size: 12, design: .monospaced))
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                        }
                        .padding(.vertical, 2)
                        .padding(.horizontal, 12)
                    }
                }
                .padding(.vertical, 8)
            }
            .searchable(text: $searchText, prompt: "过滤日志")

            Divider()

            HStack {
                if !engine.deviceInfo.isEmpty {
                    Button("查看设备快照") {
                        engine.log(.info, "--- 设备快照 ---\n\(engine.deviceInfo)")
                    }
                }
                Spacer()
                Button("清空") { engine.clearLogs() }
                Button("导出日志") { engine.showLogExporter = true }
                    .buttonStyle(.borderedProminent)
            }
            .padding(12)
        }
        .navigationTitle("执行日志")
        .fileExporter(
            isPresented: $engine.showLogExporter,
            document: LogDocument(text: engine.logText),
            contentType: .plainText,
            defaultFilename: "vivo临时root-\(dateTag).log"
        ) { _ in }
    }

    private var dateTag: String {
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date())
    }

    private func timeString(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        return f.string(from: d)
    }

    private func color(for level: LogLevel) -> Color {
        switch level {
        case .info: return .secondary
        case .command: return .accentColor
        case .stdout: return .primary
        case .stderr: return .orange
        case .success: return .green
        case .failure: return .red
        case .warning: return .orange
        }
    }
}

struct LogDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text: String

    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

// MARK: - 设置页
struct SettingsView: View {
    @EnvironmentObject var engine: CommandEngine
    @State private var showADBPicker = false

    var body: some View {
        Form {
            Section("路径") {
                HStack {
                    TextField("adb 路径", text: $engine.adbPath)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                    Button("定位…") { showADBPicker = true }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button("自动检测") {
                        if let p = CommandRunner.findADB() {
                            engine.adbPath = p
                            engine.log(.success, "已定位 adb：\(p)")
                        } else {
                            engine.log(.warning, "未找到 adb，请先安装：brew install android-platform-tools")
                        }
                        engine.savePrefs()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Text("GUI 应用不继承 Shell 的 PATH，必须填绝对路径。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("关于") {
                LabeledContent("用途") {
                    Text("vivo / iQOO 天玑机型命令编排与日志诊断")
                }
                LabeledContent("载荷") {
                    Text("不内置，由用户自行提供")
                }
                LabeledContent("风险") {
                    Text("临时权限重启失效；可能内核崩溃/重启；仅用于自有设备")
                }
                LabeledContent("GitHub 项目") {
                    Link("github.com/jiangsuone-arch/vivo-pad5-pro-temp-root",
                         destination: URL(string: "https://github.com/jiangsuone-arch/vivo-pad5-pro-temp-root")!)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                }
                LabeledContent("适配机型") {
                    Text("vivo Pad5 Pro · PA2573 / DPD2429 · 17.2.13.1 (d489)")
                }
                LabeledContent("KernelSU") {
                    Text("LKM 越狱模式 · Manager v3.3.2 (32767-7) · UAPI 7")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("设置")
        .fileImporter(
            isPresented: $showADBPicker,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                engine.adbPath = url.path
                engine.savePrefs()
            }
        }
    }
}
