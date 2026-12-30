import Foundation

/// Never start the desktop app or open a user's settings for these checks.
@main
enum RunChecks {
    @MainActor static func main() throws {
        guard isAudit, CommandLine.arguments.contains("--system-check"),
              let token = ProcessInfo.processInfo.environment["ERIDU_TEST_SESSION"],
              let id = UUID(uuidString: token),
              let path = ProcessInfo.processInfo.environment["TMPDIR"],
              appHome.lastPathComponent == "Eridu-QA-" + id.uuidString,
              appHome.resolvingSymlinksInPath().path ==
                  URL(fileURLWithPath: path).resolvingSymlinksInPath().path else {
            print("需要独立的临时目录，请用 Tests/run.sh 运行。")
            exit(2)
        }
        ScreenValidation.run()
        PetGeometry.run()
        try FrameValidation.run()
        try DropCoreValidation.run()
        try StationLookup.run()
        print("全部测试通过")
    }
}
