import SwiftUI
import Network
import Foundation

@main
struct HP1020PrinterUtilityApp: App {
    var body: some Scene {
        WindowGroup {
            PrinterSetupView()
                .frame(minWidth: 460, minHeight: 360)
        }
        .windowResizability(.contentSize)
    }
}

struct PrinterSetupView: View {
    @AppStorage("lastPrinterHost") private var host = ""
    @AppStorage("lastPrinterPort") private var port = "9100"
    @State private var status = "输入网络打印服务器的 IP 地址，然后测试连接。"
    @State private var connectionPassed = false
    @State private var busy = false

    private var validPort: UInt16? {
        guard let value = UInt16(port), value > 0 else { return nil }
        return value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "printer.fill")
                    .font(.system(size: 34))
                VStack(alignment: .leading, spacing: 3) {
                    Text("HP1020 Printer Utility").font(.title2.weight(.semibold))
                    Text("HP LaserJet 1020 / 1020 Plus · 版本 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "未知")").foregroundStyle(.secondary)
                }
            }
            Form {
                TextField("打印服务器 IP 地址", text: $host)
                    .onChange(of: host) { _ in connectionPassed = false }
                TextField("RAW TCP 端口", text: $port)
                    .onChange(of: port) { _ in connectionPassed = false }
            }
            HStack {
                Button("测试连接") { Task { await testConnection() } }
                    .disabled(busy || host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || validPort == nil)
                Spacer()
                Button {
                    Task { await saveAndAddPrinter() }
                } label: {
                    if busy { ProgressView().controlSize(.small) }
                    else { Text("保存并添加到 macOS") }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(busy || !connectionPassed)
            }
            HStack {
                Button("重新初始化打印机") { Task { await reinitializePrinter() } }
                    .disabled(busy)
                Text("打印机断电重启或固件状态异常后使用。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Divider()
            Label(status, systemImage: connectionPassed ? "checkmark.circle.fill" : "info.circle")
                .foregroundStyle(connectionPassed ? Color.green : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("安装程序不会预设打印机 IP。以后地址变更时，在这里修改并重新保存即可，无需重新安装。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(24)
        .onChange(of: host) { _ in status = "地址已修改，请重新测试连接。" }
    }

    @MainActor
    private func testConnection() async {
        guard let portValue = validPort else {
            status = "端口必须是 1–65535 之间的数字。"
            connectionPassed = false
            return
        }
        let target = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            status = "请输入打印服务器 IP 地址。"
            connectionPassed = false
            return
        }
        busy = true
        connectionPassed = false
        status = "正在测试 \(target):\(portValue)…"
        let result = await Self.canConnect(host: target, port: portValue)
        busy = false
        connectionPassed = result
        status = result
            ? "连接成功。可以保存配置并添加 macOS 打印机。"
            : "连接失败。请检查 IP、端口、打印服务器电源和网络。"
    }

    private static func canConnect(host: String, port: UInt16) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let connection = NWConnection(
                host: NWEndpoint.Host(host),
                port: NWEndpoint.Port(rawValue: port)!,
                using: .tcp
            )
            let lock = NSLock()
            var completed = false
            let finish: (Bool) -> Void = { success in
                lock.lock()
                let shouldResume = !completed
                completed = true
                lock.unlock()
                guard shouldResume else { return }
                connection.cancel()
                continuation.resume(returning: success)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .cancelled: finish(false)
                default: break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + 6) { finish(false) }
        }
    }

    @MainActor
    private func saveAndAddPrinter() async {
        guard connectionPassed, validPort != nil else { return }
        busy = true
        status = "正在请求管理员授权并配置打印机…"
        let target = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let portValue = port
        let result = await Task.detached(priority: .userInitiated) {
            Self.runPrivilegedConfigurator(host: target, port: portValue)
        }.value
        busy = false
        if result.success {
            host = target
            port = portValue
            status = "配置成功。HP LaserJet 1020 Plus 已添加到 macOS 打印机列表。"
            connectionPassed = true
        } else {
            status = result.message
            connectionPassed = false
        }
    }

    @MainActor
    private func reinitializePrinter() async {
        busy = true
        status = "正在请求后台服务重新加载打印机固件（约需 5 秒）…"
        let result = await Task.detached(priority: .userInitiated) { Self.runPrivilegedInitializer() }.value
        busy = false
        status = result.message
        if !result.success { connectionPassed = false }
    }

    nonisolated private static func runPrivilegedInitializer() -> (success: Bool, message: String) {
        let script = """
        on run
            set helperPath to "/Library/Printers/HP1020Printer/bin/initialize-printer"
            do shell script helperPath with administrator privileges
        end run
        """
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = output
        process.standardError = output
        do {
            try process.run()
            process.waitUntilExit()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if process.terminationStatus == 0 { return (true, message.isEmpty ? "打印机固件已重新初始化。" : message) }
            return (false, message.isEmpty ? "重新初始化失败。请确认后台服务正在运行并已配置打印机。" : message)
        } catch {
            return (false, "无法启动系统授权程序：\(error.localizedDescription)")
        }
    }

    nonisolated private static func runPrivilegedConfigurator(host: String, port: String) -> (success: Bool, message: String) {
        let script = """
        on run argv
            set helperPath to "/Library/Printers/HP1020Printer/bin/configure-network-printer"
            set hostArg to quoted form of (item 1 of argv)
            set portArg to quoted form of (item 2 of argv)
            do shell script (helperPath & " " & hostArg & " " & portArg) with administrator privileges
        end run
        """
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script, host, port]
        process.standardOutput = output
        process.standardError = output
        do {
            try process.run()
            process.waitUntilExit()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if process.terminationStatus == 0 {
                return (true, message.isEmpty ? "打印机配置成功。" : message)
            }
            return (false, message.isEmpty ? "配置未完成。请检查管理员授权或系统日志。" : message)
        } catch {
            return (false, "无法启动系统授权程序：\(error.localizedDescription)")
        }
    }
}
