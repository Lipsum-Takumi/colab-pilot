import SwiftUI

struct WizardView: View {
    @ObservedObject var vm: AppViewModel
    @State private var showManualTunnelInput: Bool = false
    @State private var showLogsInWizard: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            wizardTopBar
            Divider().overlay(DSHPalette.hairlineL2)

            Group {
                switch vm.wizardStep {
                case .connect:
                    stepConnectView
                case .selectModel:
                    stepSelectModelView
                case .deploy:
                    stepDeployView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(DSHPalette.canvasBg)
    }

    // MARK: - Top Navigation & Step Breadcrumb

    private var wizardTopBar: some View {
        HStack(spacing: 16) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(DSHPalette.inkPrimary)
                        .frame(width: 24, height: 24)
                    Image(systemName: "cpu")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DSHPalette.canvasBg)
                }
                Text("Colab Pilot")
                    .font(DSHFont.medium(14))
                    .foregroundStyle(DSHPalette.inkPrimary)
            }

            Spacer()

            HStack(spacing: 18) {
                ForEach(WizardStep.allCases, id: \.rawValue) { step in
                    let isActive = (vm.wizardStep == step)
                    let isPast = (step.rawValue < vm.wizardStep.rawValue)
                    HStack(spacing: 6) {
                        Text(step.numberLabel)
                            .font(DSHFont.mono(11.5))
                            .foregroundStyle(isActive ? DSHPalette.inkPrimary : DSHPalette.inkTertiary)
                        Text(step.title)
                            .font(isActive ? DSHFont.medium(13) : DSHFont.regular(13))
                            .foregroundStyle(
                                isActive ? DSHPalette.inkPrimary
                                : (isPast ? DSHPalette.inkSecondary : DSHPalette.inkTertiary)
                            )
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if !vm.isDeploying && step.rawValue <= maxReachableStep {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                vm.wizardStep = step
                            }
                        }
                    }
                }
            }

            Spacer()

            DSHButton(title: "进入工作台", icon: "sidebar.left", role: .subtle) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    vm.isShowingWizard = false
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private var maxReachableStep: Int {
        if vm.deploymentFinished || vm.isDeploying { return 2 }
        if vm.isMCPConnected { return 1 }
        return 0
    }

    // MARK: - Step 01: Connect Colab (DSH WelcomePage Flow)

    private var stepConnectView: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 20)

            VStack(spacing: 10) {
                Text("连接云端算力节点")
                    .font(DSHFont.light(25))
                    .foregroundStyle(DSHPalette.inkPrimary)
                Text("复用浏览器已登录的 Google Colab 会话，自动完成模型拉取与本机网关映射")
                    .font(DSHFont.regular(13.5))
                    .foregroundStyle(DSHPalette.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.bottom, 26)

            VStack(spacing: 14) {
                if vm.isWaitingForColabHandshake && !vm.isMCPConnected {
                    waitingHandshakeCard
                } else if vm.isMCPConnected {
                    connectedHardwareCard
                } else {
                    initialEntryCard
                }
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, 28)

            Spacer(minLength: 20)

            bottomActionBar {
                if vm.isMCPConnected {
                    DSHButton(
                        title: vm.isProbingHardware ? "检测中…" : (vm.runtimeWasReleased ? "重新分配并检测硬件" : "重新检测硬件"),
                        icon: "arrow.clockwise",
                        role: .elevated,
                        isDisabled: vm.isProbingHardware || vm.isStopping
                    ) {
                        Task { await vm.probeHardware() }
                    }
                    if !vm.runtimeWasReleased {
                        DSHButton(
                            title: vm.isStopping ? "释放中…" : "停止并释放算力",
                            icon: "power",
                            role: .danger,
                            isDisabled: vm.isProbingHardware || vm.isStopping
                        ) {
                            vm.stopAndReleaseRuntime()
                        }
                    }
                    Spacer()
                    DSHButton(
                        title: "下一步：选择模型",
                        icon: "arrow.right",
                        role: .primary,
                        isDisabled: vm.isProbingHardware || vm.isStopping || vm.runtimeWasReleased
                    ) {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            vm.wizardStep = .selectModel
                        }
                    }
                } else {
                    Text("本机固定网关端口：127.0.0.1:\(String(vm.gatewayPort))")
                        .font(DSHFont.mono(12))
                        .foregroundStyle(DSHPalette.inkTertiary)
                    Spacer()
                    DSHButton(title: "跳过向导", role: .subtle) {
                        vm.isShowingWizard = false
                    }
                }
            }
        }
    }

    private var initialEntryCard: some View {
        VStack(spacing: 14) {
            DSHCard(padding: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("绑定的 Colab 笔记本链接")
                            .font(DSHFont.medium(13))
                            .foregroundStyle(DSHPalette.inkPrimary)
                        Spacer()
                        if vm.notebookURL != "https://colab.research.google.com/notebooks/empty.ipynb" {
                            Button("恢复默认空白本") {
                                vm.notebookURL = "https://colab.research.google.com/notebooks/empty.ipynb"
                            }
                            .buttonStyle(.plain)
                            .font(DSHFont.regular(12))
                            .foregroundStyle(DSHPalette.accent)
                        }
                    }

                    TextField("https://colab.research.google.com/notebooks/empty.ipynb", text: $vm.notebookURL)
                        .textFieldStyle(.plain)
                        .font(DSHFont.mono(12.5))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(DSHPalette.canvasBg)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(DSHPalette.hairlineL2, lineWidth: 0.5)
                        )

                    Text("提示：把一个运行时已设为 A100 的笔记本保存在 Google Drive 并把链接粘到这里，每次启动即可直接拿到 A100")
                        .font(DSHFont.regular(12))
                        .foregroundStyle(DSHPalette.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)

                    DSHButton(
                        title: "在浏览器中连接 Colab",
                        icon: "bolt.horizontal.fill",
                        role: .primary,
                        fullWidth: true
                    ) {
                        vm.openColabInBrowser()
                    }
                    .padding(.top, 4)
                }
            }

            DSHCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            showManualTunnelInput.toggle()
                        }
                    } label: {
                        HStack {
                            Text("已有运行中的隧道或远端 OpenAI 接口？直接绑定")
                                .font(DSHFont.regular(12.5))
                                .foregroundStyle(DSHPalette.inkSecondary)
                            Spacer()
                            Image(systemName: showManualTunnelInput ? "chevron.up" : "chevron.down")
                                .font(.system(size: 11))
                                .foregroundStyle(DSHPalette.inkTertiary)
                        }
                    }
                    .buttonStyle(.plain)

                    if showManualTunnelInput {
                        HStack(spacing: 8) {
                            TextField("粘贴 https://xxx.trycloudflare.com", text: $vm.manualUpstreamURL)
                                .textFieldStyle(.plain)
                                .font(DSHFont.mono(12.5))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(DSHPalette.canvasBg)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(DSHPalette.hairlineL2, lineWidth: 0.5)
                                )
                            DSHButton(title: "绑定并进入", role: .elevated) {
                                Task { await vm.bindExistingTunnelAndEnterWorkspace() }
                            }
                        }
                    }
                }
            }
        }
    }

    /// Mirrors DSH `zh-CN-waiting` screen: non-blocking copy link fallback + cancel.
    private var waitingHandshakeCard: some View {
        DSHCard(padding: 22) {
            VStack(spacing: 16) {
                HStack(spacing: 8) {
                    StateDot(status: .pulsing)
                    Text("正在等待 Colab 页面完成握手…")
                        .font(DSHFont.medium(14))
                        .foregroundStyle(DSHPalette.inkPrimary)
                }

                Text("页面加载完成后会自动连回本应用；首次连接如遇弹窗请点允许")
                    .font(DSHFont.regular(12.5))
                    .foregroundStyle(DSHPalette.inkSecondary)
                    .multilineTextAlignment(.center)

                Divider().overlay(DSHPalette.hairlineL2)

                VStack(spacing: 10) {
                    Text("没有自动打开浏览器？复制连接链接，在已登录 Colab 的浏览器中打开")
                        .font(DSHFont.regular(12))
                        .foregroundStyle(DSHPalette.inkTertiary)

                    HStack(spacing: 10) {
                        DSHButton(title: "复制连接链接", icon: "doc.on.doc", role: .elevated) {
                            vm.copyToPasteboard(vm.currentHandshakeURLString, label: "握手链接已复制")
                        }
                        DSHButton(title: "重新打开浏览器", icon: "safari", role: .elevated) {
                            vm.openColabInBrowser()
                        }
                        DSHButton(title: "取消", role: .subtle) {
                            vm.cancelColabWaiting()
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var connectedHardwareCard: some View {
        DSHCard(padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    StateDot(status: vm.runtimeWasReleased ? .offline : .online)
                    Text(vm.runtimeWasReleased ? "Colab 页面在线（远端 GPU 实例已释放）" : "Colab 浏览器会话已连接")
                        .font(DSHFont.medium(13.5))
                        .foregroundStyle(DSHPalette.inkPrimary)
                    Spacer()
                    DSHButton(title: "换绑笔记本", role: .subtle) {
                        vm.openColabInBrowser()
                    }
                }

                Divider().overlay(DSHPalette.hairlineL2)

                if vm.runtimeWasReleased {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(DSHPalette.ok)
                        Text("已停止远端进程并释放 Colab 运行时，当前不再消耗计算单元")
                            .font(DSHFont.regular(13))
                            .foregroundStyle(DSHPalette.inkSecondary)
                    }
                    .padding(.vertical, 6)
                } else if vm.isProbingHardware {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在执行 nvidia-smi 核实显卡型号与显存容量…")
                            .font(DSHFont.regular(13))
                            .foregroundStyle(DSHPalette.inkSecondary)
                    }
                    .padding(.vertical, 8)
                } else if let gpu = vm.gpuInfo {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(gpu.name)
                                .font(DSHFont.medium(16))
                                .foregroundStyle(DSHPalette.inkPrimary)
                            Text("可用总显存 \(gpu.totalGiBString) · 当前已用 \(gpu.usedGiBString)")
                                .font(DSHFont.regular(12.5))
                                .foregroundStyle(DSHPalette.inkSecondary)
                        }
                        Spacer()
                        Text(gpu.meets40GB ? "≥40GB 已达标" : "显存 <40GB")
                            .font(DSHFont.medium(11.5))
                            .foregroundStyle(gpu.meets40GB ? DSHPalette.ok : DSHPalette.warn)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background((gpu.meets40GB ? DSHPalette.ok : DSHPalette.warn).opacity(0.12))
                            .clipShape(Capsule())
                    }
                } else {
                    HStack(spacing: 8) {
                        StateDot(status: .error)
                        Text("尚未检测到可用 GPU 加速器")
                            .font(DSHFont.medium(13.5))
                            .foregroundStyle(DSHPalette.inkPrimary)
                    }
                }

                if !vm.hardwareNotice.isEmpty {
                    Text(vm.hardwareNotice)
                        .font(DSHFont.regular(12.5))
                        .foregroundStyle(DSHPalette.warn)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DSHPalette.warn.opacity(0.09))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
    }

    // MARK: - Step 02: Select Model & Specs

    private var stepSelectModelView: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("选择要部署的模型与推理规格")
                            .font(DSHFont.light(22))
                            .foregroundStyle(DSHPalette.inkPrimary)
                        Text("选定后将自动配置 Ollama、拉取权重并映射至本机固定接口 \(vm.localBaseURL)")
                            .font(DSHFont.regular(13))
                            .foregroundStyle(DSHPalette.inkSecondary)
                    }

                    VStack(spacing: 9) {
                        ForEach(ModelPreset.presets) { preset in
                            let selected = (vm.selectedPresetID == preset.id)
                            DSHCard(padding: 13, isSelected: selected) {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(alignment: .center, spacing: 10) {
                                        Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                                            .font(.system(size: 14))
                                            .foregroundStyle(selected ? DSHPalette.accent : DSHPalette.inkTertiary)

                                        Text(preset.title)
                                            .font(DSHFont.medium(13.5))
                                            .foregroundStyle(DSHPalette.inkPrimary)

                                        Spacer()

                                        Text(preset.badge)
                                            .font(DSHFont.regular(11.5))
                                            .foregroundStyle(DSHPalette.inkSecondary)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(DSHPalette.canvasBg)
                                            .clipShape(Capsule())
                                    }

                                    HStack(spacing: 12) {
                                        Text("体积：\(preset.sizeLabel)")
                                            .font(DSHFont.mono(11.5))
                                            .foregroundStyle(DSHPalette.inkTertiary)
                                        Text("·")
                                            .foregroundStyle(DSHPalette.inkTertiary)
                                        Text(preset.summary)
                                            .font(DSHFont.regular(12))
                                            .foregroundStyle(DSHPalette.inkSecondary)
                                            .lineLimit(2)
                                    }
                                    .padding(.leading, 24)

                                    if preset.id == "custom" && selected {
                                        TextField("例如 hf.co/OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF:Q8_0", text: $vm.customModelTag)
                                            .textFieldStyle(.plain)
                                            .font(DSHFont.mono(12.5))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 7)
                                            .background(DSHPalette.canvasBg)
                                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                    .strokeBorder(DSHPalette.hairlineL2, lineWidth: 0.5)
                                            )
                                            .padding(.leading, 24)
                                            .padding(.top, 2)
                                    }
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                vm.selectedPresetID = preset.id
                            }
                        }
                    }

                    DSHCard(padding: 14) {
                        HStack(spacing: 20) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("上下文窗口 (Context Length)")
                                    .font(DSHFont.medium(12.5))
                                    .foregroundStyle(DSHPalette.inkSecondary)
                                Picker("", selection: $vm.contextLength) {
                                    Text("8K (8192)").tag(8192)
                                    Text("16K (16384)").tag(16384)
                                    Text("32K (32768)").tag(32768)
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .frame(width: 280)
                            }

                            Spacer()

                            VStack(alignment: .leading, spacing: 6) {
                                Text("本机网关端口")
                                    .font(DSHFont.medium(12.5))
                                    .foregroundStyle(DSHPalette.inkSecondary)
                                TextField("11435", value: $vm.gatewayPort, format: .number)
                                    .textFieldStyle(.plain)
                                    .font(DSHFont.mono(13))
                                    .frame(width: 90)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(DSHPalette.canvasBg)
                                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .strokeBorder(DSHPalette.hairlineL2, lineWidth: 0.5)
                                    )
                            }
                        }
                    }
                }
                .frame(maxWidth: 640)
                .padding(.vertical, 24)
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity)
            }

            bottomActionBar {
                DSHButton(title: "上一步", icon: "arrow.left", role: .elevated) {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        vm.wizardStep = .connect
                    }
                }
                Spacer()
                if let gpu = vm.gpuInfo, presetNeedsMoreVRAM(gpu: gpu) {
                    Text("当前显存 \(gpu.totalGiBString) 低于推荐值 \(vm.selectedPreset.minVRAMGiB) GB")
                        .font(DSHFont.regular(12))
                        .foregroundStyle(DSHPalette.warn)
                }
                DSHButton(title: "开始自动部署", icon: "play.fill", role: .primary) {
                    vm.startAutomatedDeployment()
                }
            }
        }
    }

    private func presetNeedsMoreVRAM(gpu: GPUInfo) -> Bool {
        let minGiB = vm.selectedPreset.minVRAMGiB
        guard minGiB > 0 else { return false }
        return (Double(gpu.memoryTotalMiB) / 1024.0) + 1.5 < Double(minGiB)
    }

    // MARK: - Step 03: Automated Deployment Pipeline

    private var stepDeployView: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(vm.deploymentFinished ? "算力与模型已就绪" : "正在全自动部署模型环境")
                            .font(DSHFont.light(22))
                            .foregroundStyle(DSHPalette.inkPrimary)
                        Text(vm.effectiveModelTag)
                            .font(DSHFont.mono(12.5))
                            .foregroundStyle(DSHPalette.inkSecondary)
                    }

                    DSHCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(Array(vm.pipelineStages.enumerated()), id: \.element.id) { idx, stage in
                                pipelineRow(stage)
                                if idx < vm.pipelineStages.count - 1 {
                                    Divider().overlay(DSHPalette.hairlineL2)
                                }
                            }
                        }
                    }

                    if vm.deploymentFinished {
                        readySummaryCard
                    }

                    DSHCard(padding: 13) {
                        VStack(alignment: .leading, spacing: 8) {
                            Button {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    showLogsInWizard.toggle()
                                }
                            } label: {
                                HStack {
                                    Text("底层执行日志 (\(vm.runtimeLogs.count))")
                                        .font(DSHFont.medium(12.5))
                                        .foregroundStyle(DSHPalette.inkSecondary)
                                    Spacer()
                                    Image(systemName: showLogsInWizard ? "chevron.up" : "chevron.down")
                                        .font(.system(size: 11))
                                        .foregroundStyle(DSHPalette.inkTertiary)
                                }
                            }
                            .buttonStyle(.plain)

                            if showLogsInWizard {
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 3) {
                                        ForEach(Array(vm.runtimeLogs.suffix(60).enumerated()), id: \.offset) { _, line in
                                            Text(line)
                                                .font(DSHFont.mono(11.5))
                                                .foregroundStyle(DSHPalette.inkSecondary)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                    }
                                    .textSelection(.enabled)
                                    .padding(8)
                                }
                                .frame(height: 150)
                                .background(DSHPalette.codeBg)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                        }
                    }
                }
                .frame(maxWidth: 640)
                .padding(.vertical, 24)
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity)
            }

            bottomActionBar {
                if vm.isDeploying {
                    DSHButton(title: "取消并停止远端部署", icon: "stop.fill", role: .danger, isDisabled: vm.isStopping) {
                        vm.cancelDeployment()
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在云端自动执行，无需手动操作…")
                            .font(DSHFont.regular(12.5))
                            .foregroundStyle(DSHPalette.inkSecondary)
                    }
                } else if vm.deploymentFinished {
                    DSHButton(title: "更换模型", role: .elevated, isDisabled: vm.isStopping) {
                        vm.wizardStep = .selectModel
                    }
                    DSHButton(
                        title: vm.isStopping ? "释放中…" : "停止并释放算力",
                        icon: "power",
                        role: .danger,
                        isDisabled: vm.isStopping
                    ) {
                        vm.stopAndReleaseRuntime()
                    }
                    Spacer()
                    DSHButton(title: "进入工作台开始对话", icon: "arrow.right", role: .primary, isDisabled: vm.isStopping) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            vm.isShowingWizard = false
                        }
                    }
                } else {
                    DSHButton(title: "返回修改配置", icon: "arrow.left", role: .elevated) {
                        vm.wizardStep = .selectModel
                    }
                    Spacer()
                    DSHButton(title: "重试部署", icon: "arrow.clockwise", role: .primary) {
                        vm.startAutomatedDeployment()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func pipelineRow(_ stage: PipelineStage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                stageIcon(for: stage.status)
                    .frame(width: 18, height: 18)
                Text(stage.title)
                    .font(DSHFont.medium(13.5))
                    .foregroundStyle(DSHPalette.inkPrimary)
                Spacer()
            }

            switch stage.status {
            case .pending:
                EmptyView()
            case .running(let detail, let progress):
                VStack(alignment: .leading, spacing: 6) {
                    Text(detail)
                        .font(DSHFont.mono(11.5))
                        .foregroundStyle(DSHPalette.inkSecondary)
                        .lineLimit(2)
                    if let p = progress {
                        ProgressView(value: p)
                            .progressViewStyle(.linear)
                            .tint(DSHPalette.accent)
                    }
                }
                .padding(.leading, 28)
            case .done(let summary):
                Text(summary)
                    .font(DSHFont.regular(12))
                    .foregroundStyle(DSHPalette.inkSecondary)
                    .padding(.leading, 28)
            case .failed(let reason):
                Text(reason)
                    .font(DSHFont.regular(12))
                    .foregroundStyle(DSHPalette.danger)
                    .textSelection(.enabled)
                    .padding(.leading, 28)
            }
        }
    }

    @ViewBuilder
    private func stageIcon(for status: PipelineStageStatus) -> some View {
        switch status {
        case .pending:
            Image(systemName: "circle")
                .font(.system(size: 13))
                .foregroundStyle(DSHPalette.inkTertiary.opacity(0.6))
        case .running:
            ProgressView()
                .controlSize(.small)
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(DSHPalette.ok)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(DSHPalette.danger)
        }
    }

    private var readySummaryCard: some View {
        DSHCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    StateDot(status: .online)
                    Text("本机固定 OpenAI 兼容接口已就绪")
                        .font(DSHFont.medium(13.5))
                        .foregroundStyle(DSHPalette.inkPrimary)
                    Spacer()
                    DSHButton(title: "复制接口地址", icon: "doc.on.doc", role: .elevated) {
                        vm.copyToPasteboard(vm.localBaseURL, label: "已复制 \(vm.localBaseURL)")
                    }
                }

                Text("Base URL: \(vm.localBaseURL)   ·   API Key: 任意非空字符（如 ollama）")
                    .font(DSHFont.mono(12))
                    .foregroundStyle(DSHPalette.inkSecondary)
                    .textSelection(.enabled)

                if !vm.activeTunnelURL.isEmpty {
                    Text("上游临时隧道：\(vm.activeTunnelURL)")
                        .font(DSHFont.regular(11.5))
                        .foregroundStyle(DSHPalette.inkTertiary)
                }

                Divider().overlay(DSHPalette.hairlineL2)

                HStack(spacing: 10) {
                    Text("用完无需去网页手动操作，可一键关停：")
                        .font(DSHFont.regular(12))
                        .foregroundStyle(DSHPalette.inkSecondary)
                    Spacer()
                    DSHButton(
                        title: "仅停止进程",
                        icon: "stop.fill",
                        role: .elevated,
                        isDisabled: vm.isStopping
                    ) {
                        vm.stopRemoteProcessesOnly()
                    }
                    DSHButton(
                        title: "停止并释放算力",
                        icon: "power",
                        role: .danger,
                        isDisabled: vm.isStopping
                    ) {
                        vm.stopAndReleaseRuntime()
                    }
                }
            }
        }
    }

    private func bottomActionBar<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            Divider().overlay(DSHPalette.hairlineL2)
            HStack(spacing: 12) {
                content()
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
            .background(DSHPalette.elevatedSurface.opacity(0.6))
        }
    }
}
