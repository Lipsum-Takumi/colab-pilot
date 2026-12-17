import SwiftUI

struct WorkspaceView: View {
    @ObservedObject var vm: AppViewModel
    @State private var showSamplingPopover: Bool = false
    @State private var showStopPopover: Bool = false
    @State private var hoveredThreadID: UUID? = nil

    var body: some View {
        HStack(spacing: 0) {
            sidebarPane
                .frame(width: 256)

            Rectangle()
                .fill(DSHPalette.hairlineL2)
                .frame(width: 0.5)

            mainConversationPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if vm.showInspectorDrawer {
                Rectangle()
                    .fill(DSHPalette.hairlineL2)
                    .frame(width: 0.5)

                inspectorDrawer
                    .frame(width: 290)
                    .transition(.move(edge: .trailing))
            }
        }
        .background(DSHPalette.canvasBg)
    }

    // MARK: - Left Sidebar (Codex / DSH Style)

    private var sidebarPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Machine & Gateway Pod
            DSHCard(padding: 12) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 7) {
                        StateDot(status: machineDotStatus)
                        Text(machineTitle)
                            .font(DSHFont.medium(12.5))
                            .foregroundStyle(DSHPalette.inkPrimary)
                            .lineLimit(1)
                        Spacer()
                        if vm.isMCPConnected && !vm.runtimeWasReleased {
                            Button {
                                Task { await vm.probeHardware() }
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11))
                                    .foregroundStyle(DSHPalette.inkTertiary)
                            }
                            .buttonStyle(.plain)
                            .help("刷新 GPU 显存状态")
                        }
                    }

                    if let gpu = vm.gpuInfo {
                        VStack(alignment: .leading, spacing: 4) {
                            ProgressView(value: gpu.usageFraction)
                                .progressViewStyle(.linear)
                                .tint(DSHPalette.accent)
                            HStack {
                                Text("显存 \(gpu.usedGiBString) / \(gpu.totalGiBString)")
                                    .font(DSHFont.mono(11))
                                    .foregroundStyle(DSHPalette.inkTertiary)
                                Spacer()
                                Text("\(Int(gpu.usageFraction * 100))%")
                                    .font(DSHFont.mono(11))
                                    .foregroundStyle(DSHPalette.inkTertiary)
                            }
                        }
                    }

                    Divider().overlay(DSHPalette.hairlineL2)

                    HStack(spacing: 6) {
                        Text(vm.localBaseURL)
                            .font(DSHFont.mono(11))
                            .foregroundStyle(DSHPalette.inkSecondary)
                            .lineLimit(1)
                        Spacer()
                        Button {
                            vm.copyToPasteboard(vm.localBaseURL, label: "已复制本机接口地址")
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 11))
                                .foregroundStyle(DSHPalette.inkSecondary)
                        }
                        .buttonStyle(.plain)
                        .help("复制本机 OpenAI 兼容 Base URL")
                    }

                    DSHButton(
                        title: vm.activeTunnelURL.isEmpty ? "启动部署向导" : "部署向导 / 换模型",
                        icon: "wand.and.stars",
                        role: vm.activeTunnelURL.isEmpty ? .primary : .elevated,
                        fullWidth: true
                    ) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            vm.isShowingWizard = true
                        }
                    }
                    .padding(.top, 2)

                    if vm.hasStoppableRemoteState || vm.isStopping {
                        DSHButton(
                            title: vm.isStopping ? "正在停止远端…" : "停止远端算力…",
                            icon: vm.isStopping ? "hourglass" : "power",
                            role: .danger,
                            fullWidth: true,
                            isDisabled: vm.isStopping
                        ) {
                            showStopPopover = true
                        }
                        .popover(isPresented: $showStopPopover, arrowEdge: .trailing) {
                            stopOptionsPopover
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)

            // Threads Header
            HStack {
                Text("对话")
                    .font(DSHFont.medium(12))
                    .foregroundStyle(DSHPalette.inkTertiary)
                Spacer()
                Button {
                    vm.createNewThread()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .medium))
                        Text("新建")
                            .font(DSHFont.medium(12))
                    }
                    .foregroundStyle(DSHPalette.inkSecondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)

            // Thread List
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(vm.threads) { thread in
                        let isSelected = (vm.selectedThreadID == thread.id)
                        let isHovered = (hoveredThreadID == thread.id)
                        HStack(spacing: 8) {
                            Image(systemName: "bubble.left")
                                .font(.system(size: 11.5))
                                .foregroundStyle(isSelected ? DSHPalette.inkPrimary : DSHPalette.inkTertiary)

                            Text(thread.title)
                                .font(isSelected ? DSHFont.medium(13) : DSHFont.regular(13))
                                .foregroundStyle(isSelected ? DSHPalette.inkPrimary : DSHPalette.inkSecondary)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            if isHovered || isSelected {
                                Button {
                                    vm.deleteThread(thread.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(DSHPalette.inkTertiary)
                                        .frame(width: 18, height: 18)
                                }
                                .buttonStyle(.plain)
                                .help("删除此会话")
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(
                                    isSelected
                                        ? DSHPalette.elevatedSurface
                                        : (isHovered ? DSHPalette.floatingHover.opacity(0.7) : Color.clear)
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(isSelected ? DSHPalette.hairlineL2 : Color.clear, lineWidth: 0.5)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            vm.selectedThreadID = thread.id
                        }
                        .onHover { h in
                            hoveredThreadID = h ? thread.id : nil
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }
        }
        .background(DSHPalette.sidebarBg)
    }

    private var machineDotStatus: DotStatus {
        if vm.isStopping || vm.isDeploying { return .pulsing }
        if vm.runtimeWasReleased { return .offline }
        if !vm.activeTunnelURL.isEmpty { return .online }
        if vm.isMCPConnected { return .pulsing }
        return .offline
    }

    private var machineTitle: String {
        if vm.isStopping {
            return "正在停止远端…"
        }
        if vm.runtimeWasReleased {
            return "算力已释放（未计费）"
        }
        if let gpu = vm.gpuInfo {
            return gpu.name.replacingOccurrences(of: "NVIDIA ", with: "")
        }
        if !vm.activeTunnelURL.isEmpty {
            return "远端隧道已就绪"
        }
        if vm.isMCPConnected {
            return "Colab 已连接"
        }
        return "尚未连接机器"
    }

    private var stopOptionsPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("停止远端 Colab 服务")
                .font(DSHFont.medium(13.5))
                .foregroundStyle(DSHPalette.inkPrimary)

            Text(
                vm.isMCPConnected
                    ? "可选择彻底释放云端 GPU 实例以停止扣费，或仅终止推理进程并保留当前机器："
                    : "当前未连接 Colab 页面会话，将断开本机网关并尝试卸载远端显存："
            )
            .font(DSHFont.regular(12))
            .foregroundStyle(DSHPalette.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 4) {
                DSHButton(
                    title: "停止并释放算力（停止计费）",
                    icon: "power",
                    role: .danger,
                    fullWidth: true,
                    isDisabled: vm.isStopping
                ) {
                    showStopPopover = false
                    vm.stopAndReleaseRuntime()
                }
                Text("终止 Ollama 与隧道，并调用 runtime.unassign() 释放实例")
                    .font(DSHFont.regular(11))
                    .foregroundStyle(DSHPalette.inkTertiary)
                    .padding(.horizontal, 2)
            }

            VStack(alignment: .leading, spacing: 4) {
                DSHButton(
                    title: "仅停止进程（保留机器与权重）",
                    icon: "stop.fill",
                    role: .elevated,
                    fullWidth: true,
                    isDisabled: vm.isStopping
                ) {
                    showStopPopover = false
                    vm.stopRemoteProcessesOnly()
                }
                Text("终止模型与公网隧道、释放显存，保留当前 GPU 以便换模型")
                    .font(DSHFont.regular(11))
                    .foregroundStyle(DSHPalette.inkTertiary)
                    .padding(.horizontal, 2)
            }
        }
        .padding(15)
        .frame(width: 288)
    }

    // MARK: - Center Conversation & Composer Pane

    private var mainConversationPane: some View {
        VStack(spacing: 0) {
            workspaceHeader
            Rectangle()
                .fill(DSHPalette.hairlineL2)
                .frame(height: 0.5)

            messagesCanvas

            composerBar
                .padding(.horizontal, 22)
                .padding(.bottom, 16)
                .padding(.top, 6)
        }
    }

    private var workspaceHeader: some View {
        let activeModel = vm.deployedModelTag.isEmpty ? vm.effectiveModelTag : vm.deployedModelTag
        let currentTitle: String = {
            if let idx = vm.currentThreadIndex {
                return vm.threads[idx].title
            }
            return "新对话"
        }()

        return HStack(spacing: 12) {
            Text(currentTitle)
                .font(DSHFont.medium(14))
                .foregroundStyle(DSHPalette.inkPrimary)
                .lineLimit(1)

            Text(shortModelDisplay(activeModel))
                .font(DSHFont.mono(11.5))
                .foregroundStyle(DSHPalette.inkSecondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(DSHPalette.elevatedSurface)
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(DSHPalette.hairlineL2, lineWidth: 0.5))

            Spacer()

            Button {
                showSamplingPopover.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12))
                    Text("参数")
                        .font(DSHFont.regular(12.5))
                }
                .foregroundStyle(DSHPalette.inkSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(DSHPalette.elevatedSurface)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(DSHPalette.hairlineL2, lineWidth: 0.5)
                )
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showSamplingPopover, arrowEdge: .bottom) {
                samplingPopoverContent
            }

            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    vm.showInspectorDrawer.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "terminal")
                        .font(.system(size: 12))
                    Text("状态与日志")
                        .font(DSHFont.regular(12.5))
                }
                .foregroundStyle(vm.showInspectorDrawer ? DSHPalette.inkPrimary : DSHPalette.inkSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(vm.showInspectorDrawer ? DSHPalette.floatingHover : DSHPalette.elevatedSurface)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(DSHPalette.hairlineL2, lineWidth: 0.5)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 11)
    }

    private var samplingPopoverContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("系统提示词与采样设置")
                .font(DSHFont.medium(13))
                .foregroundStyle(DSHPalette.inkPrimary)

            VStack(alignment: .leading, spacing: 5) {
                Text("System Prompt")
                    .font(DSHFont.regular(12))
                    .foregroundStyle(DSHPalette.inkSecondary)
                TextEditor(text: $vm.systemPrompt)
                    .font(DSHFont.regular(12.5))
                    .frame(height: 76)
                    .padding(4)
                    .background(DSHPalette.canvasBg)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(DSHPalette.hairlineL2, lineWidth: 0.5)
                    )
            }

            HStack {
                Text("Temperature: \(String(format: "%.1f", vm.temperature))")
                    .font(DSHFont.mono(12))
                    .foregroundStyle(DSHPalette.inkSecondary)
                Spacer()
                Slider(value: $vm.temperature, in: 0...1.5, step: 0.1)
                    .frame(width: 150)
            }

            HStack {
                Text("max_tokens")
                    .font(DSHFont.mono(12))
                    .foregroundStyle(DSHPalette.inkSecondary)
                Spacer()
                Picker("", selection: $vm.maxTokens) {
                    Text("1024").tag(1024)
                    Text("2048").tag(2048)
                    Text("4096").tag(4096)
                    Text("8192").tag(8192)
                }
                .labelsHidden()
                .frame(width: 120)
            }
        }
        .padding(16)
        .frame(width: 320)
    }

    private var messagesCanvas: some View {
        let msgs: [ChatMessage] = {
            if let idx = vm.currentThreadIndex {
                return vm.threads[idx].messages
            }
            return []
        }()

        return ScrollViewReader { proxy in
            ScrollView {
                if msgs.isEmpty {
                    emptyConversationView
                        .frame(maxWidth: 680)
                        .padding(.vertical, 48)
                        .padding(.horizontal, 24)
                        .frame(maxWidth: .infinity)
                } else {
                    LazyVStack(spacing: 18) {
                        ForEach(msgs) { msg in
                            MessageRowView(message: msg, isStreaming: vm.isStreamingChat && msg.id == msgs.last?.id) { copied in
                                vm.copyToPasteboard(copied)
                            }
                            .id(msg.id)
                        }
                        Color.clear
                            .frame(height: 1)
                            .id("BOTTOM_ANCHOR")
                    }
                    .frame(maxWidth: 780)
                    .padding(.vertical, 20)
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity)
                }
            }
            .onChange(of: msgs.last?.content) { _, _ in
                proxy.scrollTo("BOTTOM_ANCHOR", anchor: .bottom)
            }
            .onChange(of: msgs.count) { _, _ in
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo("BOTTOM_ANCHOR", anchor: .bottom)
                }
            }
        }
    }

    private var emptyConversationView: some View {
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Text(vm.activeTunnelURL.isEmpty ? "尚未绑定活跃的 Colab 算力隧道" : "云端算力已映射至本机")
                    .font(DSHFont.light(21))
                    .foregroundStyle(DSHPalette.inkPrimary)
                Text(
                    vm.activeTunnelURL.isEmpty
                        ? "点击左侧「启动部署向导」可一键连接 Colab 并自动部署模型，也可直接在右侧日志面板填入现成隧道地址"
                        : "可以直接在下方对话，也可以把本机固定地址填进 Cherry Studio、Cursor 或任意 OpenAI SDK"
                )
                .font(DSHFont.regular(13))
                .foregroundStyle(DSHPalette.inkSecondary)
                .multilineTextAlignment(.center)
            }

            DSHCard(padding: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("外部工具接入参数（固定不变）")
                            .font(DSHFont.medium(12.5))
                            .foregroundStyle(DSHPalette.inkPrimary)
                        Spacer()
                        Button("复制 Base URL") {
                            vm.copyToPasteboard(vm.localBaseURL, label: "已复制 \(vm.localBaseURL)")
                        }
                        .buttonStyle(.plain)
                        .font(DSHFont.medium(12))
                        .foregroundStyle(DSHPalette.accent)
                    }

                    Text("Base URL:  \(vm.localBaseURL)\nAPI Key:   ollama（任意非空字符串）\nModel:     \(vm.deployedModelTag.isEmpty ? vm.effectiveModelTag : vm.deployedModelTag)")
                        .font(DSHFont.mono(12))
                        .foregroundStyle(DSHPalette.inkSecondary)
                        .textSelection(.enabled)
                        .lineSpacing(3)
                }
            }

            if vm.activeTunnelURL.isEmpty {
                DSHButton(title: "打开开机运行向导", icon: "wand.and.stars", role: .primary) {
                    vm.isShowingWizard = true
                }
            } else {
                HStack(spacing: 10) {
                    DSHButton(title: "测试：用一句话介绍你自己", role: .elevated) {
                        vm.composerText = "用一句话介绍你自己"
                        vm.sendChatMessage()
                    }
                    DSHButton(title: "测试：写一段快速排序并解释复杂度", role: .elevated) {
                        vm.composerText = "用 Python 写一段简洁的快速排序，并用两句话说明平均与最坏时间复杂度"
                        vm.sendChatMessage()
                    }
                }
            }
        }
    }

    private var composerBar: some View {
        DSHCard(padding: 10) {
            VStack(spacing: 8) {
                ComposerTextView(
                    text: $vm.composerText,
                    placeholder: "输入消息…（Enter 发送，Shift+Enter 换行）",
                    onSubmit: {
                        vm.sendChatMessage()
                    }
                )
                .frame(minHeight: 54, maxHeight: 130)

                HStack {
                    Text(vm.isStreamingChat ? "正在流式生成…" : "Enter 发送 · Shift+Enter 换行")
                        .font(DSHFont.regular(11.5))
                        .foregroundStyle(DSHPalette.inkTertiary)

                    Spacer()

                    if vm.isStreamingChat {
                        DSHButton(title: "停止", icon: "stop.fill", role: .danger) {
                            vm.sendChatMessage()
                        }
                    } else {
                        DSHButton(
                            title: "发送",
                            icon: "arrow.up",
                            role: .primary,
                            isDisabled: vm.composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ) {
                            vm.sendChatMessage()
                        }
                    }
                }
                .padding(.horizontal, 4)
            }
        }
        .frame(maxWidth: 780)
        .shadow(color: Color.black.opacity(0.04), radius: 8, x: 0, y: 2)
    }

    // MARK: - Right Inspector Drawer (Status & Live Logs)

    private var inspectorDrawer: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("连接诊断与实时日志")
                    .font(DSHFont.medium(13))
                    .foregroundStyle(DSHPalette.inkPrimary)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        vm.showInspectorDrawer = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DSHPalette.inkTertiary)
                }
                .buttonStyle(.plain)
            }

            DSHCard(padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("上游隧道状态")
                        .font(DSHFont.medium(12))
                        .foregroundStyle(DSHPalette.inkSecondary)

                    if vm.activeTunnelURL.isEmpty {
                        Text("当前未绑定活跃隧道")
                            .font(DSHFont.regular(12))
                            .foregroundStyle(DSHPalette.inkTertiary)
                    } else {
                        Text(vm.activeTunnelURL)
                            .font(DSHFont.mono(11))
                            .foregroundStyle(DSHPalette.inkPrimary)
                            .textSelection(.enabled)
                    }

                    HStack(spacing: 8) {
                        DSHButton(title: "自检本机网关", role: .elevated) {
                            Task {
                                let ok = await vm.verifyLocalGatewayModels()
                                vm.showToast(
                                    ok ? "本机网关 /v1/models 响应正常" : "本机网关暂未连通上游模型",
                                    isError: !ok
                                )
                            }
                        }
                        if !vm.activeTunnelURL.isEmpty {
                            DSHButton(title: "复制隧道", role: .subtle) {
                                vm.copyToPasteboard(vm.activeTunnelURL, label: "已复制公网临时隧道地址")
                            }
                        }
                    }

                    if vm.hasStoppableRemoteState {
                        Divider().overlay(DSHPalette.hairlineL2)
                        HStack(spacing: 8) {
                            DSHButton(
                                title: "仅停进程",
                                icon: "stop.fill",
                                role: .elevated,
                                isDisabled: vm.isStopping
                            ) {
                                vm.stopRemoteProcessesOnly()
                            }
                            DSHButton(
                                title: "释放算力",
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

            Text("执行日志")
                .font(DSHFont.medium(12))
                .foregroundStyle(DSHPalette.inkSecondary)

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(vm.runtimeLogs.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(DSHFont.mono(11))
                            .foregroundStyle(DSHPalette.inkSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .textSelection(.enabled)
                .padding(10)
            }
            .frame(maxHeight: .infinity)
            .background(DSHPalette.codeBg)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(DSHPalette.hairlineL2, lineWidth: 0.5)
            )
        }
        .padding(14)
        .background(DSHPalette.sidebarBg)
    }

    private func shortModelDisplay(_ full: String) -> String {
        if let slash = full.lastIndex(of: "/") {
            return String(full[full.index(after: slash)...])
        }
        return full
    }
}

// MARK: - Single Message Bubble Row

private struct MessageRowView: View {
    let message: ChatMessage
    let isStreaming: Bool
    let onCopy: (String) -> Void
    @State private var showReasoning: Bool = false

    var body: some View {
        if message.role == "user" {
            HStack {
                Spacer(minLength: 60)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(message.content)
                        .font(DSHFont.regular(14.5))
                        .lineSpacing(4)
                        .foregroundStyle(DSHPalette.inkPrimary)
                        .textSelection(.enabled)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(DSHPalette.userBubble)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(DSHPalette.hairlineL2, lineWidth: 0.5)
                        )
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("助手")
                        .font(DSHFont.medium(12))
                        .foregroundStyle(DSHPalette.inkTertiary)
                    if isStreaming {
                        StateDot(status: .pulsing)
                    }
                }

                DSHCard(padding: 15) {
                    VStack(alignment: .leading, spacing: 10) {
                        if !message.reasoning.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        showReasoning.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: showReasoning ? "chevron.down" : "chevron.right")
                                            .font(.system(size: 10, weight: .medium))
                                        Text(isStreaming && message.content.isEmpty ? "正在思考…" : "思考过程")
                                            .font(DSHFont.medium(12))
                                    }
                                    .foregroundStyle(DSHPalette.inkTertiary)
                                }
                                .buttonStyle(.plain)

                                if showReasoning {
                                    Text(message.reasoning)
                                        .font(DSHFont.regular(12.5))
                                        .lineSpacing(3)
                                        .foregroundStyle(DSHPalette.inkTertiary)
                                        .textSelection(.enabled)
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(DSHPalette.canvasBg)
                                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                }
                            }
                        }

                        if message.isError {
                            Text(message.content)
                                .font(DSHFont.regular(13.5))
                                .foregroundStyle(DSHPalette.danger)
                                .textSelection(.enabled)
                        } else if !message.content.isEmpty {
                            MarkdownBlocksView(text: message.content, onCopy: onCopy)
                        } else if isStreaming && message.reasoning.isEmpty {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("等待首字响应…")
                                    .font(DSHFont.regular(12.5))
                                    .foregroundStyle(DSHPalette.inkTertiary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !message.content.isEmpty && !isStreaming {
                    Button {
                        onCopy(message.content)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 10.5))
                            Text("复制回复")
                                .font(DSHFont.regular(11.5))
                        }
                        .foregroundStyle(DSHPalette.inkTertiary)
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 4)
                }
            }
        }
    }
}
