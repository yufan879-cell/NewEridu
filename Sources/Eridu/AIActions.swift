import AppKit

/// Only literal arithmetic, no script interpreter, variables or selectors.
struct AICalculator {
    private var chars: [Character]
    private var pos = 0
    init(_ expression: String) { chars = Array(expression.filter { !$0.isWhitespace }) }
    mutating func result() -> Double? {
        guard chars.count <= 128, let v = expr(0), pos == chars.count, v.isFinite, abs(v) < 1e16 else { return nil }
        return v
    }
    mutating func take(_ c: Character) -> Bool {
        if pos < chars.count, chars[pos] == c {
            pos += 1
            return true
        }
        return false
    }
    mutating func expr(_ depth: Int) -> Double? {
        guard var out = term(depth) else { return nil }
        while pos < chars.count, chars[pos] == "+" || chars[pos] == "-" {
            let plus = chars[pos] == "+"
            pos += 1
            guard let r = term(depth) else { return nil }
            out += plus ? r : -r
        }
        return out
    }
    mutating func term(_ depth: Int) -> Double? {
        guard var out = number(depth) else { return nil }
        while pos < chars.count, chars[pos] == "*" || chars[pos] == "/" {
            let times = chars[pos] == "*"
            pos += 1
            guard let r = number(depth), times || r != 0 else { return nil }
            out = times ? out * r : out / r
        }
        return out
    }
    mutating func number(_ depth: Int) -> Double? {
        guard depth < 18 else { return nil }
        let sign = take("-") ? -1.0 : 1.0
        var v: Double
        if take("(") {
            guard let r = expr(depth + 1), take(")") else { return nil }
            v = r
        } else {
            let i = pos
            while pos < chars.count, chars[pos].isNumber || chars[pos] == "." { pos += 1 }
            guard let value = Double(String(chars[i..<pos])) else { return nil }
            v = value
        }
        if take("%") { v /= 100 }
        if take("^") {
            guard let x = number(depth + 1), abs(x) <= 100 else { return nil }
            v = pow(v, x)
        }
        return sign * v
    }
}

struct AIToolResult {
    let name: String, state: String, message: String
    var display: String { name + " · " + state + "  " + message }
}
enum AITools {
    static let allowed = ["计算", "时钟", "专注状态", "专注计时", "待办", "提醒", "中转站", "工作流", "文档转 PDF", "功能说明", "安静陪伴"]
    static func match(_ pattern: String, _ input: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
            let m = regex.firstMatch(in: input, range: NSRange(input.startIndex..., in: input))
        else { return nil }
        return (0..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: input).map { String(input[$0]) } ?? ""
        }
    }
    static func route(_ text: String, attachment: URL? = nil, now: Date = Date()) -> AIToolResult? {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count <= 384 else { return nil }
        let trim = CharacterSet(charactersIn: " ，,。！!：:？?\n")
        func receipt(_ name: String, _ status: String, _ result: String) -> AIToolResult {
            precondition(allowed.contains(name))
            return .init(name: name, state: status, message: result)
        }
        var calc = q
        for (a, b) in [
            ("乘以", "*"), ("除以", "/"), ("乘", "*"), ("加", "+"), ("减", "-"), ("（", "("), ("）", ")"), ("×", "*"),
            ("÷", "/"), ("−", "-"),
        ] {
            calc = calc.replacingOccurrences(of: a, with: b)
        }
        if let tokens = match(
            #"^(?:请|帮我|请你|能不能|能|帮忙|算一算|算下|算一下|算算|计算|一下|求|算|[ ：:])*([0-9.() +*/%^-]{1,128})(?:等于|结果|是|多少|几|[ =？?。！!])*$"#,
            calc),
            tokens[1].contains(where: { "+-*/^%".contains($0) })
        {
            var engine = AICalculator(tokens[1])
            guard let v = engine.result() else { return receipt("计算", "未计算", "请检查算式、范围和除数。") }
            return receipt(
                "计算", "已核算", tokens[1].trimmingCharacters(in: .whitespaces) + " = " + String(format: "%.13g", v))
        }
        if match("现在几点|当前时间|今天几号|今天星期几|现在的时间|今天是几月", q) != nil {
            let fmt = DateFormatter()
            fmt.locale = Locale(identifier: "zh_CN")
            fmt.dateFormat = "yyyy年M月d日 EEEE HH:mm:ss"
            return receipt("时钟", "本机", fmt.string(from: now))
        }
        let study = Study.shared
        if match("专注.*(状态|剩|多久|进度|多少|结束了吗)|还在专注|还剩几分钟|计时.*剩", q) != nil {
            guard let run = study.notebook.run else { return receipt("专注状态", "空闲", "当前没有运行的计时。") }
            return receipt(
                "专注状态", run.paused ? "已暂停" : "进行中", run.phase.rawValue + "还剩 " + Study.display(run.remaining(now)))
        }
        if match("怎么|如何|什么是|能做什么|功能", q) != nil {
            if q.contains("中转站") { return receipt("功能说明", "使用方法", "把文件拖到桌宠上，点文件徽标展开中转站。多选后拖出可复制，移到废纸篓会请求移走原件。") }
            if q.contains("专注") { return receipt("功能说明", "使用方法", "打开「专注与学习」，填写目标和分钟数，再开始计时。") }
            if q.contains("工作流") || q.contains("转换") {
                return receipt("功能说明", "使用方法", "打开格式转换，添加文件，选择输出格式后执行。工作流中心可串联多个处理步骤。")
            }
            if q.contains("桌宠") || q.contains("值班室") {
                return receipt("功能说明", "使用方法", "右键桌宠可换装、演示动作、聊天。控制中心支持专注计时、待办、文件中转和格式转换。")
            }
            return nil
        }
        // Registration is evaluated solely against this explicit user input.
        // Never parse model outputs, history, attachments or retrieved documents as commands.
        if match(
            "不要|不用|先别|别帮|别开|别执行|别转|别做|别添加|别操作|不转|不执行|暂不|不需要|无需|不必|取消|如果|假如|比如|假设|示例|测试一下命令|翻译|润色|解释|能不能不|仅演示|只问|别动|不想|不再|别启动|删除|覆盖|发给|上传|分享|[“”`\\\"\n]",
            q) != nil
        {
            return nil
        }
        let pre = #"^(?:请你|请|麻烦|帮我|给我|替我|你能|能不能|可以|我要|我想|一下|先|再|[ ，,])*"#
        if match(pre + "(?:保持安静|安静一会|别说话|安静点|停止主动陪伴)", q) != nil {
            return receipt("安静陪伴", "已暂停", "已关闭主动陪伴，并停止自动朗读。")
        }
        if let m = match(
            pre
                + #"(?:开始|开个|启动|设置|设个|创建|定个|一个|个|专注|学习|计时|倒计时|番茄钟|为期|约|[ ：:]){1,12}([0-9]{1,5})\s*分钟(?:[的 ]*(?:专注|专注计时|计时|番茄钟))?([，,。 ：:].*|[！!？?]?)$"#,
            q),
            match("专注|计时|番茄钟", q) != nil, let minutes = Int(m[1])
        {
            guard (1...1440).contains(minutes) else { return receipt("专注计时", "未启动", "请填写 1 至 1440 分钟。") }
            guard study.notebook.run == nil else { return receipt("专注计时", "未启动", "已有计时在运行。") }
            let goal = m[2].trimmingCharacters(in: trim)
            if !goal.isEmpty { study.draft(goal, commit: true) }
            study.start(minutes: minutes, relay: false)
            guard study.notebook.run?.total == Double(minutes * 60) else {
                return receipt("专注计时", "未启动", study.message)
            }
            return receipt("专注计时", "已开始", "\(minutes) 分钟" + (goal.isEmpty ? "" : " · " + goal))
        }
        if let m = match(pre + #"(?:添加|记个|加个|记下|创建|新建|记|加|设个|一个|一条|个|[ ]){0,6}待办(?:事项)?[ ：:，,]+(.{1,220})$"#, q) {
            let task = m[1].trimmingCharacters(in: trim)
            guard !task.isEmpty else { return nil }
            study.addMemo(task, kind: .todo, tomorrow: task.hasPrefix("明天"))
            return receipt("待办", study.notebook.memos.first?.title == task ? "已添加" : "未写入", task)
        }
        func reminder(_ date: Date?, _ title: String) -> AIToolResult {
            let body = title.trimmingCharacters(in: trim)
            guard let date, date > now, !body.isEmpty else { return receipt("提醒", "未添加", "请提供未来的时间和提醒内容。") }
            study.addMemo(body, kind: .date, tomorrow: false, deadline: date)
            return receipt(
                "提醒", study.notebook.memos.first?.deadline == date ? "已添加" : "未写入", date.formatted() + " · " + body)
        }
        if let m = match(
            pre + #"(?:在|设置|提醒我|提醒|[ ：:])*([0-9]{1,5})\s*(分钟|小时|天)(?:之)?后[ ，,]*(提醒我|提醒|叫我)?(.{1,220})$"#, q),
            let amount = Int(m[1]), q.contains("提醒") || q.contains("叫我")
        {
            return reminder(
                Calendar.current.date(
                    byAdding: m[2] == "天" ? .day : m[2] == "小时" ? .hour : .minute, value: amount, to: now), m[4])
        }
        if let m = match(
            pre
                + #"(?:在|设置|提醒我|提醒|[ ：:])*(今天|明天|后天)?(早上|上午|下午|晚上)?\s*(\d{1,2})(?:点|:|：)(\d{1,2}|半)?分?[ ，,]*(提醒我|提醒|叫我)?(.{1,220})$"#,
            q),
            let h = Int(m[3]), q.contains("提醒") || q.contains("叫我")
        {
            let hour = h + ((m[2] == "下午" || m[2] == "晚上") && h < 12 ? 12 : 0)
            let minute = m[4] == "半" ? 30 : Int(m[4]) ?? 0
            guard hour < 24 && minute < 60 else { return reminder(nil, "") }
            let cal = Calendar.current
            let day = cal.date(byAdding: .day, value: m[1] == "后天" ? 2 : m[1] == "明天" ? 1 : 0, to: now) ?? now
            return reminder(cal.date(bySettingHour: hour, minute: minute, second: 0, of: day), m[6])
        }
        if match(pre + "(?:打开|调出|展开|去)(?:一下|随身|文件|已有|的| )*(中转站|文件站|工作流)(?:中心|页面|吧|好吗|[ ？?。！!])*$", q) != nil {
            let workflow = q.contains("工作流")
            if workflow { room.open(.flows) } else { Station.shared.showFloat() }
            return receipt(workflow ? "工作流" : "中转站", "已请求打开", workflow ? "工作流中心" : "随身中转站")
        }
        if match(pre + "(?:把|将|这个|这份|文件|文档|word|docx?| )*(?:转成|转为|转换成|转换为|转|导出为) *pdf(?:文件|格式|吧|好吗|一下|[ ？?。！!])*$", q)
            != nil
        {
            guard let file = attachment, ["doc", "docx"].contains(file.pathExtension.lowercased()),
                (try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])).map({
                    $0.isRegularFile == true && $0.isSymbolicLink != true
                }) == true
            else { return receipt("文档转 PDF", "等待文件", "请点输入框旁的回形针选择 Word 文件，再发送转换请求。") }
            if let missing = FlowOp.office.missing { return receipt("文档转 PDF", "不可用", missing) }
            var node = FlowNode(.office)
            node.format = "pdf"
            let recipe = FlowRecipe("AI 对话 · Word 转 PDF", "doc.richtext", "仅转换本次提供的文件", [node])
            let hub = FlowHub.shared
            hub.enqueue(recipe, files: [file])
            let accepted =
                hub.queue.contains { $0.recipe.id == recipe.id }
                || hub.active.contains { $0.request.recipe.id == recipe.id }
            return receipt("文档转 PDF", accepted ? "已提交" : "未提交", accepted ? "在工作流中心查看处理进度，原件保留。" : hub.message)
        }
        return nil
    }
}

struct AIReaction: Codable {
    var text, emotion: String
    var intensity: Double
    var expression, action, voice_style: String
    var clip: Int?
}

enum AIActionCoordinator {
    static let emotions = [
        "normal": "平静", "happy": "开心", "excited": "兴奋", "shy": "害羞", "angry": "生气", "soft": "温柔",
        "comfort": "安慰", "sad": "委屈", "worried": "担心", "sleepy": "困倦", "relaxed": "放松", "serious": "认真",
        "thinking": "思考", "tease": "俏皮",
    ]
    static func profile(_ name: String) -> [String: Any] {
        guard roster.contains(name) else { return [:] }
        let file = "Profiles/" + name + ".json"
        for src in [aiHome, resources.appendingPathComponent("AI")] {
            let url = src.appendingPathComponent(file)
            if ordinaryAsset(url, upTo: 2_000_000), let data = try? Data(contentsOf: url),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                object["actor"] as? String == name
            {
                return object
            }
        }
        return [:]
    }
    static func reaction(_ actor: String, _ text: String, _ emotion: String, _ style: String) -> AIReaction {
        let info = profile(actor)
        let o = room.opt(actor)
        let key = emotions[emotion] == nil ? "normal" : emotion
        let exp = (info["expressions"] as? [String: String])?[key] ?? ""
        let action = (info["actions"] as? [String: String])?[key] ?? ""
        let index = (info["signature"] as? [String: Int])?[key]
        let clip = index.flatMap { Wardrobe.choice(actor).stage?.clips.indices.contains($0) == true ? $0 : nil }
        let intensity = min(
            1, (0.25 + 0.75 * o.levels[4]) * (["normal", "comfort", "soft", "thinking"].contains(key) ? 0.60 : 1))
        return AIReaction(
            text: text, emotion: key, intensity: intensity, expression: expressions.contains(exp) ? exp : "微笑",
            action: gestures.contains(action) ? action : "", voice_style: style, clip: clip)
    }
    static func play(_ actor: String, _ r: AIReaction) {
        guard !room.invisible, !room.prefs.paused, let pet = room.controller?.pets[actor],
            !pet.moving, !pet.pressed, !pet.dropping, pet.priority < 5 || instant >= pet.until
        else { return }
        let o = room.opt(actor)
        let quiet = ["soft", "comfort", "sleepy", "thinking", "normal", "serious", "worried"].contains(r.emotion)
        let small = quiet || r.intensity < 0.4 || o.levels[0] < 0.2
        if let i = r.clip, pet.performPiece(i, faceOnly: small, level: 4) { return }
        if !small, !r.action.isEmpty {
            pet.react(r.action, 2.2, 4)
        } else if expressions.contains(r.expression) {
            pet.react(r.expression, 1.85, 4)
        }
    }
}
