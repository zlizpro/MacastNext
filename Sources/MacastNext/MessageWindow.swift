import SwiftUI
import AppKit

/// A message received via LocalSend ("message" = text/* file with `preview`) or the web page.
struct ReceivedMessage: Identifiable, Codable, Equatable {
    let id: UUID
    let from: String
    let text: String
    let source: String          // "localsend" | "web"
    let at: Date
}

// MARK: - Message list window (幕投 · 消息)

struct MessageListView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if model.messages.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 38, weight: .regular))
                        .foregroundStyle(.secondary)
                    Text(L.t("还没有收到消息", "No messages yet"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(L.t("用手机 LocalSend 发文字消息，或在网页上传页「发消息到电脑」",
                             "Send a text message from LocalSend, or use the web upload page"))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(model.messages.reversed()) { m in
                            MessageRow(message: m)
                        }
                    }
                    .padding(14)
                }
            }
            Divider()
            HStack {
                Text(L.t("\(model.messages.count) 条消息", "\(model.messages.count) message(s)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L.t("清空", "Clear")) { model.clearMessages() }
                    .controlSize(.small)
                    .disabled(model.messages.isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: 360)
        .frame(minHeight: 220)
    }
}

struct MessageRow: View {
    let message: ReceivedMessage
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(message.from)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(Self.timeFormatter.string(from: message.at))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Text(message.text)
                .font(.system(size: 13))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(copied ? L.t("已复制 ✓", "Copied ✓") : L.t("复制", "Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(message.text, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copied = false
                    }
                }
                .controlSize(.small)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()
}

final class MessageWindowController {
    static let shared = MessageWindowController()
    private var window: NSWindow?
    private init() {}

    func show() {
        if window == nil {
            let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 420),
                               styleMask: [.titled, .closable, .miniaturizable, .resizable],
                               backing: .buffered, defer: false)
            win.title = AppIdentity.name + " · " + L.t("消息", "Messages")
            win.isReleasedWhenClosed = false
            win.backgroundColor = .windowBackgroundColor
            win.contentViewController = NSHostingController(rootView: MessageListView(model: AppModel.shared))
            win.setContentSize(NSSize(width: 360, height: 420))
            win.center()
            window = win
        }
        window?.makeKeyAndOrderFront(nil)
    }

    func hide() {
        window?.orderOut(nil)
    }
}
