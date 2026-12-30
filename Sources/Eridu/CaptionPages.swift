import AppKit

/// Long lines share the pet's existing bubble. The two languages turn pages
/// together, with approximate boundaries based on the recording's playhead.
struct CaptionPages {
    var pages: [String]
    var session: UInt64
    var began: Double
    var length: Double
    var size: CGSize
    var text: String
    var index = 0

    static func font(_ width: CGFloat) -> NSFont {
        NSFont.systemFont(ofSize: min(13, max(10, width * 0.06)), weight: .medium)
    }

    static func attributed(_ text: String, width: CGFloat) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byCharWrapping
        return NSAttributedString(
            string: text, attributes: [.foregroundColor: NSColor.white, .font: font(width), .paragraphStyle: paragraph])
    }

    static func maxHeight(_ size: CGSize) -> CGFloat {
        max(size.height * 0.24, font(size.width).pointSize * 3 + 14)
    }

    static func height(_ string: NSAttributedString, width: CGFloat) -> CGFloat {
        ceil(string.boundingRect(with: CGSize(width: max(80, width - 18) - 18, height: 4096),
              options: [.usesLineFragmentOrigin, .usesFontLeading]).height) + 14
    }

    static func layout(_ raw: String, size: CGSize) -> [String] {
        let lines = raw.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true)
            .map { Array($0.filter { !$0.isNewline }.prefix(8192)) }
        guard !lines.isEmpty else { return [raw] }
        let point = font(size.width).pointSize
        let characters = max(4, Int((max(80, size.width - 18) - 20) / (point * 1.08)))
        let limit = maxHeight(size)
        let rows = max(1, Int((limit - 14) / (point * 1.48)) / lines.count)
        var capacity = max(1, characters * rows)
        // Character counts alone miss fallback fonts, punctuation wrapping and emoji.
        // Validate with the same paragraph style and insets that InkView will draw.
        while true {
            let candidate = split(lines, capacity: capacity)
            if capacity == 1 || candidate.allSatisfy({
                height(attributed($0, width: size.width), width: size.width) <= limit
            }) { return candidate }
            capacity = max(1, capacity - max(1, capacity / 6))
        }
    }

    private static func split(_ lines: [[Character]], capacity: Int) -> [String] {
        let count = max(1, ((lines.map(\.count).max() ?? 0) + capacity - 1) / capacity)
        if count == 1 { return [lines.map { String($0) }.joined(separator: "\n")] }
        let breaks = Set("。．！？…，、；.?!, ")
        var result = Array(repeating: "", count: count)
        for line in lines {
            var start = 0
            for slot in result.indices {
                let left = count - slot
                let preferred = min(line.count, start + (line.count - start + left - 1) / left)
                let lower = max(start + 1, max(preferred - 4, line.count - capacity * (left - 1)))
                let upper = min(line.count - left + 1, min(start + capacity, preferred + 3))
                var end = preferred
                if left > 1, lower <= upper {
                    end = (lower...upper).filter { breaks.contains(line[$0 - 1]) }
                        .min { abs(preferred - $0) < abs(preferred - $1) } ?? preferred
                }
                if start < end {
                    if !result[slot].isEmpty { result[slot].append("\n") }
                    result[slot].append(contentsOf: line[start..<end])
                    start = end
                }
            }
        }
        return result.filter { !$0.isEmpty }
    }
}

extension Companion {
    func beginCaption(_ line: String, duration: Double) {
        let voice = Voice.shared
        let length = max(voice.captionSeconds, duration)
        let pages = CaptionPages.layout(line, size: bounds.size)
        captionRun = CaptionPages(pages: pages, session: voice.playbackGeneration, began: instant,
                                  length: length, size: bounds.size, text: line)
        bubble = pages.first ?? line
        bubbleUntil = instant + length + 0.6
        effect.needsDisplay = true
    }

    func updateCaption(_ now: Double) {
        guard var state = captionRun else { return }
        let voice = Voice.shared
        guard state.session == voice.playbackGeneration, voice.captions != "none", !voice.silent,
              !bubble.isEmpty, now < bubbleUntil else {
            bubble = ""
            captionRun = nil
            effect.needsDisplay = true
            return
        }
        if state.size != bounds.size {
            state.pages = CaptionPages.layout(state.text, size: bounds.size)
            state.size = bounds.size
            state.index = -1
        }
        let progress = voice.progress(name) ?? (now - state.began) / max(0.1, state.length)
        let next = max(0, min(state.pages.count - 1, Int(progress * Double(state.pages.count))))
        if state.index != next, state.pages.indices.contains(next) {
            state.index = next
            captionRun = state
            bubble = state.pages[next]
            effect.needsDisplay = true
        }
    }
}
