import AppKit

@main
enum NewEridu {
    @MainActor static func main() {
        let app = NSApplication.shared
        if isAudit && CommandLine.arguments.contains("--system-check") { app.setActivationPolicy(.prohibited) }
        let desk = Desk()
        app.delegate = desk
        withExtendedLifetime(desk) { app.run() }
    }
}
