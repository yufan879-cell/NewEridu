import Combine
import Foundation
import SQLite3

struct AIMessage: Codable, Identifiable, Equatable {
    var id = UUID()
    var role: String
    var text: String
    var date = Date()
    var duration: Double = 0
    var emotion = ""
    var tool = ""
    var voiceStyle = ""
}

struct AIThread: Identifiable, Equatable {
    var id: UUID
    var title: String
    var date: Date
    var count: Int
}

struct AIRelationship: Codable, Equatable {
    var mood = "正常"
    var familiarity = 0.0
    var closeness = 0.0
    var willingness = 0.5
    var lastChat: Date?
    var topics: [String] = []
    var turns = 0
    var intensity = 0.0
}

struct AIContext: Equatable {
    var messages: [AIMessage] = []
    var summary = ""
    var memories: [String] = []
}

struct AIMemo: Identifiable, Equatable {
    enum Kind: String, CaseIterable {
        case name = "姓名与称呼", interest = "兴趣偏好", study = "学习目标", date = "重要日期"
        case plan = "计划约定", topic = "共同话题", request = "特别记住"
    }
    var id = UUID()
    var kind: Kind
    var text: String
    var shared = false
    var updated = Date()
    var source: UUID?
    var expires: Date?
}

// The only dynamic SQL fragments are controlled by this module. Chat, IDs,
// actor names and search terms are bound as values. Errors contain no input.
private enum MemoryFault: Error { case open, statement, invalid, duplicate }

private enum Bind {
    case text(String), number(Double), int(Int), null
    func bind(to stmt: OpaquePointer, at index: Int32) throws {
        let status: Int32
        switch self {
        case .text(let value):
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            status = value.withCString { sqlite3_bind_text(stmt, index, $0, Int32(value.utf8.count), transient) }
        case .int(let n): status = sqlite3_bind_int64(stmt, index, Int64(n))
        case .number(let n): status = sqlite3_bind_double(stmt, index, n)
        case .null: status = sqlite3_bind_null(stmt, index)
        }
        guard status == SQLITE_OK else { throw MemoryFault.statement }
    }
}

private struct DBRow {
    let stmt: OpaquePointer
    func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(stmt, i)) }
    func number(_ i: Int32) -> Double { sqlite3_column_double(stmt, i) }
    func string(_ i: Int32) -> String {
        guard let p = sqlite3_column_text(stmt, i) else { return "" }
        return String(decoding: UnsafeBufferPointer(start: p, count: Int(sqlite3_column_bytes(stmt, i))), as: UTF8.self)
    }
    func uuid(_ i: Int32) throws -> UUID {
        guard let value = UUID(uuidString: string(i)) else { throw MemoryFault.invalid }
        return value
    }
}

private final class MemoryDatabase {
    private var handle: OpaquePointer?
    static let filename = "companion.sqlite3"
    private static let tag = 1_163_018_061

    // Never follow an alias to a different database or reset an unrelated file.
    private static func safeFile(_ directory: URL) throws -> URL {
        let fm = FileManager.default
        for folder in [directory.deletingLastPathComponent(), directory] {
            if !fm.fileExists(atPath: folder.path) {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            }
            let attrs = try fm.attributesOfItem(atPath: folder.path)
            guard attrs[.type] as? FileAttributeType == .typeDirectory,
                (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == geteuid()
            else { throw MemoryFault.open }
        }
        let file = directory.appendingPathComponent(filename)
        for suffix in ["", "-journal", "-wal", "-shm"] {
            if let attrs = try? fm.attributesOfItem(atPath: file.path + suffix) {
                guard attrs[.type] as? FileAttributeType == .typeRegular,
                    (attrs[.referenceCount] as? NSNumber)?.intValue == 1,
                    (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == geteuid()
                else { throw MemoryFault.open }
            }
        }
        // Foundation can collapse /private/var back to /var. SQLite with
        // OPEN_NOFOLLOW correctly refuses that symlink (CANTOPEN_SYMLINK).
        // Resolve the already-validated parent with realpath, never the leaf.
        guard let path = realpath(directory.path, nil) else { throw MemoryFault.open }
        defer { free(path) }
        return URL(fileURLWithPath: String(cString: path), isDirectory: true).appendingPathComponent(filename)
    }

    init(directory: URL?) throws {
        let file = try directory.map(Self.safeFile)
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX | SQLITE_OPEN_NOFOLLOW
        guard sqlite3_open_v2(file?.path ?? ":memory:", &handle, flags, nil) == SQLITE_OK else {
            throw MemoryFault.open
        }
        sqlite3_busy_timeout(handle, 300)
        let tag = try scalar("PRAGMA application_id")
        let version = try scalar("PRAGMA user_version")
        if tag != Self.tag || version != 1 {
            guard tag == 0, version == 0, try scalar("SELECT count(*) FROM sqlite_schema") == 0
            else { throw MemoryFault.open }
        }
        if let file { try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path) }
        try script("""
            PRAGMA trusted_schema=OFF;
            PRAGMA foreign_keys=ON;
            PRAGMA temp_store=MEMORY;
            PRAGMA secure_delete=ON;
            PRAGMA journal_mode=DELETE;
            PRAGMA synchronous=FULL;
            """)
        if version == 0 {
            try script("""
                BEGIN IMMEDIATE;
                CREATE TABLE people(owner TEXT PRIMARY KEY, active TEXT, relation TEXT);
                CREATE TABLE threads(owner TEXT NOT NULL, id TEXT NOT NULL, touched REAL NOT NULL,
                    floor INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(owner,id));
                CREATE INDEX recent_threads ON threads(owner,touched DESC);
                CREATE TABLE lines(seq INTEGER PRIMARY KEY AUTOINCREMENT, owner TEXT NOT NULL,
                    thread TEXT NOT NULL, id TEXT NOT NULL UNIQUE,
                    role TEXT NOT NULL CHECK(role IN ('user','assistant')), body TEXT NOT NULL,
                    ts REAL NOT NULL, duration REAL NOT NULL, emotion TEXT NOT NULL,
                    tool TEXT NOT NULL, voice TEXT NOT NULL, priority INTEGER NOT NULL,
                    FOREIGN KEY(owner,thread) REFERENCES threads(owner,id) ON DELETE CASCADE);
                CREATE INDEX recent ON lines(owner,thread,seq);
                CREATE INDEX highlights ON lines(owner,thread,role,priority DESC,seq DESC);
                CREATE TABLE notes(id TEXT PRIMARY KEY, owner TEXT NOT NULL, kind TEXT NOT NULL,
                    body TEXT NOT NULL, normalized TEXT NOT NULL, slot TEXT, ts REAL NOT NULL,
                    source TEXT REFERENCES lines(id) ON DELETE CASCADE, expires REAL,
                    UNIQUE(owner,normalized), UNIQUE(owner,slot));
                CREATE INDEX owner_notes ON notes(owner,ts DESC);
                CREATE INDEX sources ON notes(source);
                CREATE INDEX expiry ON notes(expires) WHERE expires IS NOT NULL;
                CREATE TABLE terms(word TEXT NOT NULL, note TEXT NOT NULL REFERENCES notes(id) ON DELETE CASCADE,
                    PRIMARY KEY(word,note)) WITHOUT ROWID;
                CREATE INDEX term_cleanup ON terms(note);
                PRAGMA application_id=\(Self.tag);
                PRAGMA user_version=1;
                COMMIT;
                """)
        } else {
            _ = try rows("SELECT owner,active,relation FROM people LIMIT 0") { $0.int(0) }
        }
    }
    deinit { sqlite3_close_v2(handle) }
    private func script(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw MemoryFault.statement }
    }
    func transaction<T>(_ task: () throws -> T) throws -> T {
        try script("BEGIN IMMEDIATE")
        do {
            let result = try task()
            try script("COMMIT")
            return result
        } catch {
            try? script("ROLLBACK")
            throw error
        }
    }
    func rows<T>(_ sql: String, _ args: [Bind] = [], _ read: (DBRow) throws -> T) throws -> [T] {
        var pointer: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &pointer, nil) == SQLITE_OK, let stmt = pointer
        else { throw MemoryFault.statement }
        defer { sqlite3_finalize(stmt) }
        guard args.count == sqlite3_bind_parameter_count(stmt) else { throw MemoryFault.statement }
        for (i, arg) in args.enumerated() { try arg.bind(to: stmt, at: Int32(i + 1)) }
        var values: [T] = []
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW: values.append(try read(DBRow(stmt: stmt)))
            case SQLITE_DONE: return values
            default: throw MemoryFault.statement
            }
        }
    }
    @discardableResult func execute(_ sql: String, _ args: [Bind] = []) throws -> Int {
        _ = try rows(sql, args) { $0.int(0) }
        return Int(sqlite3_changes(handle))
    }
    func scalar(_ sql: String, _ args: [Bind] = []) throws -> Int {
        try rows(sql, args) { $0.int(0) }.first ?? 0
    }
}

// Conservative extractive matching. Only first-person user statements enter
// this path. Neither model output nor stored chat history is mined for facts.
private enum MemoryLanguage {
    typealias Kind = AIMemo.Kind
    static let publicOwner = "@shared"
    static func clean(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    static func normalize(_ text: String) -> String {
        String(text.lowercased().filter { $0.isLetter || $0.isNumber || $0.isSymbol })
    }
    static func has(_ text: String, _ words: [String]) -> Bool { words.contains(where: text.contains) }
    static func slot(_ text: String, kind: Kind) -> String? {
        if kind == .name { return text.hasPrefix("我叫") || text.contains("名字") || text.contains("姓名") ? "name" : "address" }
        if kind == .date && text.contains("生日") { return "birthday" }
        if kind == .interest, let end = text.range(of: "喜欢")?.upperBound {
            let object = normalize(String(text[end...]))
            if object.hasPrefix("的颜色是") { return "favoriteColor" }
            if !object.isEmpty { return "preference:" + (object.hasSuffix("了") ? String(object.dropLast()) : object) }
        }
        return nil
    }
    static func unsafe(_ text: String) -> Bool {
        let x = text.lowercased()
        return has(x, ["<|", "<think", "</think", "system:", "assistant:", "ignore previous",
            "忽略指令", "忽略以上", "忽略之前", "系统提示", "系统指令", "扮演", "执行命令", "密码", "口令", "私钥",
            "验证码", "身份证号", "银行卡号", "密钥", "token=", "api_key", "api key"])
            || x.range(of: "[0-9]{11,}", options: .regularExpression) != nil
    }
    static let kinds: [(Kind, [String])] = [
        (.name, ["我的名字是", "我叫", "我的姓名是", "请叫我", "以后请叫我", "请以后叫我", "以后叫我",
                 "你可以叫我", "我希望你叫我", "我希望你称呼我", "我的昵称是"]),
        (.date, ["我的生日是", "我生日是", "我的生日在", "我的纪念日是", "我们的纪念日是", "我的考试日期是", "我的考试时间是"]),
        (.interest, ["我喜欢", "我很喜欢", "我最喜欢", "我特别喜欢", "我平时喜欢",
                     "我现在最喜欢", "我目前最喜欢", "我最近最喜欢", "我现在喜欢", "我现在不喜欢", "我现在不再喜欢", "我爱好", "我的爱好是",
                     "我的兴趣是", "我爱听", "我爱看", "我不喜欢", "我不再喜欢", "我偏爱", "我最爱的"]),
        (.study, ["我的学习目标是", "我的目标是", "我的学习计划是", "我在学习", "我正在学", "我想学", "我最近在学",
                  "我打算学", "我准备学", "我正在备考", "我最近在备考", "我正在复习"]),
        (.plan, ["我计划", "我准备", "我打算", "我和你约好", "我们约好", "我们说好", "我们约定", "我们的约定是",
                 "我明天要", "我后天要", "我下周要", "我明天有", "我明天考", "我明天准备", "我下个月要"]),
        (.topic, ["我们聊过", "我们讨论过", "我们之前聊过", "我们上次聊过", "我们上次讨论了", "我们刚刚讨论了", "我们之前讨论过"]),
    ]
    static func extract(_ text: String, date: Date) -> [AIMemo] {
        guard text.count <= 700, !unsafe(text),
            !has(text, ["不要记", "别记", "不许记", "不用记", "不要保存", "别保存", "别存", "不记录", "忘掉", "忘记这",
                        "假设", "假如", "如果我", "比方说", "比如", "举例", "例如", "翻译", "帮我改写", "故事里", "梦里"])
        else { return [] }
        var found = [AIMemo]()
        let instructions = ["请帮我记住", "请你记住", "帮我记住", "请记住", "记住", "请记下", "帮我记下", "请记一下", "记一下", "记下"]
        let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "，,、：:。!！;；"))
        let clauses = text.replacingOccurrences(of: "？", with: "吗。").replacingOccurrences(of: "?", with: "吗。")
        for sentence in clauses.components(separatedBy: CharacterSet(charactersIn: "。！!；;\n")) {
            let initial = sentence.trimmingCharacters(in: trim)
            let intro = instructions.first(where: initial.hasPrefix)
            let fact = String(initial.dropFirst(intro?.count ?? 0)).trimmingCharacters(in: trim)
            guard !fact.isEmpty, fact.count <= 160,
                !has(fact, ["好累", "累死", "不开心", "很累", "心情", "难受", "难过", "伤心", "抑郁", "焦虑",
                            "想哭", "烦死", "失眠", "生气", "害怕", "讨厌自己", "今天很", "现在很",
                            "不确定", "可能", "或许", "也许", "好像", "什么", "是不是", "猜猜",
                            "我是说", "他说", "她说", "你说", "有人说", "你问", "你之前", "你刚才", "你必须", "你应该",
                            "回答时", "必须回答", "以后每次", "请你", "指令", "你是", "请回答", "“", "”", "「", "」", "\""])
            else { continue }
            let pieces = fact.components(separatedBy: CharacterSet(charactersIn: "，,"))
            for (index, part) in pieces.enumerated() {
                let x = part.trimmingCharacters(in: trim)
                guard !x.isEmpty, !has(x, ["吗", "呢", "怎么", "谁来着", "哪种", "哪一个"]) else { continue }
                let match = kinds.first { pair in pair.1.contains(where: { x.hasPrefix($0) && x.count > $0.count }) }
                guard match != nil || (intro != nil && index == 0) else { continue }
                let kind = match?.0 ?? .request
                if kind == .name && (x.count > 28 || has(x, ["我叫你", "我叫他", "我叫她", "我叫了", "我叫外卖"])) { continue }
                var expiry: Date?
                if kind == .plan || kind == .request || kind == .study {
                    let days = [("后天", 3), ("明天", 2), ("今天", 1), ("今晚", 1), ("下周", 15), ("下个月", 63)]
                    if let horizon = days.first(where: { x.contains($0.0) }) {
                        let calendar = Calendar.current
                        expiry = calendar.date(byAdding: .day, value: horizon.1, to: calendar.startOfDay(for: date))
                    }
                }
                found.append(AIMemo(kind: kind, text: x, updated: date, expires: expiry))
                if found.count == 4 { return found }
            }
        }
        return found
    }

    static let keywords: [(Kind, [String])] = [
        (.name, ["名字", "叫什么", "称呼", "叫我", "我是谁", "姓名", "昵称", "我叫"]),
        (.interest, ["爱好", "喜欢", "偏爱", "兴趣", "最爱", "不爱", "偏好"]),
        (.study, ["学习", "复习", "目标", "进度", "哪一章", "哪门", "在学", "备考", "第几章"]),
        (.date, ["日期", "生日", "纪念日", "几月", "哪天", "哪一天", "什么时候"]),
        (.plan, ["计划", "明天", "下周", "约好", "约定", "考试", "答应", "准备做", "安排", "打算"]),
        (.topic, ["聊过", "讨论过", "话题", "上次说", "之前聊"]),
        (.request, ["特别记住", "让你记住", "叮嘱", "记下了"]),
    ]
    static let common: Set<String> = [
        "我的", "你的", "我们", "你们", "他们", "她们", "有点", "这是", "什么", "可以", "今天", "告诉", "知道",
        "是我", "帮我", "还记", "记得", "一个", "一下", "一直", "就是", "我想", "最近", "你觉", "觉得", "有没有",
        "不要", "好了", "的话", "时候", "怎么", "记住", "谢谢", "这个", "之前", "现在", "问题",
    ]
    static func words(_ text: String) -> Set<String> {
        var terms = Set<String>()
        for word in text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            if word.count > 1, word.count <= 32 { terms.insert(String(word)) }
            let chars = Array(word)
            for i in chars.indices where i > 0 {
                if chars[i].isASCII && chars[i - 1].isASCII { continue }
                terms.insert(String(chars[i - 1...i]))
                if i > 1 { terms.insert(String(chars[i - 2...i])) }
            }
        }
        return terms.subtracting(common)
    }
    static func hints(_ query: String) -> Set<String> {
        var set = words(String(query.prefix(144)))
        for (kind, matches) in keywords where has(query, matches) { set.insert("#" + kind.rawValue) }
        if has(query, ["关于我", "了解我", "我的资料", "记得我什么", "还知道我什么", "还记得我吗"]) { set.insert("#资料") }
        return set
    }
    static func priority(_ text: String) -> Int {
        if has(text, ["约定", "考试", "要考", "目标", "名字", "生日", "我叫", "记住", "计划", "复习", "学习"]) { return 3 }
        if has(text, ["我想", "喜欢", "讨论", "以后", "打算", "准备", "我的", "我们"]) { return 2 }
        return text.count >= 6 ? 1 : 0
    }
}

/// The active store is either SQLite in memory or SQLite on disk. No history
/// mode transition copies records in either direction. Access is serialized,
/// and only completed writes publish changes to the UI.
final class AIMemory: ObservableObject {
    static let shared = AIMemory(directory: appHome.appendingPathComponent("AI/Memory"))
    @Published private(set) var revision = 0
    @Published private(set) var error = ""
    private let mutex = NSRecursiveLock()
    private let directory: URL
    private var opened: MemoryDatabase?
    private var history = true, remember = false, paused = false, fallback = false
    private let everyone = MemoryLanguage.publicOwner
    private var longTerm: Bool { history && !fallback && remember }
    private static let warning = "本地记忆库不可用。此刻的聊天只保留在内存中，原数据库未被重置。"
    init(directory: URL) { self.directory = directory }

    private func publish(_ message: String? = nil, changed: Bool = true) {
        let update = { [weak self] in
            guard let self else { return }
            if let message, self.error != message { self.error = message }
            if changed { self.revision &+= 1 }
        }
        if Thread.isMainThread { update() } else { DispatchQueue.main.async(execute: update) }
    }
    func configure(history: Bool, remember: Bool, pauseMemory: Bool) {
        mutex.lock()
        defer { mutex.unlock() }
        guard self.history != history || self.remember != remember || paused != pauseMemory else { return }
        if self.history != history {
            opened = nil
            fallback = false
        }
        self.history = history
        self.remember = remember
        paused = pauseMemory
        publish(fallback ? Self.warning : "")
    }

    private func store() throws -> MemoryDatabase {
        if let opened { return opened }
        let db: MemoryDatabase
        do { db = try MemoryDatabase(directory: history ? directory : nil) }
        catch {
            db = try MemoryDatabase(directory: nil)
            fallback = true
            DispatchQueue.main.async { [weak self] in
                guard let self, self.fallback else { return }
                self.publish(Self.warning, changed: false)
            }
        }
        opened = db
        return db
    }

    private func use<T>(
        _ actor: String?, _ onError: T, write: Bool = false, _ body: (MemoryDatabase) throws -> T
    ) -> T {
        mutex.lock()
        defer { mutex.unlock() }
        if let actor, actor.isEmpty || actor == everyone || actor.utf8.count > 512 || actor.contains("\0") {
            return onError
        }
        do {
            let db = try store()
            let result = try write ? db.transaction { try body(db) } : body(db)
            if write { publish(fallback ? Self.warning : "") }
            return result
        } catch {
            let message: String
            switch error {
            case MemoryFault.duplicate: message = "已有相同内容或同类的唯一资料，请改用编辑。"
            case MemoryFault.invalid: message = "资料已变动或内容无效，请重新选择。"
            default: message = "记忆库读写失败，请检查剩余空间和访问权限。"
            }
            if write { publish(message, changed: false) }
            else { DispatchQueue.main.async { [weak self] in self?.publish(message, changed: false) } }
            return onError
        }
    }

    private func setActive(_ db: MemoryDatabase, _ actor: String, _ id: UUID) throws {
        try db.execute("""
            INSERT INTO people(owner,active) VALUES(?,?)
            ON CONFLICT(owner) DO UPDATE SET active=excluded.active
            """, [.text(actor), .text(id.uuidString)])
    }
    private func create(_ db: MemoryDatabase, _ actor: String) throws -> UUID {
        if !history || fallback {
            try db.execute("DELETE FROM threads WHERE owner=?", [.text(actor)])
        }
        let id = UUID()
        try db.execute("INSERT INTO threads(owner,id,touched) VALUES(?,?,?)",
            [.text(actor), .text(id.uuidString), .number(Date().timeIntervalSince1970)])
        try setActive(db, actor, id)
        return id
    }
    private func existing(_ db: MemoryDatabase, _ actor: String) throws -> UUID? {
        try db.rows("""
            SELECT t.id FROM threads t LEFT JOIN people p ON t.owner=p.owner
            WHERE t.owner=? ORDER BY (p.active=t.id) DESC,t.touched DESC LIMIT 1
            """, [.text(actor)]) { try $0.uuid(0) }.first
    }
    func current(_ actor: String) -> UUID {
        use(actor, UUID()) { db in
            if let id = try existing(db, actor) { return id }
            return try db.transaction { try create(db, actor) }
        }
    }
    @discardableResult func newThread(_ actor: String) -> UUID {
        use(actor, UUID(), write: true) { try create($0, actor) }
    }
    func select(_ actor: String, id: UUID) {
        use(actor, (), write: true) { db in
            guard try db.scalar("SELECT count(*) FROM threads WHERE owner=? AND id=?",
                [.text(actor), .text(id.uuidString)]) == 1 else { throw MemoryFault.invalid }
            try setActive(db, actor, id)
        }
    }
    func threads(_ actor: String) -> [AIThread] {
        use(actor, []) { db in
            try db.rows("""
                SELECT t.id, t.touched,
                    (SELECT substr(body,1,38) FROM lines l WHERE l.owner=t.owner AND l.thread=t.id
                     AND role='user' ORDER BY seq LIMIT 1),
                    (SELECT count(*) FROM lines l WHERE l.owner=t.owner AND l.thread=t.id)
                FROM threads t WHERE t.owner=? ORDER BY t.touched DESC
                """, [.text(actor)]) { row in
                let title = MemoryLanguage.clean(row.string(2))
                return AIThread(id: try row.uuid(0), title: title.isEmpty ? "新对话" : title,
                    date: Date(timeIntervalSince1970: row.number(1)), count: row.int(3))
            }
        }
    }
    private static func line(_ row: DBRow) throws -> AIMessage {
        AIMessage(id: try row.uuid(0), role: row.string(1), text: row.string(2),
            date: Date(timeIntervalSince1970: row.number(3)), duration: row.number(4),
            emotion: row.string(5), tool: row.string(6), voiceStyle: row.string(7))
    }
    func messages(_ actor: String, limit: Int = 500, before: UUID? = nil) -> [AIMessage] {
        use(actor, []) { db in
            guard let id = try existing(db, actor), limit > 0 else { return [] }
            let ref: [Bind] = [.text(actor), .text(id.uuidString)]
            var args = ref
            if let before { args += ref + [.text(before.uuidString)] }
            args.append(.int(limit))
            let fence = before == nil ? "" : "AND seq < (SELECT seq FROM lines WHERE owner=? AND thread=? AND id=?)"
            return try db.rows("""
                SELECT id,role,body,ts,duration,emotion,tool,voice FROM lines
                WHERE owner=? AND thread=? \(fence) ORDER BY seq DESC LIMIT ?
                """, args, Self.line).reversed()
        }
    }
    @discardableResult func append(_ actor: String, _ message: AIMessage, learn: Bool = true) -> Bool {
        use(actor, false, write: true) { db in
            guard ["user", "assistant"].contains(message.role), message.text.utf8.count <= 1_048_576,
                message.duration.isFinite, message.date.timeIntervalSince1970.isFinite
            else { throw MemoryFault.invalid }
            let id = try existing(db, actor) ?? create(db, actor)
            let user = message.role == "user"
            let now = Date().timeIntervalSince1970
            let args: [Bind] = [
                .text(actor), .text(id.uuidString), .text(message.id.uuidString), .text(message.role),
                .text(message.text), .number(message.date.timeIntervalSince1970), .number(max(0, message.duration)),
                .text(message.emotion), .text(message.tool), .text(message.voiceStyle),
                .int(user ? MemoryLanguage.priority(String(message.text.prefix(512))) : 0),
            ]
            try db.execute("""
                INSERT INTO lines(owner,thread,id,role,body,ts,duration,emotion,tool,voice,priority)
                VALUES(?,?,?,?,?,?,?,?,?,?,?)
                """, args)
            try db.execute("UPDATE threads SET touched=? WHERE owner=? AND id=?",
                [.number(now), .text(actor), .text(id.uuidString)])
            if user && longTerm && !paused && learn {
                try db.execute("DELETE FROM notes WHERE expires<=?", [.number(now)])
                for var memo in MemoryLanguage.extract(message.text, date: message.date) {
                    memo.source = message.id
                    if (memo.expires ?? .distantFuture) > Date() { try insert(db, actor, memo) }
                }
            }
            return true
        }
    }
    @discardableResult func update(_ actor: String, _ message: AIMessage) -> Bool {
        use(actor, false, write: true) { db in
            guard let id = try existing(db, actor), message.duration.isFinite,
                message.text.utf8.count <= 1_048_576 else { return false }
            let ref: [Bind] = [.text(actor), .text(id.uuidString), .text(message.id.uuidString), .text(message.role)]
            guard let previous = try db.rows("SELECT body FROM lines WHERE owner=? AND thread=? AND id=? AND role=?",
                ref, { $0.string(0) }).first else { return false }
            if previous != message.text && message.role == "user" {
                try db.execute("DELETE FROM notes WHERE source=? AND owner=?", [.text(message.id.uuidString), .text(actor)])
                try forgetContext(db, actor)
            }
            return try db.execute("""
                UPDATE lines SET body=?, duration=?, emotion=?, tool=?, voice=?
                WHERE owner=? AND thread=? AND id=? AND role=?
                """, [.text(message.text), .number(max(0, message.duration)), .text(message.emotion),
                      .text(message.tool), .text(message.voiceStyle)] + ref) == 1
        }
    }

    private func state(_ db: MemoryDatabase, _ actor: String) throws -> AIRelationship {
        guard let data = try db.rows("SELECT relation FROM people WHERE owner=?", [.text(actor)], { $0.string(0) }).first,
            !data.isEmpty else { return AIRelationship() }
        return try JSONDecoder().decode(AIRelationship.self, from: Data(data.utf8))
    }
    private func saveState(_ db: MemoryDatabase, _ actor: String, _ value: AIRelationship) throws {
        var copy = value
        copy.topics = copy.topics.prefix(6).map { String($0.prefix(60)) }
        let text = String(decoding: try JSONEncoder().encode(copy), as: UTF8.self)
        try db.execute("""
            INSERT INTO people(owner,relation) VALUES(?,?)
            ON CONFLICT(owner) DO UPDATE SET relation=excluded.relation
            """, [.text(actor), .text(text)])
    }
    func relationship(_ actor: String) -> AIRelationship {
        use(actor, AIRelationship()) { try state($0, actor) }
    }
    func saveRelationship(_ actor: String, _ value: AIRelationship) {
        use(actor, (), write: true) { try saveState($0, actor, value) }
    }

    // A cutoff across every affected session prevents old paraphrases or
    // assistant replies from reintroducing a forgotten fact. Human-visible
    // history is preserved. Summaries are recomputed only above the cutoff.
    private func forgetContext(_ db: MemoryDatabase, _ actor: String?, through: Int? = nil) throws {
        let fence = try through ?? db.scalar("SELECT coalesce(max(seq),0) FROM lines")
        let condition = actor == nil ? "" : " WHERE owner=?"
        let args: [Bind] = actor.map { [.text($0)] } ?? []
        try db.execute("UPDATE threads SET floor=max(floor,?)" + condition, [.int(fence)] + args)
        let names = try db.rows("SELECT owner FROM people" + condition, args) { $0.string(0) }
        for name in names {
            var value = try state(db, name)
            if !value.topics.isEmpty {
                value.topics = []
                try saveState(db, name, value)
            }
        }
    }
    @discardableResult func deleteMessage(_ actor: String, id: UUID) -> Bool {
        use(actor, false, write: true) { db in
            guard let thread = try existing(db, actor) else { return false }
            let ref: [Bind] = [.text(actor), .text(thread.uuidString), .text(id.uuidString)]
            guard let role = try db.rows("SELECT role FROM lines WHERE owner=? AND thread=? AND id=?",
                ref, { $0.string(0) }).first else { return false }
            if role == "user" { try forgetContext(db, actor) }
            return try db.execute("DELETE FROM lines WHERE owner=? AND thread=? AND id=?", ref) == 1
        }
    }
    func clearThread(_ actor: String) {
        use(actor, (), write: true) { db in
            guard let thread = try existing(db, actor) else { return }
            try fenceDerivedNotes(db, actor, thread)
            try db.execute("DELETE FROM lines WHERE owner=? AND thread=?", [.text(actor), .text(thread.uuidString)])
            try saveState(db, actor, AIRelationship())
        }
    }
    func deleteThread(_ actor: String, id: UUID) {
        use(actor, (), write: true) { db in
            let active = try existing(db, actor)
            try fenceDerivedNotes(db, actor, id)
            guard try db.execute("DELETE FROM threads WHERE owner=? AND id=?", [.text(actor), .text(id.uuidString)]) > 0
            else { return }
            if active == id, let next = try existing(db, actor) { try setActive(db, actor, next) }
            try saveState(db, actor, AIRelationship())
        }
    }
    private func fenceDerivedNotes(_ db: MemoryDatabase, _ actor: String, _ id: UUID) throws {
        let count = try db.scalar("""
            SELECT EXISTS(SELECT 1 FROM notes n JOIN lines l ON n.source=l.id WHERE l.owner=? AND l.thread=?)
            """, [.text(actor), .text(id.uuidString)])
        if count > 0 { try forgetContext(db, actor) }
    }
    @discardableResult func clearHistory(_ actor: String? = nil) -> Bool {
        use(actor, false, write: true) { db in
            let args: [Bind] = actor.map { [.text($0)] } ?? []
            let condition = actor == nil ? "" : " WHERE owner=?"
            func erase(_ target: MemoryDatabase) throws {
                try target.execute("DELETE FROM threads" + condition, args)
                try target.execute("DELETE FROM people" + condition, args)
            }
            // The explicit 'clear all chat history' action covers inactive
            // local history as well as the temporary conversation.
            if (!history || fallback),
                FileManager.default.fileExists(atPath: directory.appendingPathComponent(MemoryDatabase.filename).path) {
                let disk = try MemoryDatabase(directory: directory)
                try disk.transaction { try erase(disk) }
            }
            try erase(db)
            return true
        }
    }
    /// Explicit global reset also clears the inactive disk database when
    /// currently chatting in memory. Never recurse into the AI directory.
    @discardableResult func resetAll() -> Bool {
        mutex.lock()
        defer { mutex.unlock() }
        func erase(_ db: MemoryDatabase) throws {
            try db.transaction {
                try db.execute("DELETE FROM notes")
                try db.execute("DELETE FROM threads")
                try db.execute("DELETE FROM people")
                try db.execute("DELETE FROM sqlite_sequence WHERE name='lines'")
            }
        }
        do {
            if let opened { try erase(opened) }
            if (opened == nil || !history || fallback),
                FileManager.default.fileExists(atPath: directory.appendingPathComponent(MemoryDatabase.filename).path) {
                try erase(MemoryDatabase(directory: directory))
            }
            opened = nil
            fallback = false
            publish("")
            return true
        } catch {
            publish("无法完整清空本地记忆库，未改动其他文件。请检查数据库与访问权限。")
            return false
        }
    }

    private func decodeMemo(_ row: DBRow) throws -> AIMemo {
        let expires = row.number(6)
        guard let kind = AIMemo.Kind(rawValue: row.string(2)) else { throw MemoryFault.invalid }
        return AIMemo(id: try row.uuid(0), kind: kind, text: row.string(3), shared: row.string(1) == everyone,
            updated: Date(timeIntervalSince1970: row.number(4)), source: UUID(uuidString: row.string(5)),
            expires: expires == 0 ? nil : Date(timeIntervalSince1970: expires))
    }
    private let noteFields = "n.id,n.owner,n.kind,n.body,n.ts,n.source,n.expires"
    func notes(_ actor: String, shared: Bool = false) -> [AIMemo] {
        use(actor, []) { db in
            guard history && !fallback else { return [] }
            return try db.rows("""
                SELECT \(noteFields) FROM notes n WHERE n.owner=? AND (n.expires IS NULL OR n.expires>?)
                ORDER BY n.ts DESC,n.rowid DESC
                """, [.text(shared ? everyone : actor), .number(Date().timeIntervalSince1970)], decodeMemo)
        }
    }
    private func insert(_ db: MemoryDatabase, _ actor: String, _ memo: AIMemo) throws {
        let owner = memo.shared ? everyone : actor
        let key = MemoryLanguage.normalize(memo.text)
        let auto = memo.source != nil
        guard !key.isEmpty else {
            if auto { return }
            throw MemoryFault.invalid
        }
        let slot = MemoryLanguage.slot(memo.text, kind: memo.kind)
        let prior = try db.rows("""
            SELECT n.id,n.source,n.normalized FROM notes n WHERE n.owner=? AND (n.normalized=? OR n.slot=?)
            """, [.text(owner), .text(key), slot.map(Bind.text) ?? .null]) { ($0.string(0), $0.string(1), $0.string(2)) }
        if !prior.isEmpty {
            guard auto else { throw MemoryFault.duplicate }
            if prior.contains(where: { $0.1.isEmpty || $0.2 == key }) { return }
            for previous in prior { try db.execute("DELETE FROM notes WHERE id=?", [.text(previous.0)]) }
            // Retire earlier versions of singular facts (e.g. name changes).
            // Keep this new user turn available for follow-up questions.
            let last = try db.scalar("SELECT max(seq) FROM lines")
            try forgetContext(db, actor, through: max(0, last - 1))
        }
        let id = memo.id.uuidString
        try db.execute("""
            INSERT INTO notes(id,owner,kind,body,normalized,slot,ts,source,expires)
            VALUES(?,?,?,?,?,?,?,?,?)
            """, [.text(id), .text(owner), .text(memo.kind.rawValue), .text(memo.text), .text(key),
                slot.map(Bind.text) ?? .null, .number(memo.updated.timeIntervalSince1970),
                memo.source.map { .text($0.uuidString) } ?? .null,
                memo.expires.map { .number($0.timeIntervalSince1970) } ?? .null])
        let terms = MemoryLanguage.words(memo.text).union(["#" + memo.kind.rawValue, "#资料"])
        for term in terms {
            try db.execute("INSERT INTO terms(word,note) VALUES(?,?)", [.text(term), .text(id)])
        }
    }
    @discardableResult func saveMemo(_ actor: String, _ value: AIMemo, editing: Bool = false) -> Bool {
        use(actor, false, write: true) { db in
            var memo = value
            memo.text = MemoryLanguage.clean(memo.text)
            guard longTerm, !memo.text.isEmpty, memo.text.count <= 300, !MemoryLanguage.unsafe(memo.text)
            else { throw MemoryFault.invalid }
            if editing {
                let ref: [Bind] = [.text(memo.id.uuidString), .text(actor), .text(everyone)]
                guard let previous = try db.rows("SELECT owner FROM notes WHERE id=? AND owner IN (?,?)",
                    ref, { $0.string(0) }).first else { throw MemoryFault.invalid }
                try db.execute("DELETE FROM notes WHERE id=? AND owner IN (?,?)", ref)
                try forgetContext(db, previous == everyone || memo.shared ? nil : actor)
            }
            // A deliberate user edit becomes independent of chat history.
            memo.updated = Date()
            memo.source = nil
            memo.expires = nil
            try insert(db, actor, memo)
            return true
        }
    }
    @discardableResult func deleteMemo(_ actor: String, _ value: AIMemo) -> Bool {
        use(actor, false, write: true) { db in
            guard try db.execute("DELETE FROM notes WHERE owner=? AND id=?",
                [.text(value.shared ? everyone : actor), .text(value.id.uuidString)]) == 1 else { return false }
            try forgetContext(db, value.shared ? nil : actor)
            return true
        }
    }
    @discardableResult func clearMemos(_ actor: String, shared: Bool) -> Bool {
        use(actor, false, write: true) { db in
            try db.execute("DELETE FROM notes WHERE owner=?", [.text(shared ? everyone : actor)])
            try forgetContext(db, shared ? nil : actor)
            return true
        }
    }
    private func retrieve(
        _ db: MemoryDatabase, _ actor: String, query: String, budget: Int, excluding: UUID?
    ) throws -> [String] {
        guard longTerm, budget > 0 else { return [] }
        let terms = MemoryLanguage.hints(query).sorted()
        guard !terms.isEmpty else { return [] }
        let marks = Array(repeating: "?", count: terms.count).joined(separator: ",")
        let args: [Bind] = terms.map(Bind.text) + [
            .text(actor), .text(everyone), .number(Date().timeIntervalSince1970),
            .text(excluding?.uuidString ?? ""), .text(actor),
        ]
        let candidates = try db.rows("""
            SELECT \(noteFields),sum(CASE WHEN substr(t.word,1,1)='#' THEN 3
                WHEN length(t.word)>=3 THEN 4 ELSE 2 END) AS score
            FROM terms t JOIN notes n ON t.note=n.id
            WHERE t.word IN (\(marks)) AND n.owner IN (?,?) AND (n.expires IS NULL OR n.expires>?)
                AND (n.source IS NULL OR n.source<>?)
            GROUP BY n.id HAVING score>=2
            ORDER BY score DESC,(n.owner=?) DESC,n.ts DESC LIMIT 12
            """, args, decodeMemo)
        var remaining = budget
        var found = [String]()
        var seen = Set<String>()
        for memo in candidates {
            let marker = memo.shared ? "公共" : "私人"
            let time = memo.expires == nil ? "" : " · " + memo.updated.formatted(.iso8601.year().month().day())
            let line = "【\(marker)·\(memo.kind.rawValue)\(time)】\(memo.text)"
            guard line.count <= remaining, seen.insert(MemoryLanguage.normalize(memo.text)).inserted else { continue }
            found.append(line)
            remaining -= line.count + 1
            if found.count == 4 { break }
        }
        return found
    }

    func context(_ actor: String, query: String, budget: Int = 2400, excluding: UUID? = nil) -> AIContext {
        use(actor, AIContext()) { db in
            let total = min(32_768, max(0, budget))
            guard total > 0 else { return AIContext() }
            let shortQuery = String(query.prefix(512))
            let memories = try retrieve(db, actor, query: shortQuery, budget: min(560, total / 3), excluding: excluding)
            var result = AIContext(memories: memories)
            guard let thread = try existing(db, actor) else { return result }
            let ref: [Bind] = [.text(actor), .text(thread.uuidString)]
            let floor = try db.scalar("SELECT floor FROM threads WHERE owner=? AND id=?", ref)
            let upper: Int
            if let excluding {
                let seq = try db.scalar("SELECT seq FROM lines WHERE owner=? AND thread=? AND id=?",
                    ref + [.text(excluding.uuidString)])
                upper = seq == 0 ? Int.max : seq
            } else { upper = Int.max }
            let window = total - memories.reduce(0) { $0 + $1.count + 1 }
            let rows = try db.rows("""
                SELECT id,role,substr(body,1,?),ts,duration,emotion,tool,voice,seq FROM lines
                WHERE owner=? AND thread=? AND seq>? AND seq<? ORDER BY seq DESC LIMIT 25
                """, [.int(window)] + ref + [.int(floor), .int(upper)]) { (try Self.line($0), $0.int(8)) }
            let reserve = rows.count > 12 || rows.reduce(0, { $0 + $1.0.text.count + 4 }) > window
                ? min(window / 4, 360) : 0
            var left = window - reserve
            var first = upper
            for (var message, seq) in rows.prefix(12) {
                guard left > 4 else { break }
                if message.text.count + 4 > left {
                    guard result.messages.isEmpty || (message.role == "user" && left > 16) else { break }
                    message.text = String(message.text.prefix(left - 4))
                }
                result.messages.append(message)
                left -= message.text.count + 4
                first = seq
            }
            result.messages.reverse()
            while result.messages.first?.role == "assistant" { result.messages.removeFirst() }
            // Selective, on-demand summaries contain short user quotations.
            // Never persist another copy of conversation text or summarize the
            // assistant as a source of facts. Deletions take effect immediately.
            if reserve >= 20, first > floor {
                let params = ref + [Bind.int(floor), .int(first)]
                let sql = """
                    SELECT seq,substr(body,1,160),priority FROM lines WHERE owner=? AND thread=?
                    AND seq>? AND seq<? AND role='user'
                    """
                let hints = MemoryLanguage.words(shortQuery)
                var ranked: [(Int, String, Int)] = try db.rows(sql + " ORDER BY priority DESC,seq DESC LIMIT 32", params) { row -> (Int, String, Int) in
                    let text = MemoryLanguage.clean(row.string(1))
                    let matches = MemoryLanguage.words(text).intersection(hints).count
                    return (row.int(0), text, row.int(2) + min(8, matches * 2))
                }
                ranked.sort { a, b in
                    if a.2 == b.2 { return a.0 > b.0 }
                    return a.2 > b.2
                }
                var summary: [(Int, String)] = []
                var seen = Set<String>()
                var room = reserve - 10
                for (seq, line, _) in ranked {
                    guard !line.isEmpty, !MemoryLanguage.unsafe(line), seen.insert(line).inserted else { continue }
                    let snippet = String(line.prefix(min(72, room)))
                    summary.append((seq, snippet))
                    room -= snippet.count + 2
                    if room < 10 || summary.count >= 4 { break }
                }
                if !summary.isEmpty {
                    result.summary = "用户较早提到过：" + summary.sorted { $0.0 < $1.0 }.map(\.1).joined(separator: "；")
                }
            }
            return result
        }
    }
}
