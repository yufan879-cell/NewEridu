import AppKit

// The only action is opening a fixed HTTPS page after a user click.
// No payment state, tracking parameters, or personal information is sent by the app.
enum ProjectSupport {
    static let page = URL(string: "https://afdian.com/a/wszzhylcfyyy")!
    static let title = "打赏作者（爱发电）"

    static func open() {
        guard !isAudit else { return }
        if !NSWorkspace.shared.open(page) {
            let alert = NSAlert()
            alert.messageText = "无法打开默认浏览器"
            alert.informativeText = "你可以在浏览器中访问 " + page.absoluteString
            alert.addButton(withTitle: "知道了")
            alert.addButton(withTitle: "复制网址")
            if alert.runModal() == .alertSecondButtonReturn {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(page.absoluteString, forType: .string)
            }
        }
    }
}
