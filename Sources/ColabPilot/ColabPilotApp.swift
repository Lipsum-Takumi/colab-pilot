import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Keep the app & local 127.0.0.1:11435/v1 gateway alive in the macOS menu bar when main window is closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }
}

@main
struct ColabPilotApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var vm = AppViewModel()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Colab Pilot", id: "main") {
            ZStack(alignment: .top) {
                if vm.isShowingWizard {
                    WizardView(vm: vm)
                        .transition(.opacity)
                } else {
                    WorkspaceView(vm: vm)
                        .transition(.opacity)
                }

                ToastOverlayView(toast: vm.activeToast)
            }
            .frame(minWidth: 920, minHeight: 620)
            .background(DSHPalette.canvasBg)
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .defaultSize(width: 1060, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建对话") {
                    vm.isShowingWizard = false
                    vm.createNewThread()
                }
                .keyboardShortcut("n", modifiers: [.command])

                Button("打开部署向导…") {
                    vm.isShowingWizard = true
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])

                Divider()

                Button("仅停止远端进程（保留机器）") {
                    vm.stopRemoteProcessesOnly()
                }
                .disabled(!vm.hasStoppableRemoteState || vm.isStopping)

                Button("停止并释放 Colab 算力（停止计费）") {
                    vm.stopAndReleaseRuntime()
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .disabled(!vm.hasStoppableRemoteState || vm.isStopping)
            }
        }

        MenuBarExtra {
            VStack(alignment: .leading, spacing: 6) {
                if vm.isStopping {
                    Text("状态：正在停止远端算力…")
                } else if vm.runtimeWasReleased {
                    Text("状态：远端算力已释放（已停止计费）")
                } else if let gpu = vm.gpuInfo {
                    Text("GPU：\(gpu.name) (\(gpu.usedGiBString)/\(gpu.totalGiBString))")
                } else if !vm.activeTunnelURL.isEmpty {
                    Text("状态：远端算力隧道在线")
                } else {
                    Text("状态：未连接 Colab 算力")
                }

                Text("本机网关：\(vm.localBaseURL)")

                Divider()

                Button("复制本机 OpenAI 接口地址") {
                    vm.copyToPasteboard(vm.localBaseURL, label: "已复制 \(vm.localBaseURL)")
                }

                Button("打开主窗口") {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                }

                Button("打开开机部署向导…") {
                    vm.isShowingWizard = true
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                }

                Divider()

                Button("仅停止远端进程（保留机器）") {
                    vm.stopRemoteProcessesOnly()
                }
                .disabled(!vm.hasStoppableRemoteState || vm.isStopping)

                Button("停止并释放 Colab 算力（停止计费）") {
                    vm.stopAndReleaseRuntime()
                }
                .disabled(!vm.hasStoppableRemoteState || vm.isStopping)

                Divider()

                Button("退出 Colab Pilot") {
                    NSApp.terminate(nil)
                }
                .keyboardShortcut("q")
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: vm.activeTunnelURL.isEmpty ? "cpu" : "cpu.fill")
            }
        }
    }
}
