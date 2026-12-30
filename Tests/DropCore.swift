import Foundation

/// No windows, AppKit, event synthesis or pasteboards. Uses only new files.
enum DropCoreValidation {
    static func run() throws {
        var count = 0
        func check(_ name: String, _ passed: Bool) {
            if !passed { print("未通过", name); exit(1) }
            print("通过", name)
            count += 1
        }
        print("拖放文件校验")
        let fm = FileManager.default
        let root = appHome.appendingPathComponent("Eridu-DropCore-\(UUID())")
        let staging = root.appendingPathComponent("staging", isDirectory: true)
        let batch = staging.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: batch, withIntermediateDirectories: true)
        let binding = try StationDrop(batch)
        defer { try? fm.removeItem(at: root) }
        // Use an alias for the parent, never a symlink in place of the promised file.
        let alias = root.appendingPathComponent("alias", isDirectory: true)
        try fm.createSymbolicLink(at: alias, withDestinationURL: staging)
        let other = alias.appendingPathComponent(batch.lastPathComponent, isDirectory: true)
        check("父目录有别名时仍能识别同一交付目录", binding.owns(other))
        let sample = Data("新建异步落盘样本".utf8)
        let delivered = other.appendingPathComponent("模拟承诺文件.txt")
        let completed = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.1) {
            try? sample.write(to: delivered, options: .withoutOverwriting)
            completed.signal()
        }
        check("延迟写入完成", completed.wait(timeout: .now() + 3) == .success)
        let result = binding.accepted(delivered)
        check("校验回调并返回原目录形式的 URL", result?.path == batch.appendingPathComponent(delivered.lastPathComponent).path)
        guard let file = result else { exit(1) }
        check("保留落盘字节", try Data(contentsOf: file) == sample)
        let missing = root.appendingPathComponent("不存在")
        let external = root.appendingPathComponent("同批次外文件.txt")
        try sample.write(to: external, options: .withoutOverwriting)
        let link = batch.appendingPathComponent("伪造的回调文件")
        try fm.createSymbolicLink(at: link, withDestinationURL: external)
        check("拒绝临时目录之外的回调", binding.accepted(external) == nil)
        check("拒绝回调文件符号链接", binding.accepted(link) == nil)
        check("拒绝不存在的回调文件", binding.accepted(batch.appendingPathComponent("missing.png")) == nil)
        let outbound = StationDrop.dragURLs([file, missing, external, URL(string: "https://example.invalid")!])
        check("拖出筛选仅保留本机有效路径及顺序", outbound == [file, external])
        let copy = root.appendingPathComponent("目标副本")
        try fm.copyItem(at: outbound[0], to: copy)
        check("根据导出 URL 复制后双方字节一致", try Data(contentsOf: copy) == sample && Data(contentsOf: file) == sample)
        let moved = root.appendingPathComponent("原目录移到此处")
        try fm.moveItem(at: batch, to: moved)
        try fm.createDirectory(at: batch, withIntermediateDirectories: false)
        try sample.write(to: file, options: .withoutOverwriting)
        check("拒绝原路径上同名替换的新目录", binding.accepted(file) == nil)
        print("文件系统边界通过", count, "项")
    }
}
