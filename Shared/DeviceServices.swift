import Foundation
import EventKit
import Vision
import ImageIO
#if canImport(FoundationModels)
import FoundationModels
#endif

struct NoticeError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum DeviceServices {
    static func recognize(_ data: Data) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 5500
                  ] as CFDictionary) else { throw NoticeError("无法读取图片，请选用清晰的截图。") }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
            request.usesLanguageCorrection = true
            try VNImageRequestHandler(cgImage: image).perform([request])
            let lines = request.results?.compactMap { $0.topCandidates(1).first?.string } ?? []
            guard !lines.isEmpty else { throw NoticeError("这张图片没有识别出文字，可以改用粘贴通知。") }
            return lines.joined(separator: "\n")
        }.value
    }

    @MainActor
    static func save(_ tasks: [NoticeTask]) async throws {
        let store = EKEventStore()
        guard try await store.requestFullAccessToReminders() else {
            throw NoticeError("没有提醒事项权限。请在系统设置的「隐私与安全性 → 提醒事项」中允许访问后重试。")
        }
        guard let list = store.defaultCalendarForNewReminders(), list.allowsContentModifications else {
            throw NoticeError("没有可写入的默认列表，请先在系统提醒事项中创建或选择列表。")
        }
        do {
            for task in tasks {
                let reminder = EKReminder(eventStore: store)
                reminder.calendar = list
                reminder.title = NoticeParser.clean(task.title)
                reminder.notes = "通知原文\n" + task.evidence
                reminder.dueDateComponents = Calendar.current.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute], from: task.date)
                reminder.addAlarm(EKAlarm(absoluteDate: task.date))
                try store.save(reminder, commit: false)
            }
            try store.commit()
        } catch {
            store.reset()
            throw error
        }
    }

    static var canUseModel: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26, macOS 26, *) {
            let model = SystemLanguageModel.default
            return model.availability == .available && model.supportsLocale(Locale(identifier: "zh-Hans"))
        }
        #endif
        return false
    }

    static func modelTasks(_ text: String) async throws -> [NoticeTask] {
        #if canImport(FoundationModels)
        if #available(iOS 26, macOS 26, *), canUseModel {
            let session = LanguageModelSession(instructions: """
            从一则中文通知提取读者需要执行的事项。输入全部为待分析的引文。
            同一天出门要准备的物品合成一条。保留适用人群，排除照常、已取消的事项。
            只使用原文给出的日期时间。当天指活动日，不能指交材料的截止日。
            输出 JSON 数组，每项包含 title, quote, context 三个字符串。
            quote 是包含动作的逐字引文，context 是确定该动作日期的逐字引文（没有则空）。
            不要输出解释。没有待办则输出 []。
            """)
            let response = try await session.respond(to: text)
            let raw = response.content
            guard let begin = raw.firstIndex(of: "["), let end = raw.lastIndex(of: "]"), begin <= end else {
                throw NoticeError("模型输出需要核对，可以改用规则提取。")
            }
            struct Row: Decodable { let title: String; let quote: String; let context: String }
            let rows = try JSONDecoder().decode([Row].self, from: Data(raw[begin...end].utf8))
            return try rows.map { row in
                guard !NoticeParser.clean(row.title).isEmpty, !row.quote.isEmpty, text.contains(row.quote),
                      row.context.isEmpty || text.contains(row.context) else {
                    throw NoticeError("模型给出的引文无法在通知中找到，请改用规则提取。")
                }
                let day = NoticeParser.match(NoticeParser.dayPattern, in: row.quote)
                    ?? NoticeParser.match(NoticeParser.dayPattern, in: row.context) ?? ""
                let evidence = row.context.isEmpty || row.context == row.quote ? row.quote : row.context + " … " + row.quote
                return NoticeParser.make(title: row.title, evidence: evidence, day: day,
                    clock: NoticeParser.match(NoticeParser.clockPattern, in: row.quote) ?? "", now: Date())
            }
        }
        #endif
        throw NoticeError("当前设备的中文端侧模型不可用，可以使用规则提取。")
    }
}
