import SwiftUI
import AppKit

// MARK: - DSH StateDot

enum DotStatus {
    case offline
    case pulsing
    case online
    case error
}

struct StateDot: View {
    let status: DotStatus
    @State private var pulse = false

    private var color: Color {
        switch status {
        case .offline: return DSHPalette.inkTertiary.opacity(0.55)
        case .pulsing: return DSHPalette.warn
        case .online: return DSHPalette.ok
        case .error: return DSHPalette.danger
        }
    }

    var body: some View {
        ZStack {
            if status == .pulsing {
                Circle()
                    .fill(color.opacity(0.28))
                    .frame(width: 13, height: 13)
                    .scaleEffect(pulse ? 1.15 : 0.7)
                    .opacity(pulse ? 0.2 : 0.8)
                    .animation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: pulse)
            }
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
        }
        .frame(width: 13, height: 13)
        .onAppear {
            pulse = (status == .pulsing)
        }
        .onChange(of: status) { _, newVal in
            pulse = (newVal == .pulsing)
        }
    }
}

// MARK: - DSH Hairline Buttons

enum DSHButtonRole {
    case primary
    case elevated
    case subtle
    case danger
}

struct DSHButton: View {
    let title: String
    var icon: String? = nil
    var role: DSHButtonRole = .elevated
    var fullWidth: Bool = false
    var isDisabled: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .medium))
                }
                Text(title)
                    .font(DSHFont.medium(13))
                    .lineLimit(1)
            }
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .foregroundStyle(foregroundColor)
            .background(backgroundFill)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.48 : 1.0)
        .onHover { hovering in
            isHovered = hovering
        }
    }

    private var foregroundColor: Color {
        switch role {
        case .primary:
            return Color(nsColor: NSColor(name: nil) { traits in
                traits.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                    ? NSColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1.0)
                    : NSColor.white
            })
        case .elevated, .subtle:
            return DSHPalette.inkPrimary
        case .danger:
            return Color.white
        }
    }

    private var backgroundFill: Color {
        switch role {
        case .primary:
            return isHovered ? DSHPalette.inkPrimary.opacity(0.84) : DSHPalette.inkPrimary
        case .elevated:
            return isHovered ? DSHPalette.floatingHover : DSHPalette.elevatedSurface
        case .subtle:
            return isHovered ? DSHPalette.floatingHover : Color.clear
        case .danger:
            return isHovered ? DSHPalette.danger.opacity(0.88) : DSHPalette.danger
        }
    }

    private var borderColor: Color {
        switch role {
        case .primary, .danger:
            return Color.clear
        case .elevated:
            return isHovered ? DSHPalette.hairlineL4 : DSHPalette.hairlineL2
        case .subtle:
            return isHovered ? DSHPalette.hairlineL2 : Color.clear
        }
    }
}

// MARK: - DSH Card Container (0.5pt Hairline)

struct DSHCard<Content: View>: View {
    var padding: CGFloat = 14
    var isSelected: Bool = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .background(DSHPalette.elevatedSurface)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isSelected ? DSHPalette.accent : DSHPalette.hairlineL2,
                        lineWidth: isSelected ? 1.2 : 0.5
                    )
            )
    }
}

// MARK: - App-Wide Toast Overlay

struct ToastOverlayView: View {
    let toast: ToastItem?

    var body: some View {
        if let toast = toast {
            HStack(spacing: 8) {
                StateDot(status: toast.isError ? .error : .online)
                Text(toast.message)
                    .font(DSHFont.regular(13))
                    .foregroundStyle(DSHPalette.inkPrimary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.regularMaterial)
            .clipShape(Capsule())
            .overlay(
                Capsule().strokeBorder(
                    toast.isError ? DSHPalette.danger.opacity(0.5) : DSHPalette.hairlineL4,
                    lineWidth: 0.5
                )
            )
            .shadow(color: Color.black.opacity(0.08), radius: 10, x: 0, y: 4)
            .padding(.top, 14)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

// MARK: - Lightweight Markdown & Code Fence Renderer

struct MarkdownBlocksView: View {
    let text: String
    let onCopy: (String) -> Void

    struct Segment: Identifiable {
        let id = UUID()
        let isCode: Bool
        let language: String
        let body: String
    }

    private var segments: [Segment] {
        guard !text.isEmpty else { return [] }
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let parts = normalized.components(separatedBy: "```")
        var result: [Segment] = []
        for (idx, part) in parts.enumerated() {
            if idx % 2 == 1 {
                var code = part
                var lang = "code"
                if let nl = code.firstIndex(of: "\n") {
                    let first = code[..<nl].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !first.isEmpty && first.count <= 24 && !first.contains(" ") {
                        lang = first
                        code = String(code[code.index(after: nl)...])
                    } else if first.isEmpty {
                        code = String(code[code.index(after: nl)...])
                    }
                }
                if code.hasSuffix("\n") {
                    code.removeLast()
                }
                result.append(Segment(isCode: true, language: lang, body: code))
            } else {
                let clean = part.trimmingCharacters(in: .newlines)
                if !clean.isEmpty {
                    result.append(Segment(isCode: false, language: "", body: clean))
                }
            }
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(segments) { seg in
                if seg.isCode {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text(seg.language)
                                .font(DSHFont.mono(11.5))
                                .foregroundStyle(DSHPalette.inkTertiary)
                            Spacer()
                            Button {
                                onCopy(seg.body)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 10.5))
                                    Text("复制")
                                        .font(DSHFont.regular(11.5))
                                }
                                .foregroundStyle(DSHPalette.inkSecondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(DSHPalette.hairlineL2.opacity(0.35))

                        ScrollView(.horizontal, showsIndicators: true) {
                            Text(seg.body)
                                .font(DSHFont.mono(12.5))
                                .foregroundStyle(DSHPalette.inkPrimary)
                                .textSelection(.enabled)
                                .padding(12)
                        }
                    }
                    .background(DSHPalette.codeBg)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(DSHPalette.hairlineL2, lineWidth: 0.5)
                    )
                } else {
                    Text(seg.body)
                        .font(DSHFont.regular(14.5))
                        .lineSpacing(4)
                        .foregroundStyle(DSHPalette.inkPrimary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - IME-Safe Enter-to-Send Native TextView

struct ComposerTextView: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        let tv = SubmitTextView()
        tv.delegate = context.coordinator
        tv.onSubmitKey = {
            context.coordinator.parent.onSubmit()
        }
        tv.isRichText = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.font = NSFont(name: "Helvetica Neue", size: 14.5) ?? NSFont.systemFont(ofSize: 14.5)
        tv.textColor = NSColor.labelColor
        tv.insertionPointColor = NSColor.labelColor
        tv.textContainerInset = NSSize(width: 4, height: 6)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.placeholderString = placeholder

        scroll.documentView = tv
        context.coordinator.textView = tv
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = context.coordinator.textView else { return }
        if tv.string != text && !tv.hasMarkedText() {
            tv.string = text
            tv.needsDisplay = true
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerTextView
        weak var textView: SubmitTextView?

        init(_ parent: ComposerTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            parent.text = tv.string
            tv.needsDisplay = true
        }
    }
}

final class SubmitTextView: NSTextView {
    var onSubmitKey: (() -> Void)?
    var placeholderString: String = ""

    override func keyDown(with event: NSEvent) {
        let isReturn = (event.keyCode == 36 || event.keyCode == 76)
        let shiftHeld = event.modifierFlags.contains(.shift)
        if isReturn && !shiftHeld && !hasMarkedText() {
            onSubmitKey?()
            return
        }
        super.keyDown(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty && !placeholderString.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font ?? NSFont.systemFont(ofSize: 14.5),
                .foregroundColor: NSColor.tertiaryLabelColor
            ]
            let rect = NSRect(x: 9, y: 6, width: bounds.width - 18, height: bounds.height - 12)
            placeholderString.draw(in: rect, withAttributes: attrs)
        }
    }
}
