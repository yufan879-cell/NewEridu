// Install a verified local build. Keep the existing .app directory and
// its Finder/Dock identity across upgrades. The previous Contents moves to
// the staged bundle atomically, so it is available for rollback.
import Foundation
import Darwin

guard CommandLine.arguments.count == 3 else { exit(2) }
let fm = FileManager.default
let from = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
let to = URL(fileURLWithPath: CommandLine.arguments[2]).standardizedFileURL
func valid(_ item: URL) -> Bool {
    guard item.lastPathComponent == "新艾利都值班室社区版.app",
        (try? item.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
        (try? item.appendingPathComponent("Contents").resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
        let data = try? Data(contentsOf: item.appendingPathComponent("Contents/Info.plist")),
        let info = try? PropertyListSerialization.propertyList(from: data,format:nil) as? [String:Any],
        info["CFBundleIdentifier"] as? String == "local.eridu.dutyroom.community",
        info["CFBundleExecutable"] as? String == "Eridu"
    else { return false }
    return fm.isExecutableFile(atPath:item.appendingPathComponent("Contents/MacOS/Eridu").path)
}
guard from != to, valid(from) else { exit(3) }
if fm.fileExists(atPath:to.path) {
    guard valid(to) else { exit(4) }
    let ok = renamex_np(from.appendingPathComponent("Contents").path,
                        to.appendingPathComponent("Contents").path,UInt32(RENAME_SWAP))
    if ok != 0 { perror("更新失败，原应用保留"); exit(5) }
    try? fm.setAttributes([.modificationDate:Date()], ofItemAtPath:to.path)
} else {
    try fm.moveItem(at:from,to:to)
}
