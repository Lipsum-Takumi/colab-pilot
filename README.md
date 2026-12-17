<div align="center">

<img src="docs/assets/icon.png" alt="Colab Pilot Icon" width="84" height="84" />

# Colab Pilot for macOS

**把 Google Colab 高显存云端 GPU 映射为本机固定不变的 OpenAI 兼容接口与桌面工作台**

[![macOS](https://img.shields.io/badge/macOS-14.0%2B-111111?style=flat-square&logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-5.10-F05138?style=flat-square&logo=swift&logoColor=white)](https://swift.org/)
[![Bundle Size](https://img.shields.io/badge/App%20Size-~2.7%20MB-2F6F4E?style=flat-square)](#编译与安装)
[![License: MIT](https://img.shields.io/badge/License-MIT-4A6073?style=flat-square)](LICENSE)

原生 Swift / SwiftUI 编写 · 零 Electron 依赖 · 零第三方 Swift 依赖

</div>

---

## 为什么做这个工具

Google Colab 提供单卡 40 GB / 80 GB 显存的 A100 / L4 / T4 云端算力，但在浏览器里用它跑开源大模型体验非常割裂：每次重连都要手敲命令安装推理服务、重新拉模型、复制变化无常的临时隧道地址，关掉标签页或忘记释放运行时还会继续消耗计算单元。

**Colab Pilot** 把整套云端 GPU 部署、固定端口代理、对话调试与算力回收封装进一个 ~2.7 MB 的原生 macOS 应用里：

- **无需在网页里敲命令**：通过 Colab MCP WebSocket 协议自动握手，后台全自动完成环境检查、Ollama 部署、模型权重拉取、显存预热与 Cloudflare 隧道建立。
- **本机接口地址永久固定**：无论 Colab 每次重建后 `trycloudflare.com` 临时域名怎么变，本机网关始终保持 `http://127.0.0.1:11435/v1`，Cursor / Codex / Cherry Studio / Python SDK 一次配置即可长期复用。
- **用完一键释放算力停费**：支持「仅停止远端进程（保留机器与权重）」与「停止并释放 Colab 算力（调用 `google.colab.runtime.unassign()` 立即停止计费）」两档关停。

---

## 界面预览

### 1. 三步开机部署向导（连接算力 → 选择模型 → 自动部署）

![Model Selection Wizard](docs/assets/wizard-models.png)

### 2. 类 Codex 桌面工作台与固定本机网关

![Workspace View](docs/assets/workspace.png)

---

## 核心特性

- **三步开机运行向导**
  1. **01 连接算力**：内置原生 `Network.framework` 双栈回环 WebSocket MCP 服务，与浏览器中已登录的 Google Colab 会话自动握手，支持绑定自定义模板笔记本链接，连接后自动运行 `nvidia-smi` 核验显存。
  2. **02 选择模型**：内置 `Qwen4-35B-A3B-Uncensored`（`Q8_0` / `Q4_K_M`）、`Qwen2.5-Coder-32B-Instruct`、`Qwen2.5-7B-Instruct` 预设，支持填入任意 HuggingFace GGUF（`hf.co/<org>/<repo>:<quant>`）或 Ollama 模型标签，并可配置上下文窗口与本机网关端口。
  3. **03 自动部署**：4 阶段可视化状态机（安装 Ollama → 拉取权重实时速度与进度条 → 显存预热与 GPU 加载核验 → 建立 Cloudflare 隧道并绑定本机网关）。
- **本机固定 OpenAI 兼容网关（`http://127.0.0.1:11435/v1`）**
  - 原生 HTTP/1.1 反向代理，支持 SSE 流式透传、CORS `OPTIONS` 预检与 `/v1/models`、`/v1/chat/completions` 路由转发。
- **原生桌面对话与菜单栏常驻**
  - 支持折叠展示思考过程（兼容 `reasoning` / `reasoning_content`）、代码块高亮卡片与一键复制、多轮历史本地持久化；关闭主窗口后本机网关仍在顶部菜单栏保持运行。
- **两档远端关停与算力释放**
  - 左侧机器卡片、向导页、日志抽屉、顶部菜单栏以及全局快捷键 `⌘⇧K` 均可随时终止云端服务或彻底释放 Colab 运行时。

---

## 架构概览

```mermaid
flowchart LR
    A["External Clients\n(Cursor / Codex / SDK)"] -->|"http://127.0.0.1:11435/v1"| B["LocalGatewayServer\n(Native Swift HTTP/SSE Proxy)"]
    U["WorkspaceView\n(Built-in Chat UI)"] -->|"http://127.0.0.1:11435/v1"| B
    B -->|"HTTPS / SSE"| C["Cloudflare Quick Tunnel\n(*.trycloudflare.com)"]
    C --> D["Colab GPU Runtime\nOllama (:11434)"]
    M["ColabMCPBridge\n(Native Swift WebSocket MCP)"] <-->|"JSON-RPC over WS"| E["Google Colab Browser Tab"]
    E -->|"Cell Execution / unassign()"| D
```

---

## 环境要求

- **操作系统**：macOS 14.0 (Sonoma) 或更高版本（Apple Silicon / Intel）
- **开发工具**：Xcode Command Line Tools（Swift 5.10+）
- **云端账号**：已登录 [Google Colab](https://colab.research.google.com/) 的本地浏览器

---

## 下载与安装

### 方式一：直接下载 DMG（推荐 · Apple Silicon）

前往 [GitHub Releases](https://github.com/Lipsum-Takumi/colab-pilot/releases/latest) 下载 `ColabPilot-1.0.0-arm64.dmg`（约 1.1 MB），打开后将 `ColabPilot.app` 拖入 `Applications` 即可。

> **首次打开提示**：由于目前使用本地 ad-hoc 签名、未经 Apple Developer 公证，macOS Gatekeeper 可能会拦截首次启动。拖入 `/Applications` 后，在终端执行一次以下命令即可正常打开：
>
> ```bash
> xattr -cr /Applications/ColabPilot.app
> open /Applications/ColabPilot.app
> ```

### 方式二：从源码编译（Apple Silicon / Intel）

项目零外部 Swift 依赖，直接通过 Swift Package Manager 编译并打包为独立 `.app`（及 `.dmg`）：

```bash
git clone https://github.com/Lipsum-Takumi/colab-pilot.git
cd colab-pilot
./scripts/package_app.sh
# 如需生成 DMG 安装包：
./scripts/package_dmg.sh
open /Applications/ColabPilot.app
```

`scripts/package_app.sh` 会自动完成以下工作：
1. 以 `Release` 模式编译原生二进制（`swift build -c release`）；
2. 用原生 `AppKit` 矢量绘制 Retina `AppIcon.icns`；
3. 生成 `dist/ColabPilot.app` 并自动安装到 `/Applications/ColabPilot.app`。

如果只想在终端快速调试运行，也可以直接执行：

```bash
swift run
```

---

## 接入外部工具

部署完成后，在任意支持 OpenAI 兼容接口的客户端中填入以下参数即可（后续重开 Colab 无需修改）：

- **Base URL**：`http://127.0.0.1:11435/v1`
- **API Key**：`ollama`（任意非空字符串）
- **Model**：当前已部署的模型标签（例如 `hf.co/OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF:Q8_0`）

`curl` 快速验证示例：

```bash
curl http://127.0.0.1:11435/v1/chat/completions \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer ollama" \
  -d '{
    "model": "qwen2.5:7b",
    "messages": [{"role": "user", "content": "Hello from Colab Pilot!"}],
    "stream": false
  }'
```

---

## 常用快捷键

| 快捷键 | 功能 |
| :--- | :--- |
| `⌘N` | 新建对话 |
| `⌘⇧D` | 打开三步开机部署向导 |
| `⌘⇧K` | 停止远端服务并释放 Colab 算力（停止计费） |
| `⌘Q` | 退出 Colab Pilot（仅关闭窗口时保持菜单栏后台运行） |

---

## 目录结构

```text
colab-pilot/
├── Package.swift                             # SwiftPM 配置（macOS 14+, 零外部依赖）
├── Sources/ColabPilot/
│   ├── ColabPilotApp.swift                   # 应用入口、快捷键与菜单栏常驻控制
│   ├── Models.swift                          # 视觉色板、字体规范与核心数据模型
│   ├── ColabMCPBridge.swift                  # 原生 Network.framework WebSocket MCP 服务与单元执行器
│   ├── LocalGatewayServer.swift              # 本机固定端口 HTTP / SSE 流式反向代理网关
│   ├── AppViewModel.swift                    # 向导编排、4 阶段自动部署状态机与流式对话客户端
│   ├── WizardView.swift                      # 三步开机运行向导视图
│   ├── WorkspaceView.swift                   # 类 Codex 桌面工作台与实时日志抽屉
│   └── UIComponents.swift                    # StateDot、0.5pt 细线组件、Toast 与中文输入法安全输入框
├── scripts/
│   └── package_app.sh                        # Release 编译、图标生成与 .app 打包安装脚本
└── docs/assets/                              # README 图标与界面截图
```

---

## 致谢（Acknowledgments）

本项目的实现与设计受益于以下优秀的开源项目、模型与开放协议，在此致以诚挚感谢：

- **[googlecolab/colab-mcp](https://github.com/googlecolab/colab-mcp)** — 提供了 Google Colab 浏览器会话的 WebSocket / MCP JSON-RPC 握手与单元执行协议设计，`ColabMCPBridge.swift` 基于该协议以原生 Swift `Network.framework` 实现。
- **[deepseek-ai/deepseek-harness](https://github.com/deepseek-ai/deepseek-harness)** — 为本项目的三步开机运行向导与低饱和度极简界面秩序提供了重要的设计灵感。
- **[Ollama](https://github.com/ollama/ollama)** — 提供了简洁可靠的模型权重拉取、GPU 显存管理与 OpenAI 兼容推理服务。
- **[Cloudflare cloudflared](https://github.com/cloudflare/cloudflared)** — 提供了免配置的云端临时隧道能力，使 Colab 推理端口得以安全映射至本机固定网关。
- **[Qwen](https://github.com/QwenLM/Qwen2.5)** 与 **[OpenUncensored / HuggingFace GGUF](https://huggingface.co/OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF)** — 提供了开箱即用的高质量开源模型预设与量化生态。
- **[Model Context Protocol (MCP)](https://modelcontextprotocol.io/)** — 提供了清晰、可扩展的本地与浏览器端工具通信标准。

---

## 免责声明

本项目为独立的第三方开源客户端工具，与 Google、Google Colab、DeepSeek、Ollama 或 Cloudflare 无官方隶属关系。使用时请遵守 Google Colab 及相关服务的使用条款，合理管理云端计算单元。

## License

本项目采用 [MIT License](LICENSE) 开源。
