import SwiftUI
import AppKit

// MARK: - DeepSeek Harness & Apple Minimalist Design Tokens

enum DSHPalette {
    static let inkPrimary = Color(nsColor: NSColor(name: nil) { traits in
        traits.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.976, green: 0.980, blue: 0.984, alpha: 1.0) // #F9FAFB
            : NSColor(srgbRed: 0.059, green: 0.067, blue: 0.082, alpha: 1.0) // #0F1115
    })

    static let inkSecondary = Color(nsColor: NSColor(name: nil) { traits in
        traits.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.812, green: 0.827, blue: 0.839, alpha: 1.0) // #CFD3D6
            : NSColor(srgbRed: 0.380, green: 0.400, blue: 0.420, alpha: 1.0) // #61666B
    })

    static let inkTertiary = Color(nsColor: NSColor(name: nil) { traits in
        traits.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.678, green: 0.698, blue: 0.722, alpha: 1.0) // #ADB2B8
            : NSColor(srgbRed: 0.506, green: 0.522, blue: 0.549, alpha: 1.0) // #81858C
    })

    static let canvasBg = Color(nsColor: NSColor(name: nil) { traits in
        traits.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.094, green: 0.098, blue: 0.106, alpha: 1.0) // #18191B
            : NSColor(srgbRed: 0.965, green: 0.965, blue: 0.957, alpha: 1.0) // #F6F6F4
    })

    static let sidebarBg = Color(nsColor: NSColor(name: nil) { traits in
        traits.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.118, green: 0.122, blue: 0.133, alpha: 1.0) // #1E1F22
            : NSColor(srgbRed: 0.941, green: 0.941, blue: 0.929, alpha: 1.0) // #F0F0ED
    })

    static let elevatedSurface = Color(nsColor: NSColor(name: nil) { traits in
        traits.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.145, green: 0.153, blue: 0.165, alpha: 1.0) // #25272A
            : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)       // #FFFFFF
    })

    static let floatingHover = Color(nsColor: NSColor(name: nil) { traits in
        traits.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.208, green: 0.212, blue: 0.220, alpha: 1.0) // #353638
            : NSColor(srgbRed: 0.945, green: 0.953, blue: 0.961, alpha: 1.0) // #F1F3F5
    })

    static let codeBg = Color(nsColor: NSColor(name: nil) { traits in
        traits.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.075, green: 0.080, blue: 0.088, alpha: 1.0)
            : NSColor(srgbRed: 0.945, green: 0.945, blue: 0.933, alpha: 1.0)
    })

    static let userBubble = Color(nsColor: NSColor(name: nil) { traits in
        traits.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.165, green: 0.196, blue: 0.224, alpha: 1.0)
            : NSColor(srgbRed: 0.914, green: 0.929, blue: 0.941, alpha: 1.0)
    })

    static let hairlineL2 = Color(nsColor: NSColor(name: nil) { traits in
        traits.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.12)      // #FFFFFF1F
            : NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.10)      // #0000001A
    })

    static let hairlineL4 = Color(nsColor: NSColor(name: nil) { traits in
        traits.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.20)      // #FFFFFF33
            : NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.16)      // #00000029
    })

    static let accent = Color(nsColor: NSColor(name: nil) { traits in
        traits.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.490, green: 0.616, blue: 0.718, alpha: 1.0)
            : NSColor(srgbRed: 0.282, green: 0.376, blue: 0.451, alpha: 1.0)
    })

    static let ok = Color(nsColor: NSColor(name: nil) { traits in
        traits.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.43, green: 0.73, blue: 0.56, alpha: 1.0)
            : NSColor(srgbRed: 0.22, green: 0.47, blue: 0.33, alpha: 1.0)
    })

    static let warn = Color(nsColor: NSColor(name: nil) { traits in
        traits.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.87, green: 0.67, blue: 0.33, alpha: 1.0)
            : NSColor(srgbRed: 0.68, green: 0.46, blue: 0.12, alpha: 1.0)
    })

    static let danger = Color(nsColor: NSColor(name: nil) { traits in
        traits.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.86, green: 0.46, blue: 0.46, alpha: 1.0)
            : NSColor(srgbRed: 0.64, green: 0.25, blue: 0.25, alpha: 1.0)
    })
}

enum DSHFont {
    static func regular(_ size: CGFloat) -> Font {
        .custom("Helvetica Neue", size: size).weight(.regular)
    }
    static func medium(_ size: CGFloat) -> Font {
        .custom("Helvetica Neue", size: size).weight(.medium)
    }
    static func light(_ size: CGFloat) -> Font {
        .custom("Helvetica Neue", size: size).weight(.light)
    }
    static func mono(_ size: CGFloat) -> Font {
        .system(size: size, weight: .regular, design: .monospaced)
    }
}

// MARK: - Domain Models

struct ModelPreset: Identifiable, Equatable, Codable {
    let id: String
    let title: String
    let ollamaTag: String
    let sizeLabel: String
    let minVRAMGiB: Int
    let badge: String
    let summary: String

    static let presets: [ModelPreset] = [
        ModelPreset(
            id: "qwen4-35b-q8",
            title: "Qwen4-35B-A3B Uncensored · Q8_0",
            ollamaTag: "hf.co/OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF:Q8_0",
            sizeLabel: "59.4 GB（实测显存 ~37.8 GB）",
            minVRAMGiB: 40,
            badge: "推荐 · A100 80GB",
            summary: "高保真 8-bit 量化去拒答版，MoE 3B 激活参数，适合 ≥40GB 显存运行时"
        ),
        ModelPreset(
            id: "qwen4-35b-q4",
            title: "Qwen4-35B-A3B Uncensored · Q4_K_M",
            ollamaTag: "hf.co/OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF:Q4_K_M",
            sizeLabel: "36.0 GB",
            minVRAMGiB: 40,
            badge: "A100 40/80GB",
            summary: "4-bit 均衡量化版，下载更快，留出更充裕的长上下文 KV 显存"
        ),
        ModelPreset(
            id: "qwen25-coder-32b",
            title: "Qwen2.5-Coder-32B-Instruct · Q4_K_M",
            ollamaTag: "qwen2.5-coder:32b",
            sizeLabel: "19.8 GB",
            minVRAMGiB: 22,
            badge: "L4 / A100",
            summary: "代码与工程主力模型，L4（24GB）或 A100 均可全层 GPU 运行"
        ),
        ModelPreset(
            id: "qwen25-7b",
            title: "Qwen2.5-7B-Instruct · Q4_K_M",
            ollamaTag: "qwen2.5:7b",
            sizeLabel: "4.7 GB",
            minVRAMGiB: 8,
            badge: "T4 免费卡可用",
            summary: "轻量快速响应，免费 T4（16GB）也可秒级拉起验证"
        ),
        ModelPreset(
            id: "custom",
            title: "自定义 HuggingFace GGUF / Ollama 模型",
            ollamaTag: "",
            sizeLabel: "按模型而定",
            minVRAMGiB: 0,
            badge: "自定义",
            summary: "填入任意 hf.co/<作者>/<仓库>:<量化标签> 或 Ollama 官方模型名"
        )
    ]
}

struct GPUInfo: Equatable, Codable {
    var name: String
    var memoryUsedMiB: Int
    var memoryTotalMiB: Int

    var totalGiBString: String {
        String(format: "%.1f GB", Double(memoryTotalMiB) / 1024.0)
    }

    var usedGiBString: String {
        String(format: "%.1f GB", Double(memoryUsedMiB) / 1024.0)
    }

    var usageFraction: Double {
        guard memoryTotalMiB > 0 else { return 0 }
        return min(max(Double(memoryUsedMiB) / Double(memoryTotalMiB), 0), 1)
    }

    var meets40GB: Bool {
        memoryTotalMiB >= 39000
    }
}

enum WizardStep: Int, CaseIterable {
    case connect = 0
    case selectModel = 1
    case deploy = 2

    var numberLabel: String {
        switch self {
        case .connect: return "01"
        case .selectModel: return "02"
        case .deploy: return "03"
        }
    }

    var title: String {
        switch self {
        case .connect: return "连接算力"
        case .selectModel: return "选择模型"
        case .deploy: return "自动部署"
        }
    }
}

enum PipelineStageStatus: Equatable {
    case pending
    case running(detail: String, progress: Double?)
    case done(summary: String)
    case failed(reason: String)
}

struct PipelineStage: Identifiable, Equatable {
    let id: String
    let title: String
    var status: PipelineStageStatus
}

struct ChatMessage: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var role: String // "user" | "assistant"
    var content: String
    var reasoning: String = ""
    var isError: Bool = false
    var createdAt: Date = Date()
}

struct ChatThread: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var messages: [ChatMessage]
    var updatedAt: Date = Date()

    static func fresh() -> ChatThread {
        ChatThread(title: "新对话", messages: [])
    }
}

struct ToastItem: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let isError: Bool
}
