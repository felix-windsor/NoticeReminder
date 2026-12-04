import Foundation

struct NoticeTask: Identifiable {
    let id = UUID()
    var title: String
    var evidence: String
    var dayHint: String
    var timeHint: String
    var date: Date
    var confirmed = false
    var selected = true
    var showSource = false
    var saved = false
}

enum NoticeParser {
    static let example = "周五去科技馆，周三晚上八点前交回执。当天穿校服，带水杯，原定周四的美术课照常。"
    static let dayPattern = #"(?:[0-9]{4}年)?[0-9]{1,2}月[0-9]{1,2}[日号]?|(?:本|这|下)?(?:星期|周)[一二三四五六日天]|今天|今日|明天|明日|后天"#
    static let clockPattern = #"(?:凌晨|早上|早晨|上午|中午|下午|傍晚|晚上|晚|早)?\s*(?:[0-9]{1,2}|[零一二两三四五六七八九十]{1,3})(?:[:：][0-9]{2}|[点时](?:半|[0-9]{1,2}分?)?)"#
    static let actionPattern = #"提交|上交|交回|交齐|交费|缴|交|填写|填报|填|完成|报名|回复|确认|签字|签名|上传|发送|领取|携带|带上|带齐|准备|穿好|穿|带|集合|签到|归还|归队|打卡"#
    static let ignorePattern = #"照常|不用|无需|不必|不需要|不要|取消|暂缓|推迟|延期|改为|更改|改到|已交|已完成|免交"#

    static func match(_ pattern: String, in text: String) -> String? {
        guard let range = text.range(of: pattern, options: .regularExpression) else { return nil }
        return String(text[range])
    }

    static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func number(_ text: String) -> Int? {
        if let n = Int(text) { return n }
        let digits: [Character: Int] = ["零":0,"一":1,"二":2,"两":2,"三":3,"四":4,"五":5,"六":6,"七":7,"八":8,"九":9]
        if let ten = text.firstIndex(of: "十") {
            let tens = text[..<ten]
            let ones = text[text.index(after: ten)...]
            return (tens.first.flatMap { digits[$0] } ?? 1) * 10 + (ones.first.flatMap { digits[$0] } ?? 0)
        }
        return text.first.flatMap { digits[$0] }
    }

    // Dates are picker suggestions. An undated screenshot never establishes the sending week.
    static func suggestedDate(day: String, clock: String, now: Date, calendar: Calendar = .current) -> Date {
        var base = calendar.startOfDay(for: now)
        if day.contains("月") {
            let parts = day.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init)
            if parts.count >= 2 {
                let year = parts.count == 3 ? parts[0] : calendar.component(.year, from: now)
                base = calendar.date(from: DateComponents(year: year, month: parts[parts.count - 2], day: parts.last)) ?? base
            }
        } else if let char = day.last, let index = Array("日一二三四五六").firstIndex(of: char == "天" ? "日" : char), day.contains("周") || day.contains("星期") {
            let today = calendar.component(.weekday, from: now) - 1
            let mondayBased = (today + 6) % 7
            let target = (index + 6) % 7
            let delta = day.hasPrefix("下") ? 7 - mondayBased + target : (day.hasPrefix("本") || day.hasPrefix("这") ? target - mondayBased : (index - today + 7) % 7)
            base = calendar.date(byAdding: .day, value: delta, to: base) ?? base
        } else if ["明日","明天","后天"].contains(day) {
            base = calendar.date(byAdding: .day, value: day == "后天" ? 2 : 1, to: base) ?? base
        }
        var hour = 8, minute = 0
        if let raw = match(#"[0-9零一二两三四五六七八九十]+"#, in: clock), let value = number(raw) {
            hour = value
            if match("下午|晚上|傍晚|晚|中午", in: clock) != nil && hour < 12 { hour += 12 }
            if clock.contains("半") { minute = 30 }
            else if let tail = clock.split(whereSeparator: { ":：点时".contains($0) }).dropFirst().first {
                minute = Int(tail.filter(\.isNumber)) ?? 0
            }
        }
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: base) ?? base
    }

    static func make(title: String, evidence: String, day: String, clock: String, now: Date) -> NoticeTask {
        NoticeTask(title: title, evidence: evidence, dayHint: day, timeHint: clock,
                   date: suggestedDate(day: day, clock: clock, now: now))
    }

    static func parse(_ text: String, now: Date = Date()) -> [NoticeTask] {
        if match("取消|延期|推迟|改为|改到|更改为|改至|改期|提前至", in: text) != nil { return [] }
        if match(#"(?:如果|只限|仅限|尚未|还未|未报名|未交|未提交)[^。，,；;\n]*[，,]"#, in: text) != nil { return [] }
        var result: [NoticeTask] = []
        var event: (day: String, quote: String)?
        for sentence in text.components(separatedBy: CharacterSet(charactersIn: "。！？；;\n")) {
            var previousPreparation = false
            var localDay = "", localClock = "", localQuote = ""
            for raw in sentence.components(separatedBy: CharacterSet(charactersIn: "，,")) {
                let clause = clean(raw)
                guard !clause.isEmpty else { continue }
                if match(ignorePattern, in: clause) != nil {
                    previousPreparation = false
                    continue
                }
                let day = match(dayPattern, in: clause)
                let clock = match(clockPattern, in: clause)
                let refersToEvent = clause.contains("当天") || clause.contains("当日")
                if let day {
                    localDay = day; localClock = ""; localQuote = clause
                }
                if refersToEvent {
                    localDay = event?.day ?? ""; localQuote = event?.quote ?? ""; localClock = ""
                }
                if let clock { localClock = clean(clock) }
                guard let action = clause.range(of: actionPattern, options: .regularExpression) else {
                    if let day, match("去|参观|春游|秋游|研学|举行|举办|出游|出发|活动", in: clause) != nil {
                        event = (day, clause)
                    }
                    previousPreparation = false
                    continue
                }
                let conditional = match("仅|只限|如需|如果|尚未|还未|未交|未报名|未提交|有意|自愿", in: clause) != nil
                let title = conditional ? clause : clean(String(clause[action.lowerBound...]))
                let preparation = match("^(穿|携带|带|准备)", in: title) != nil
                if preparation && previousPreparation && day == nil && clock == nil && !refersToEvent, !result.isEmpty {
                    result[result.count - 1].title += "、" + title
                    result[result.count - 1].evidence += "，" + clause
                } else {
                    let resolvedDay = localDay
                    let context = localQuote
                    let evidence = context.isEmpty || context == clause ? clause : context + " … " + clause
                    result.append(make(title: title, evidence: evidence, day: resolvedDay, clock: localClock, now: now))
                }
                previousPreparation = preparation
            }
        }
        return result
    }
}
