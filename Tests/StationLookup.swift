import Foundation

/// Pure filesystem tests. Every path is rooted in a new, private fixture.
enum StationLookup {
    static func run() throws {
        let fm = FileManager.default
        let area = appHome
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: area, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: area) }

        var count = 0
        func check(_ label: String, _ ok: Bool) throws {
            guard ok else {
                print("未通过", label)
                throw CocoaError(.fileReadCorruptFile)
            }
            count += 1
            print("通过", label)
        }
        func dir(_ path: String, under base: URL = area) -> URL {
            base.appendingPathComponent(path, isDirectory: true)
        }
        let name = "实验 记录 #1.pdf"
        func file(_ folder: URL, _ leaf: String = name) -> URL {
            folder.appendingPathComponent(leaf, isDirectory: false)
        }
        @discardableResult
        func make(_ url: URL, _ content: String = "ABCD", _ seconds: Int = 50) throws -> URL {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url, options: .withoutOverwriting)
            try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000 + Double(seconds))],
                                 ofItemAtPath: url.path)
            return url
        }
        let root = dir("Data/Documents/xwechat_files")
        let account = dir("alice", under: root)
        let other = dir("bob", under: root)
        let files = dir("msg/file", under: account)
        let request = file(dir("temp/drag", under: account))
        let jan = try make(file(dir("2026-01", under: files)), "AAA1", 20)
        let feb = try make(file(dir("2026-02", under: files)), "AAA2", 10)
        let mar = try make(file(dir("2026-03", under: files)), "AAA3", 20)
        let larger = try make(file(dir("2026-04", under: files)), "longer", 30)
        let foreign = try make(file(dir("msg/file/2026-05", under: other)), "BBB1", 40)
        let missing = file(dir("未标识账号的临时区"))
        func find(_ source: URL = request, _ selected: URL = root) throws -> [StationWeChatLookup.Match] {
            try StationWeChatLookup.find(source, under: selected)
        }
        func urls(_ source: URL = request, _ selected: URL = root) throws -> [URL] {
            try find(source, selected).map(\.url)
        }

        for path in ["2026-00", "2026-13", "2026-1", "2O26-12", ".hidden", "2026-08/nested"] {
            try make(file(dir(path, under: files)))
        }
        try make(file(dir("msg/file/2026-07", under: dir(".hidden", under: root))))
        try make(file(dir("2026-06", under: files), name.uppercased()))
        try make(file(dir("2026-09", under: files)), "")
        try make(file(dir("2026-10", under: files), "另一份.pdf"))
        let refused = try make(file(dir("2026-11", under: files)))
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: refused.path)
        let expected = [larger, jan, mar, feb]
        try check("已知账号仅查同账号和完整同名文件，跳过空文件、权限不足及异常月份", try urls() == expected)
        try check("未知账号按修改时间倒序，同时间按路径排序，跳过隐藏账号", try urls(missing) == [foreign] + expected)
        try check("父目录可定位到 Data/Documents/xwechat_files", try urls(request, area) == expected)
        try check("选中另一个账号的子目录时拒绝匹配", try urls(request, foreign.deletingLastPathComponent()).isEmpty)
        try check("指定目录可限制到一个月份", try urls(request, jan.deletingLastPathComponent()) == [jan])
        try check("选中 msg 或 file 时仅查看文件目录和月份", try urls(request, files.deletingLastPathComponent()) == expected
                  && urls(request, files) == expected)
        try check("未知大小不误标任何同名文件为原地址", try find().allSatisfy { !$0.exact && $0.current() })

        let legacy = dir("WeChat Files", under: dir("旧版"))
        let storage = dir("alice/FileStorage", under: legacy)
        let old = try make(file(dir("File/2025-12", under: storage)))
        try check("旧版 FileStorage/File 与新目录同账号匹配", try urls(request, legacy) == [old]
                  && urls(request, storage) == [old])
        try make(request, "TEST", 1)
        let matches = try find()
        try check("已知字节数排除较大文件，较旧的精确地址仍排首位", matches.map(\.url) == [request, jan, mar, feb]
                  && matches.filter(\.exact).map(\.url) == [request] && matches.allSatisfy { $0.bytes == 4 })
        let hardLink = file(dir("2026-12", under: files))
        try fm.createDirectory(at: hardLink.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.linkItem(at: request, to: hardLink)
        try check("同一个磁盘文件的硬链接去重且保留精确地址", try urls() == [request, jan, mar, feb])
        try fm.removeItem(at: hardLink)
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: request.path)
        try check("原地址不可读时仍按已知字节数筛选候选", try urls() == [jan, mar, feb])
        try check("原地址失去读取权限后旧候选失效", !matches[0].current())
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: request.path)

        let photo = "fixture-photo.jpg"
        let session = dir("temp/drag/会话 #1/原图", under: account)
        let nested = try make(file(session, photo), "JPEG", 1)
        let alternate = try make(file(dir("2026-02", under: files), photo), "COPY")
        try make(file(dir("temp/drag/另一会话/原图", under: account), photo), "ELSE")
        let shots = try find(nested)
        try check("多层拖放目录的确切地址优先，同名其他会话不被遍历",
                  shots.map(\.url) == [nested, alternate] && shots.map(\.exact) == [true, false]
                  && shots.allSatisfy { $0.current() })
        let dragRoot = request.deletingLastPathComponent()
        try check("仅授权拖放父目录也能找到精确地址", try urls(nested, dragRoot) == [nested])
        try check("精确查找不跨账号、不越出授权月份", try urls(nested, other).isEmpty
                  && urls(nested, alternate.deletingLastPathComponent()) == [alternate])
        let outside = try make(file(dir("temp/drag-extra/会话", under: account), photo))
        try check("名称前缀相同的邻近目录不在授权范围内", try urls(outside, dragRoot).isEmpty)
        let link = dir("链接", under: dragRoot)
        try fm.createSymbolicLink(at: link, withDestinationURL: outside.deletingLastPathComponent())
        try check("非常规路径也不能经过目录链接跳出授权范围", try urls(file(link, photo), dragRoot).isEmpty)
        let invisible = try make(file(dir(".hidden/a", under: dragRoot), photo))
        let internalFile = try make(file(dir("db_storage/a", under: dragRoot), photo))
        try check("非常规地址跳过隐藏目录和数据库目录", try urls(invisible, dragRoot).isEmpty
                  && urls(internalFile, dragRoot).isEmpty)
        let partial = try make(file(session, photo + ".part"))
        let placeholder = try make(file(session, "空占位.jpg"), "")
        try check("非常规路径下未写完的附件和空占位仍被排除", try urls(partial).isEmpty
                  && urls(placeholder).isEmpty)
        try fm.removeItem(at: nested)
        try check("精确地址失效后不把其他版本当原件",
                  !shots[0].current() && (try find(nested)).map(\.exact) == [false])

        let blocked = ["x.DAT", "X.tmp", "x.temp", "x.part", "x.Partial", "x.download", "x.CRDOWNLOAD",
                       "x.downloading", "x.db", "x.sqlite", "x.SQLITE3", "x.db-wal", "x.db-shm"]
        for leaf in blocked { try make(file(account, leaf)) }
        try check("排除未完成下载、内部数据文件和数据库，即使地址精确",
                  try blocked.allSatisfy { try urls(file(account, $0)).isEmpty })
        try check("拒绝远程及附带查询或片段的地址",
                  try urls(URL(string: "https://example.invalid/" + request.lastPathComponent.addingPercentEncoding(
                    withAllowedCharacters: .alphanumerics)!)!).isEmpty
                  && urls(URL(string: request.absoluteString + "?key=1")!).isEmpty
                  && urls(URL(string: request.absoluteString + "#test")!).isEmpty)

        let linkDir = dir("2026-07", under: files)
        try fm.createSymbolicLink(at: linkDir, withDestinationURL: foreign.deletingLastPathComponent())
        try fm.createSymbolicLink(at: hardLink, withDestinationURL: foreign)
        try check("拒绝文件链接和中间目录链接", try urls() == [request, jan, mar, feb])
        try check("拖来的地址是链接时也不能借同名文件匹配", try urls(hardLink).isEmpty && urls(file(linkDir)).isEmpty)
        do {
            _ = try urls(request, linkDir)
            try check("拒绝把目录链接当作授权根目录", false)
        } catch CocoaError.fileReadNoPermission {
            try check("拒绝把目录链接当作授权根目录", true)
        }
        try fm.moveItem(at: jan, to: file(area, "原一.pdf"))
        try make(jan, "AAA9", 20)
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_100)], ofItemAtPath: mar.path)
        try fm.removeItem(at: feb)
        try check("候选被替换、修改或删除时重新核对，未改动的原件仍有效", matches[0].current()
                  && matches.dropFirst().allSatisfy { !$0.current() })
        try check("查找不会改写同账号或其他账号的原件", try Data(contentsOf: request) == Data("TEST".utf8)
                  && Data(contentsOf: foreign) == Data("BBB1".utf8))
        print("微信文件匹配通过", count, "项，全部使用隔离样本")
    }
}
