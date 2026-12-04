import AppKit
import Foundation

@main
struct Check {
    static func main() async throws {
        let rows = NoticeParser.parse(NoticeParser.example)
        precondition(rows.map(\.title) == ["交回执", "穿校服、带水杯"])
        precondition(rows.map(\.dayHint) == ["周三", "周五"])
        precondition(Calendar.current.component(.hour, from: rows[0].date) == 20)
        precondition(rows[1].evidence.contains("周五去科技馆") && rows[1].evidence.contains("当天穿校服，带水杯"))
        precondition(rows.allSatisfy { !$0.confirmed })
        precondition(NoticeParser.parse("周一照常上课。").isEmpty)
        precondition(NoticeParser.parse("周三交回执，现改为周五。").isEmpty)
        precondition(NoticeParser.parse("请填写报名表。").first?.dayHint == "")
        precondition(NoticeParser.parse("明天下午3:15提交作业").first.map { Calendar.current.component(.minute, from: $0.date) } == 15)
        precondition(NoticeParser.parse("仅限未报名的同学，请填写报名表。").isEmpty)
        // Generate a clean screenshot fixture and exercise Vision with real pixels.
        let picture = NSImage(size: NSSize(width: 1150, height: 180))
        picture.lockFocus()
        NSColor.white.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: picture.size)).fill()
        let lines = ["周五去科技馆，周三晚上八点前交回执。", "当天穿校服，带水杯，原定周四的美术课照常。"]
        for (index, line) in lines.enumerated() {
            (line as NSString).draw(at: NSPoint(x: 24, y: 105 - index * 65),
                withAttributes: [.font: NSFont.systemFont(ofSize: 36), .foregroundColor: NSColor.black])
        }
        picture.unlockFocus()
        let data = NSBitmapImageRep(data: picture.tiffRepresentation!)!.representation(using: .png, properties: [:])!
        let text = try await DeviceServices.recognize(data)
        let fromImage = NoticeParser.parse(text)
        print("OCR:", text, "\nCards:", fromImage.map(\.title))
        guard fromImage.count == 2, fromImage.first?.dayHint == "周三", fromImage.last?.dayHint == "周五",
              fromImage.last?.title.contains("水杯") == true else { throw NoticeError("截图识别后的卡片与预期不符") }
        print("端侧中文模型可用：", DeviceServices.canUseModel)
        print("文字、日期、条件、取消与截图测试通过。")
    }
}
