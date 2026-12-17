import SwiftUI
import AppKit

@MainActor
final class AppViewModel: ObservableObject {
    // MARK: - Navigation & Wizard State
    @Published var isShowingWizard: Bool = true
    @Published var wizardStep: WizardStep = .connect
    @Published var isWaitingForColabHandshake: Bool = false
    @Published var isProbingHardware: Bool = false
    @Published var hardwareNotice: String = ""

    // MARK: - Runtime & Gateway State
    @Published var isMCPConnected: Bool = false {
        didSet { syncPilotStatusToGateway() }
    }
    @Published var gpuInfo: GPUInfo? = nil
    @Published var activeTunnelURL: String = ""
    @Published var deployedModelTag: String = ""
    @Published var isGatewayListening: Bool = false
    @Published var isStopping: Bool = false {
        didSet { syncPilotStatusToGateway() }
    }
    @Published var runtimeWasReleased: Bool = false {
        didSet { syncPilotStatusToGateway() }
    }

    // MARK: - User Configuration (Persisted)
    @Published var notebookURL: String {
        didSet { UserDefaults.standard.set(notebookURL, forKey: "cp.notebookURL") }
    }
    @Published var selectedPresetID: String {
        didSet { UserDefaults.standard.set(selectedPresetID, forKey: "cp.selectedPresetID") }
    }
    @Published var customModelTag: String {
        didSet { UserDefaults.standard.set(customModelTag, forKey: "cp.customModelTag") }
    }
    @Published var contextLength: Int {
        didSet { UserDefaults.standard.set(contextLength, forKey: "cp.contextLength") }
    }
    @Published var gatewayPort: Int {
        didSet { UserDefaults.standard.set(gatewayPort, forKey: "cp.gatewayPort") }
    }
    @Published var systemPrompt: String {
        didSet { UserDefaults.standard.set(systemPrompt, forKey: "cp.systemPrompt") }
    }
    @Published var temperature: Double {
        didSet { UserDefaults.standard.set(temperature, forKey: "cp.temperature") }
    }
    @Published var maxTokens: Int {
        didSet { UserDefaults.standard.set(maxTokens, forKey: "cp.maxTokens") }
    }
    @Published var manualUpstreamURL: String = ""

    // MARK: - Deployment Pipeline State
    @Published var isDeploying: Bool = false {
        didSet { syncPilotStatusToGateway() }
    }
    @Published var deploymentFinished: Bool = false
    @Published var pipelineStages: [PipelineStage] = AppViewModel.defaultStages()
    @Published var runtimeLogs: [String] = []
    @Published var showInspectorDrawer: Bool = false

    // MARK: - Chat State
    @Published var threads: [ChatThread] = []
    @Published var selectedThreadID: UUID? = nil
    @Published var composerText: String = ""
    @Published var isStreamingChat: Bool = false

    // MARK: - Global App-Wide Toast (DSH Overlay Standard)
    @Published var activeToast: ToastItem? = nil
    private var toastDismissTask: Task<Void, Never>? = nil

    // MARK: - Services
    let mcpBridge = ColabMCPBridge()
    let gatewayServer = LocalGatewayServer()

    private var deployTask: Task<Void, Never>? = nil
    private var chatTask: Task<Void, Never>? = nil
    private var telemetryTask: Task<Void, Never>? = nil

    var effectiveModelTag: String {
        if selectedPresetID == "custom" {
            return customModelTag.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ModelPreset.presets.first(where: { $0.id == selectedPresetID })?.ollamaTag
            ?? ModelPreset.presets[0].ollamaTag
    }

    var selectedPreset: ModelPreset {
        ModelPreset.presets.first(where: { $0.id == selectedPresetID }) ?? ModelPreset.presets[0]
    }

    var localBaseURL: String {
        "http://127.0.0.1:\(gatewayPort)/v1"
    }

    var currentHandshakeURLString: String {
        mcpBridge.buildHandshakeURL(baseNotebookURL: notebookURL)?.absoluteString ?? ""
    }

    var currentThreadIndex: Int? {
        guard let id = selectedThreadID else { return threads.indices.first }
        return threads.firstIndex(where: { $0.id == id })
    }

    var hasStoppableRemoteState: Bool {
        (isDeploying || !activeTunnelURL.isEmpty || isMCPConnected || gpuInfo != nil) && !runtimeWasReleased
    }

    private func syncPilotStatusToGateway() {
        gatewayServer.updatePilotStatus(
            mcpConnected: isMCPConnected,
            isDeploying: isDeploying,
            isStopping: isStopping,
            runtimeReleased: runtimeWasReleased
        )
    }

    init() {
        let d = UserDefaults.standard
        self.notebookURL = d.string(forKey: "cp.notebookURL") ?? "https://colab.research.google.com/notebooks/empty.ipynb"
        self.selectedPresetID = d.string(forKey: "cp.selectedPresetID") ?? "qwen4-35b-q8"
        self.customModelTag = d.string(forKey: "cp.customModelTag") ?? "hf.co/OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF:Q8_0"
        let savedCtx = d.integer(forKey: "cp.contextLength")
        self.contextLength = savedCtx > 0 ? savedCtx : 16384
        let savedPort = d.integer(forKey: "cp.gatewayPort")
        self.gatewayPort = savedPort > 0 ? savedPort : 11435
        self.systemPrompt = d.string(forKey: "cp.systemPrompt") ?? ""
        self.temperature = d.object(forKey: "cp.temperature") != nil ? d.double(forKey: "cp.temperature") : 0.7
        let savedMax = d.integer(forKey: "cp.maxTokens")
        self.maxTokens = savedMax > 0 ? savedMax : 2048

        loadThreads()
        wireServices()

        Task {
            await bootstrapNetworkServices()
        }
    }

    static func defaultStages() -> [PipelineStage] {
        [
            PipelineStage(id: "ollama", title: "安装并启动 Ollama 推理引擎（开启 CORS 与常驻显存）", status: .pending),
            PipelineStage(id: "pull", title: "拉取并校验模型权重", status: .pending),
            PipelineStage(id: "warmup", title: "显存预热与 100% GPU 加载核验", status: .pending),
            PipelineStage(id: "tunnel", title: "建立 Cloudflare 隧道并绑定本机固定网关", status: .pending)
        ]
    }

    private func wireServices() {
        mcpBridge.onLog = { [weak self] line in
            Task { @MainActor in
                self?.appendLog(line)
            }
        }
        gatewayServer.onLog = { [weak self] line in
            Task { @MainActor in
                self?.appendLog(line)
            }
        }
        mcpBridge.onConnectionChanged = { [weak self] connected in
            Task { @MainActor in
                guard let self = self else { return }
                self.isMCPConnected = connected
                if connected {
                    self.isWaitingForColabHandshake = false
                    self.runtimeWasReleased = false
                    self.showToast("已连接 Colab 会话，正在检测 GPU 硬件", isError: false)
                    await self.probeHardware()
                } else {
                    self.appendLog("Colab 页面连接已断开")
                }
            }
        }
        gatewayServer.onStopRequested = { [weak self] releaseRuntime in
            guard let self = self else { return ["ok": false, "error": "AppViewModel released"] }
            let outcome = await self.performRemoteStop(releaseRuntime: releaseRuntime)
            return [
                "ok": outcome.ok,
                "releaseRuntime": releaseRuntime,
                "detail": outcome.detail
            ]
        }
        gatewayServer.onConnectRequested = { [weak self] requestedNotebookURL in
            guard let self = self else { return ["ok": false, "error": "AppViewModel released"] }
            return await self.triggerBrowserHandshake(overrideNotebookURL: requestedNotebookURL)
        }
    }

    func bootstrapNetworkServices() async {
        do {
            _ = try await mcpBridge.startServer()
        } catch {
            appendLog("MCP 监听启动失败：\(error.localizedDescription)")
        }
        await restartLocalGateway()
    }

    func restartLocalGateway() async {
        do {
            let p = UInt16(clamping: gatewayPort)
            _ = try await gatewayServer.start(port: p)
            isGatewayListening = true
            gatewayServer.updateUpstream(
                tunnelURL: activeTunnelURL,
                modelTag: deployedModelTag.isEmpty ? effectiveModelTag : deployedModelTag,
                gpuName: gpuInfo?.name ?? ""
            )
        } catch {
            isGatewayListening = false
            appendLog("本机网关启动失败：\(error.localizedDescription)")
            showToast("本机端口 \(gatewayPort) 被占用，可在设置中更换端口", isError: true)
        }
    }

    func appendLog(_ line: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let stamped = "[\(formatter.string(from: Date()))] \(line)"
        runtimeLogs.append(stamped)
        if runtimeLogs.count > 400 {
            runtimeLogs.removeFirst(runtimeLogs.count - 400)
        }
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastDismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.18)) {
            activeToast = ToastItem(message: message, isError: isError)
        }
        toastDismissTask = Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.18)) {
                activeToast = nil
            }
        }
    }

    func copyToPasteboard(_ text: String, label: String = "已复制到剪贴板") {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showToast(label, isError: false)
    }

    // MARK: - Step 1: Connect Colab & Probe Hardware

    func openColabInBrowser() {
        Task {
            _ = await triggerBrowserHandshake(overrideNotebookURL: nil)
        }
    }

    func triggerBrowserHandshake(overrideNotebookURL: String?) async -> [String: Any] {
        if let customURL = overrideNotebookURL?.trimmingCharacters(in: .whitespacesAndNewlines), !customURL.isEmpty {
            self.notebookURL = customURL
        }
        do {
            _ = try await mcpBridge.startServer()
            guard let url = mcpBridge.buildHandshakeURL(baseNotebookURL: notebookURL) else {
                showToast("笔记本 URL 格式无效，请检查后重试", isError: true)
                return ["ok": false, "error": "Invalid notebook URL"]
            }
            runtimeWasReleased = false
            isWaitingForColabHandshake = true
            hardwareNotice = ""
            NSWorkspace.shared.open(url)
            appendLog("已在浏览器打开 Colab 握手链接")
            return ["ok": true, "notebookURL": notebookURL, "mcpPort": Int(mcpBridge.port)]
        } catch {
            showToast(error.localizedDescription, isError: true)
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    func cancelColabWaiting() {
        isWaitingForColabHandshake = false
    }

    func probeHardware() async {
        guard isMCPConnected else {
            showToast("请先连接 Colab 页面", isError: true)
            return
        }
        runtimeWasReleased = false
        isProbingHardware = true
        hardwareNotice = ""
        defer { isProbingHardware = false }

        let probeScript = """
        import subprocess, shutil
        if not shutil.which("nvidia-smi"):
            print("NO_GPU")
        else:
            r = subprocess.run(
                ["nvidia-smi", "--query-gpu=name,memory.used,memory.total", "--format=csv,noheader,nounits"],
                capture_output=True, text=True
            )
            if r.returncode != 0 or not r.stdout.strip():
                print("NO_GPU")
            else:
                print("GPU_OK|" + r.stdout.strip().splitlines()[0])
        """

        do {
            let out = try await mcpBridge.executePython(slotKey: "hw_probe", code: probeScript, timeoutSeconds: 90)
            let line = out.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("GPU_OK|") {
                let payload = String(line.dropFirst("GPU_OK|".count))
                let cols = payload.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                if cols.count >= 3 {
                    let name = cols[0]
                    let used = Int(Double(cols[1]) ?? 0)
                    let total = Int(Double(cols[2]) ?? 0)
                    let info = GPUInfo(name: name, memoryUsedMiB: used, memoryTotalMiB: total)
                    self.gpuInfo = info
                    gatewayServer.updateUpstream(
                        tunnelURL: activeTunnelURL,
                        modelTag: deployedModelTag.isEmpty ? effectiveModelTag : deployedModelTag,
                        gpuName: info.name
                    )
                    appendLog("检测到 GPU：\(name) (\(used) / \(total) MiB)")
                    if !info.meets40GB {
                        hardwareNotice = "当前显存为 \(info.totalGiBString)（低于 40 GB）；若需部署 Qwen4-35B，请在 Colab 菜单切换为 A100 / H100 后点“重新检测硬件”"
                    } else {
                        hardwareNotice = ""
                    }
                    return
                }
            }
            self.gpuInfo = nil
            self.hardwareNotice = "当前运行时未分配 GPU（CPU 模式）；请在 Colab 顶部菜单点「代码执行程序 → 更改运行时类型 → 选 A100 / H100」并保存，再点“重新检测硬件”"
            appendLog("当前 Colab 运行时未检测到 GPU")
        } catch {
            self.hardwareNotice = "硬件检测失败：\(error.localizedDescription)"
            appendLog("硬件检测失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Step 3: Automated 4-Stage Deployment Pipeline

    func startAutomatedDeployment() {
        let modelTag = effectiveModelTag
        guard !modelTag.isEmpty else {
            showToast("请先填写有效的模型名称", isError: true)
            return
        }
        guard isMCPConnected else {
            showToast("Colab 会话未连接，请先返回第一步连接", isError: true)
            return
        }

        deployTask?.cancel()
        runtimeWasReleased = false
        pipelineStages = Self.defaultStages()
        deploymentFinished = false
        isDeploying = true
        wizardStep = .deploy

        let ctxLen = contextLength

        deployTask = Task {
            do {
                // Stage 1: Install & launch Ollama server with CORS
                updateStage("ollama", status: .running(detail: "正在检查并安装 zstd 与 Ollama 服务端…", progress: nil))
                let installOllamaPy = """
                import subprocess, shutil, os, time, urllib.request

                if not shutil.which("ollama"):
                    subprocess.run("sudo apt-get update -qq && sudo apt-get install -y -qq zstd pciutils > /dev/null 2>&1", shell=True)
                    subprocess.run("curl -fsSL https://ollama.com/install.sh | sh > /content/ollama_install.log 2>&1", shell=True, check=True)

                subprocess.run(["pkill", "-f", "ollama serve"])
                time.sleep(2)

                env = dict(
                    os.environ,
                    OLLAMA_HOST="0.0.0.0:11434",
                    OLLAMA_ORIGINS="*",
                    OLLAMA_KEEP_ALIVE="-1",
                    OLLAMA_CONTEXT_LENGTH="\(ctxLen)"
                )
                subprocess.Popen(
                    ["ollama", "serve"],
                    env=env,
                    stdout=open("/content/ollama.log", "w"),
                    stderr=subprocess.STDOUT,
                    start_new_session=True
                )

                ready = False
                for _ in range(15):
                    time.sleep(1)
                    try:
                        with urllib.request.urlopen("http://127.0.0.1:11434/api/version", timeout=2) as resp:
                            ver = resp.read().decode()
                            print("OLLAMA_READY|" + ver)
                            ready = True
                            break
                    except Exception:
                        pass
                if not ready:
                    raise RuntimeError("Ollama 服务未在 15 秒内就绪")
                """
                let ollamaOut = try await mcpBridge.executePython(slotKey: "deploy_step", code: installOllamaPy, timeoutSeconds: 150)
                try Task.checkCancellation()
                appendLog("Ollama 就绪：\(ollamaOut.trimmingCharacters(in: .whitespacesAndNewlines))")
                updateStage("ollama", status: .done(summary: "服务已启动（端口 11434 · 上下文 \(ctxLen) · CORS 已放行）"))

                // Stage 2: Pull model in background & poll progress
                updateStage("pull", status: .running(detail: "正在初始化拉取 \(modelTag)…", progress: 0.01))
                let escapedModel = modelTag.replacingOccurrences(of: "\"", with: "")
                let startPullPy = """
                import subprocess, os
                for f in ["/content/pull.log", "/content/pull.rc"]:
                    if os.path.exists(f):
                        os.remove(f)
                cmd = f'ollama pull "\(escapedModel)" > /content/pull.log 2>&1; echo $? > /content/pull.rc'
                subprocess.Popen(["bash", "-c", cmd], start_new_session=True)
                print("PULL_STARTED")
                """
                _ = try await mcpBridge.executePython(slotKey: "deploy_step", code: startPullPy, timeoutSeconds: 45)

                let pollPullPy = """
                import os, re
                rc = open("/content/pull.rc").read().strip() if os.path.exists("/content/pull.rc") else "RUNNING"
                tail = ""
                if os.path.exists("/content/pull.log"):
                    with open("/content/pull.log", "rb") as f:
                        f.seek(0, os.SEEK_END)
                        sz = f.tell()
                        f.seek(max(0, sz - 1200))
                        tail = f.read().decode("utf-8", errors="ignore")
                clean = re.sub(r'\\x1b(?:[@-Z\\\\-_]|\\[[0-?]*[ -/]*[@-~])', '', tail)
                lines = [ln.strip() for ln in re.split(r'[\\r\\n]+', clean) if ln.strip()]
                last_line = lines[-1] if lines else "正在连接镜像源…"
                print(f"RC={rc}|LINE={last_line}")
                """

                while true {
                    try Task.checkCancellation()
                    try await Task.sleep(nanoseconds: 4_000_000_000)
                    let statusRaw = try await mcpBridge.executePython(slotKey: "deploy_poll", code: pollPullPy, timeoutSeconds: 45)
                    let trimmed = statusRaw.trimmingCharacters(in: .whitespacesAndNewlines)
                    let (rc, line) = Self.parsePullStatus(trimmed)
                    let pct = Self.extractPercent(from: line)
                    updateStage("pull", status: .running(detail: line, progress: pct))

                    if rc == "0" {
                        appendLog("模型权重拉取完成：\(modelTag)")
                        updateStage("pull", status: .done(summary: "\(modelTag) 校验通过"))
                        break
                    } else if rc != "RUNNING" {
                        throw ColabMCPError.cellExecutionError("拉取模型失败（退出码 \(rc)）：\(line)")
                    }
                }

                // Stage 3: GPU Warmup & VRAM check
                updateStage("warmup", status: .running(detail: "正在将权重加载至 GPU 显存并预热…", progress: nil))
                let startWarmPy = """
                import subprocess, os, json
                for f in ["/content/warm.out", "/content/warm.rc"]:
                    if os.path.exists(f):
                        os.remove(f)
                payload = json.dumps({"model": "\(escapedModel)", "prompt": "hi", "stream": False})
                cmd = f"curl -sS http://127.0.0.1:11434/api/generate -d '{payload}' > /content/warm.out 2>&1; echo $? > /content/warm.rc"
                subprocess.Popen(["bash", "-c", cmd], start_new_session=True)
                print("WARM_STARTED")
                """
                _ = try await mcpBridge.executePython(slotKey: "deploy_step", code: startWarmPy, timeoutSeconds: 45)

                let pollWarmPy = """
                import os, subprocess
                rc = open("/content/warm.rc").read().strip() if os.path.exists("/content/warm.rc") else "RUNNING"
                ps = subprocess.run(["ollama", "ps"], capture_output=True, text=True).stdout.strip()
                smi = subprocess.run(
                    ["nvidia-smi", "--query-gpu=name,memory.used,memory.total", "--format=csv,noheader,nounits"],
                    capture_output=True, text=True
                ).stdout.strip()
                print(f"RC={rc}\\nPS={ps}\\nSMI={smi}")
                """

                var warmupSummary = "模型已常驻 GPU 显存"
                while true {
                    try Task.checkCancellation()
                    try await Task.sleep(nanoseconds: 4_000_000_000)
                    let wOut = try await mcpBridge.executePython(slotKey: "deploy_poll", code: pollWarmPy, timeoutSeconds: 45)
                    var rc = "RUNNING"
                    var smiLine = ""
                    for ln in wOut.components(separatedBy: "\n") {
                        if ln.hasPrefix("RC=") { rc = String(ln.dropFirst(3)).trimmingCharacters(in: .whitespaces) }
                        if ln.hasPrefix("SMI=") { smiLine = String(ln.dropFirst(4)).trimmingCharacters(in: .whitespaces) }
                    }
                    if !smiLine.isEmpty {
                        let cols = smiLine.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                        if cols.count >= 3 {
                            let info = GPUInfo(
                                name: cols[0],
                                memoryUsedMiB: Int(Double(cols[1]) ?? 0),
                                memoryTotalMiB: Int(Double(cols[2]) ?? 0)
                            )
                            self.gpuInfo = info
                            updateStage("warmup", status: .running(detail: "显存已加载 \(info.usedGiBString) / \(info.totalGiBString)…", progress: nil))
                            warmupSummary = "\(info.name) · 显存占用 \(info.usedGiBString) / \(info.totalGiBString)"
                        }
                    }
                    if rc == "0" {
                        updateStage("warmup", status: .done(summary: warmupSummary))
                        appendLog("模型预热完成：\(warmupSummary)")
                        break
                    } else if rc != "RUNNING" {
                        throw ColabMCPError.cellExecutionError("模型预热请求失败（退出码 \(rc)）")
                    }
                }

                // Stage 4: Start cloudflared & bind local gateway
                updateStage("tunnel", status: .running(detail: "正在拉起 Cloudflare 临时隧道…", progress: nil))
                let tunnelPy = """
                import subprocess, os, time, re

                if not os.path.exists("/content/cloudflared"):
                    subprocess.run(
                        "wget -q https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 -O /content/cloudflared && chmod +x /content/cloudflared",
                        shell=True, check=True
                    )

                subprocess.run(["pkill", "-f", "cloudflared tunnel"])
                time.sleep(1)

                subprocess.Popen(
                    ["/content/cloudflared", "tunnel", "--url", "http://127.0.0.1:11434", "--no-autoupdate"],
                    stdout=open("/content/tunnel.log", "w"),
                    stderr=subprocess.STDOUT,
                    start_new_session=True
                )

                found = ""
                for _ in range(30):
                    time.sleep(1)
                    if os.path.exists("/content/tunnel.log"):
                        txt = open("/content/tunnel.log").read()
                        m = re.findall(r"https://[a-z0-9-]+\\.trycloudflare\\.com", txt)
                        if m:
                            found = m[0]
                            break
                print("TUNNEL_URL|" + found)
                """
                let tunOut = try await mcpBridge.executePython(slotKey: "deploy_step", code: tunnelPy, timeoutSeconds: 90)
                try Task.checkCancellation()

                guard let range = tunOut.range(of: "https://[a-z0-9-]+\\.trycloudflare\\.com", options: .regularExpression) else {
                    throw ColabMCPError.cellExecutionError("未能获取到 trycloudflare 隧道地址：\(tunOut)")
                }
                let tunnelURL = String(tunOut[range])

                self.activeTunnelURL = tunnelURL
                self.deployedModelTag = modelTag
                await self.restartLocalGateway()
                self.gatewayServer.updateUpstream(
                    tunnelURL: tunnelURL,
                    modelTag: modelTag,
                    gpuName: self.gpuInfo?.name ?? ""
                )

                // Wait briefly for Cloudflare DNS edge propagation and verify local gateway /v1/models
                updateStage("tunnel", status: .running(detail: "正在通过本机网关 \(localBaseURL) 做端到端核验…", progress: nil))
                var verified = false
                for _ in 0..<8 {
                    try Task.checkCancellation()
                    try await Task.sleep(nanoseconds: 1_500_000_000)
                    if await verifyLocalGatewayModels() {
                        verified = true
                        break
                    }
                }

                let summaryText = verified
                    ? "本机网关 \(localBaseURL) 端到端验证通过"
                    : "隧道已绑定 \(localBaseURL)（DNS 边缘节点传播中）"
                updateStage("tunnel", status: .done(summary: summaryText))
                appendLog("部署全部完成：\(localBaseURL) -> \(tunnelURL)")

                self.isDeploying = false
                self.deploymentFinished = true
                self.showToast("算力与模型部署完成，可开始对话", isError: false)
                self.startBackgroundVRAMTelemetry()
            } catch is CancellationError {
                isDeploying = false
                appendLog("用户取消了部署流程")
            } catch {
                isDeploying = false
                failCurrentRunningStage(with: error.localizedDescription)
                appendLog("部署中止：\(error.localizedDescription)")
                showToast("部署遇到问题，请查看步骤提示", isError: true)
            }
        }
    }

    func cancelDeployment() {
        deployTask?.cancel()
        deployTask = nil
        isDeploying = false
        if isMCPConnected {
            Task {
                _ = await performRemoteStop(releaseRuntime: false)
            }
        }
    }

    // MARK: - Stop Remote Processes & Release Colab Runtime

    func stopRemoteProcessesOnly() {
        Task {
            _ = await performRemoteStop(releaseRuntime: false)
        }
    }

    func stopAndReleaseRuntime() {
        Task {
            _ = await performRemoteStop(releaseRuntime: true)
        }
    }

    func performRemoteStop(releaseRuntime: Bool) async -> (ok: Bool, detail: String) {
        guard !isStopping else {
            return (false, "正在执行停止操作，请稍候")
        }
        isStopping = true
        defer { isStopping = false }

        // 1. Cancel local tasks first so telemetry or deploy polling will never touch or re-allocate the VM
        deployTask?.cancel()
        deployTask = nil
        isDeploying = false

        telemetryTask?.cancel()
        telemetryTask = nil

        if isStreamingChat {
            chatTask?.cancel()
            chatTask = nil
            isStreamingChat = false
        }

        let prevTunnel = activeTunnelURL
        let prevModel = deployedModelTag.isEmpty ? effectiveModelTag : deployedModelTag

        // 2. Unbind local gateway immediately
        activeTunnelURL = ""
        deployedModelTag = ""
        deploymentFinished = false
        pipelineStages = Self.defaultStages()
        gatewayServer.updateUpstream(
            tunnelURL: "",
            modelTag: "",
            gpuName: releaseRuntime ? "" : (gpuInfo?.name ?? "")
        )

        // 3. Remote cleanup via Colab MCP if connected
        if isMCPConnected {
            if releaseRuntime {
                appendLog("正在终止远端进程并释放 Colab GPU 实例（runtime.unassign）…")
                let releasePy = """
                import subprocess, time, threading
                for pat in ["cloudflared tunnel", "cloudflared", "ollama pull", "ollama run", "ollama serve", "ollama"]:
                    subprocess.run(["pkill", "-9", "-f", pat], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

                def _release_vm():
                    time.sleep(0.5)
                    try:
                        from google.colab import runtime
                        runtime.unassign()
                    except Exception:
                        import os, signal
                        try:
                            os.kill(1, signal.SIGKILL)
                        except Exception:
                            pass

                threading.Thread(target=_release_vm, daemon=True).start()
                print("RUNTIME_UNASSIGN_SCHEDULED")
                """
                do {
                    let out = try await mcpBridge.executePython(slotKey: "stop_ctl", code: releasePy, timeoutSeconds: 25)
                    appendLog("远端算力释放指令已确认：\(out.trimmingCharacters(in: .whitespacesAndNewlines))")
                } catch {
                    // When runtime.unassign() tears down the VM immediately, run_code_cell can abort mid-flight; log accurately
                    appendLog("远端运行时断开返回：\(error.localizedDescription)")
                }
                try? await Task.sleep(nanoseconds: 900_000_000)
                self.gpuInfo = nil
                self.hardwareNotice = ""
                self.runtimeWasReleased = true
                self.gatewayServer.updateUpstream(tunnelURL: "", modelTag: "", gpuName: "")
                self.wizardStep = .connect
                let msg = "已终止远端进程并释放 Colab GPU 实例（已停止计费）"
                appendLog(msg)
                showToast(msg, isError: false)
                return (true, msg)
            } else {
                appendLog("正在终止远端 Ollama 与 Cloudflare 隧道进程（保留机器）…")
                let stopProcPy = """
                import subprocess, time
                for pat in ["cloudflared tunnel", "cloudflared", "ollama pull", "ollama run", "ollama serve", "ollama"]:
                    subprocess.run(["pkill", "-9", "-f", pat], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                time.sleep(1.2)
                smi = subprocess.run(
                    ["nvidia-smi", "--query-gpu=name,memory.used,memory.total", "--format=csv,noheader,nounits"],
                    capture_output=True, text=True
                )
                gpu_line = smi.stdout.strip().splitlines()[0] if (smi.returncode == 0 and smi.stdout.strip()) else ""
                rem = subprocess.run(["pgrep", "-af", "ollama|cloudflared"], capture_output=True, text=True).stdout.strip()
                rem_cnt = len(rem.splitlines()) if rem else 0
                print(f"STOPPED_PROCS|GPU={gpu_line}|REMAIN={rem_cnt}")
                """
                do {
                    let out = try await mcpBridge.executePython(slotKey: "stop_ctl", code: stopProcPy, timeoutSeconds: 35)
                    let trimmed = out.trimmingCharacters(in: .whitespacesAndNewlines)
                    appendLog("远端进程清理结果：\(trimmed)")
                    if let gpuRange = trimmed.range(of: "GPU="),
                       let remRange = trimmed.range(of: "|REMAIN=") {
                        let gpuPayload = String(trimmed[gpuRange.upperBound..<remRange.lowerBound])
                        let cols = gpuPayload.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                        if cols.count >= 3 {
                            let info = GPUInfo(
                                name: cols[0],
                                memoryUsedMiB: Int(Double(cols[1]) ?? 0),
                                memoryTotalMiB: Int(Double(cols[2]) ?? 0)
                            )
                            self.gpuInfo = info
                            self.gatewayServer.updateUpstream(tunnelURL: "", modelTag: "", gpuName: info.name)
                        }
                    }
                    let msg = "远端 Ollama 与隧道已停止，显存已清空（机器仍保留）"
                    showToast(msg, isError: false)
                    return (true, msg)
                } catch {
                    let msg = "停止远端进程失败：\(error.localizedDescription)"
                    appendLog(msg)
                    showToast(msg, isError: true)
                    return (false, msg)
                }
            }
        }

        // 4. Fallback when no Colab MCP browser session is attached
        if !prevTunnel.isEmpty, let unloadURL = URL(string: "\(prevTunnel)/api/generate") {
            var req = URLRequest(url: unloadURL)
            req.httpMethod = "POST"
            req.timeoutInterval = 5
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: Any] = ["model": prevModel, "keep_alive": 0]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            _ = try? await URLSession.shared.data(for: req)
        }
        self.gpuInfo = nil
        self.gatewayServer.updateUpstream(tunnelURL: "", modelTag: "", gpuName: "")

        if releaseRuntime {
            let msg = "已断开本机网关；当前未连接 Colab 页面会话，请先连接页面或前往 Colab 确认释放实例"
            appendLog(msg)
            showToast(msg, isError: true)
            return (false, msg)
        } else {
            let msg = "已断开本机网关与上游隧道映射"
            appendLog(msg)
            showToast(msg, isError: false)
            return (true, msg)
        }
    }

    func bindExistingTunnelAndEnterWorkspace() async {
        let trimmed = manualUpstreamURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/v1", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") else {
            showToast("请输入以 https:// 或 http:// 开头的有效地址", isError: true)
            return
        }
        runtimeWasReleased = false
        activeTunnelURL = trimmed
        if deployedModelTag.isEmpty {
            deployedModelTag = effectiveModelTag
        }
        await restartLocalGateway()
        gatewayServer.updateUpstream(tunnelURL: trimmed, modelTag: deployedModelTag, gpuName: gpuInfo?.name ?? "远端节点")
        isShowingWizard = false
        showToast("已绑定上游地址至本机网关 \(localBaseURL)", isError: false)
    }

    func verifyLocalGatewayModels() async -> Bool {
        guard let url = URL(string: "\(localBaseURL)/models") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return false }
            return String(data: data, encoding: .utf8)?.contains("object") == true
        } catch {
            return false
        }
    }

    private func startBackgroundVRAMTelemetry() {
        telemetryTask?.cancel()
        telemetryTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                guard !Task.isCancelled, isMCPConnected, !isDeploying, !isStopping, !runtimeWasReleased else { continue }
                let py = """
                import subprocess
                r = subprocess.run(["nvidia-smi", "--query-gpu=name,memory.used,memory.total", "--format=csv,noheader,nounits"], capture_output=True, text=True)
                if r.returncode == 0 and r.stdout.strip():
                    print(r.stdout.strip().splitlines()[0])
                """
                if let out = try? await mcpBridge.executePython(slotKey: "hw_probe", code: py, timeoutSeconds: 20) {
                    let cols = out.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                    if cols.count >= 3 {
                        self.gpuInfo = GPUInfo(
                            name: cols[0],
                            memoryUsedMiB: Int(Double(cols[1]) ?? 0),
                            memoryTotalMiB: Int(Double(cols[2]) ?? 0)
                        )
                    }
                }
            }
        }
    }

    private func updateStage(_ id: String, status: PipelineStageStatus) {
        if let idx = pipelineStages.firstIndex(where: { $0.id == id }) {
            pipelineStages[idx].status = status
        }
    }

    private func failCurrentRunningStage(with reason: String) {
        if let idx = pipelineStages.firstIndex(where: {
            if case .running = $0.status { return true }
            return false
        }) {
            pipelineStages[idx].status = .failed(reason: reason)
        }
    }

    private static func parsePullStatus(_ raw: String) -> (rc: String, line: String) {
        guard let rcRange = raw.range(of: "RC="),
              let pipeRange = raw.range(of: "|LINE=") else {
            return ("RUNNING", raw.isEmpty ? "正在拉取…" : raw)
        }
        let rc = String(raw[rcRange.upperBound..<pipeRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let line = String(raw[pipeRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return (rc, line.isEmpty ? "正在拉取…" : line)
    }

    private static func extractPercent(from line: String) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: "(\\d{1,3})%"),
              let m = regex.firstMatch(in: line, range: NSRange(line.startIndex..<line.endIndex, in: line)),
              let r = Range(m.range(at: 1), in: line),
              let val = Double(line[r]) else {
            return nil
        }
        return min(max(val / 100.0, 0.01), 1.0)
    }

    // MARK: - Chat & Thread Persistence

    func createNewThread() {
        let t = ChatThread.fresh()
        threads.insert(t, at: 0)
        selectedThreadID = t.id
        saveThreads()
    }

    func deleteThread(_ id: UUID) {
        threads.removeAll(where: { $0.id == id })
        if threads.isEmpty {
            let fresh = ChatThread.fresh()
            threads = [fresh]
            selectedThreadID = fresh.id
        } else if selectedThreadID == id {
            selectedThreadID = threads.first?.id
        }
        saveThreads()
    }

    func sendChatMessage() {
        if isStreamingChat {
            chatTask?.cancel()
            isStreamingChat = false
            return
        }

        let prompt = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }

        if threads.isEmpty {
            createNewThread()
        }
        guard let tIdx = currentThreadIndex else { return }
        let threadID = threads[tIdx].id
        selectedThreadID = threadID

        composerText = ""
        let userMsg = ChatMessage(role: "user", content: prompt)
        threads[tIdx].messages.append(userMsg)
        if threads[tIdx].messages.count == 1 {
            threads[tIdx].title = String(prompt.prefix(24))
        }
        threads[tIdx].updatedAt = Date()

        let assistantMsg = ChatMessage(role: "assistant", content: "", reasoning: "")
        let assistantID = assistantMsg.id
        threads[tIdx].messages.append(assistantMsg)
        saveThreads()

        let modelToUse = deployedModelTag.isEmpty ? effectiveModelTag : deployedModelTag
        let historySnapshot = threads[tIdx].messages.dropLast()
        var reqMessages: [[String: String]] = []
        if !systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            reqMessages.append(["role": "system", "content": systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)])
        }
        for m in historySnapshot where !m.isError {
            reqMessages.append(["role": m.role, "content": m.content])
        }

        let endpoint = "\(localBaseURL)/chat/completions"
        let temp = temperature
        let maxTok = maxTokens

        isStreamingChat = true
        chatTask = Task {
            defer {
                isStreamingChat = false
                saveThreads()
            }

            guard let url = URL(string: endpoint) else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.timeoutInterval = 300

            let bodyObj: [String: Any] = [
                "model": modelToUse,
                "messages": reqMessages,
                "temperature": temp,
                "max_tokens": maxTok,
                "stream": true
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: bodyObj)

            do {
                let (bytes, response) = try await URLSession.shared.bytes(for: req)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    var errData = Data()
                    for try await b in bytes {
                        errData.append(b)
                        if errData.count > 2048 { break }
                    }
                    let errStr = String(data: errData, encoding: .utf8) ?? ""
                    updateAssistantMessage(threadID: threadID, messageID: assistantID) { msg in
                        msg.isError = true
                        msg.content = "请求失败（HTTP \(http.statusCode)）\n\(errStr)"
                    }
                    return
                }

                var lineBuffer = Data()
                for try await byte in bytes {
                    try Task.checkCancellation()
                    if byte == 0x0A { // '\n'
                        let lineStr = String(decoding: lineBuffer, as: UTF8.self)
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        lineBuffer.removeAll(keepingCapacity: true)
                        if processSSELine(lineStr, threadID: threadID, messageID: assistantID) {
                            break
                        }
                    } else if byte != 0x0D {
                        lineBuffer.append(byte)
                    }
                }
                if !lineBuffer.isEmpty {
                    let lineStr = String(decoding: lineBuffer, as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    _ = processSSELine(lineStr, threadID: threadID, messageID: assistantID)
                }
            } catch is CancellationError {
                updateAssistantMessage(threadID: threadID, messageID: assistantID) { msg in
                    if msg.content.isEmpty && msg.reasoning.isEmpty {
                        msg.content = "已停止生成"
                    }
                }
            } catch {
                updateAssistantMessage(threadID: threadID, messageID: assistantID) { msg in
                    msg.isError = true
                    msg.content = "连接中断：\(error.localizedDescription)\n可在左侧点击「部署向导」检查或重连 Colab 机器"
                }
            }
        }
    }

    /// Returns true when `[DONE]` is reached.
    private func processSSELine(_ line: String, threadID: UUID, messageID: UUID) -> Bool {
        guard line.hasPrefix("data:") else { return false }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" { return true }
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let delta = choices.first?["delta"] as? [String: Any] else {
            return false
        }

        let rChunk = (delta["reasoning"] as? String) ?? (delta["reasoning_content"] as? String) ?? ""
        let cChunk = (delta["content"] as? String) ?? ""
        if !rChunk.isEmpty || !cChunk.isEmpty {
            updateAssistantMessage(threadID: threadID, messageID: messageID) { msg in
                msg.reasoning += rChunk
                msg.content += cChunk
            }
        }
        return false
    }

    private func updateAssistantMessage(threadID: UUID, messageID: UUID, mutate: (inout ChatMessage) -> Void) {
        guard let tIdx = threads.firstIndex(where: { $0.id == threadID }),
              let mIdx = threads[tIdx].messages.firstIndex(where: { $0.id == messageID }) else {
            return
        }
        mutate(&threads[tIdx].messages[mIdx])
        threads[tIdx].updatedAt = Date()
    }

    private static var storageURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("ColabPilot", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("threads.json")
    }

    private func loadThreads() {
        if let data = try? Data(contentsOf: Self.storageURL),
           let decoded = try? JSONDecoder().decode([ChatThread].self, from: data),
           !decoded.isEmpty {
            self.threads = decoded
            self.selectedThreadID = decoded.first?.id
        } else {
            let initial = ChatThread.fresh()
            self.threads = [initial]
            self.selectedThreadID = initial.id
        }
    }

    private func saveThreads() {
        if let data = try? JSONEncoder().encode(threads) {
            try? data.write(to: Self.storageURL, options: .atomic)
        }
    }
}
