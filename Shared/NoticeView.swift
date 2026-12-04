import SwiftUI
import UniformTypeIdentifiers
import ImageIO

private let pine = Color(red: 0.09, green: 0.37, blue: 0.31)
private let paper = Color(red: 0.97, green: 0.97, blue: 0.94)

struct NoticeView: View {
    var initialText = ""
    var initialImage: Data?
    var finish: (() -> Void)?
    @State private var text = ""
    @State private var imageData: Data?
    @State private var tasks: [NoticeTask] = []
    @State private var reviewed = false
    @State private var importing = false
    @State private var source: String?
    @State private var busy = ""
    @State private var message = ""
    @State private var useModel = false
    @State private var started = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Label("通知夹", systemImage: "tray.full.fill").font(.headline).foregroundStyle(pine)
                    Spacer()
                    if let finish { Button("关闭", action: finish) }
                }
                Text(reviewed ? "核对提醒" : "群通知变提醒")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                if !busy.isEmpty { ProgressView(busy) }
                if !message.isEmpty {
                    Text(message).font(.callout).foregroundStyle(.primary).padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading).background(.white, in: RoundedRectangle(cornerRadius: 10))
                }
                if reviewed { review } else { input }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(22).frame(maxWidth: .infinity)
            .disabled(!busy.isEmpty)
        }
        .background(paper)
        .preferredColorScheme(.light)
        .tint(pine)
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let url):
                Task { await readFile(url) }
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError { message = error.localizedDescription }
            }
        }
        .sheet(isPresented: Binding(get: { source != nil }, set: { if !$0 { source = nil } })) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack { Text("核对原文").font(.title2.bold()); Spacer(); Button("完成") { source = nil } }
                    if let source, !source.isEmpty {
                        Text(source).font(.headline).padding(12).background(paper, in: RoundedRectangle(cornerRadius: 10))
                    }
                    Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    if let imageData, let image = preview(imageData) {
                        Image(decorative: image, scale: 1).resizable().scaledToFit().accessibilityLabel("通知原始截图")
                    }
                }.padding(22)
            }.frame(idealWidth: 520, idealHeight: 460).preferredColorScheme(.light)
        }
        .task {
            guard !started else { return }
            started = true
            if let initialImage { await loadImage(initialImage) } else { text = initialText }
            if finish != nil && !NoticeParser.clean(text).isEmpty { await extract() }
        }
    }

    private var input: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text(imageData == nil ? "通知原文" : "识别文字 · 可校对").font(.headline); Spacer()
                Button("试用科技馆示例") { text = NoticeParser.example; imageData = nil; message = "" }
            }
            ZStack(alignment: .topLeading) {
                TextEditor(text: $text).font(.body).scrollContentBackground(.hidden)
                    .padding(10).frame(minHeight: 150)
                if text.isEmpty { Text("把家长群里的通知粘贴到这里…").foregroundStyle(.secondary).padding(16).allowsHitTesting(false) }
            }.background(.white, in: RoundedRectangle(cornerRadius: 12))
            Button { importing = true } label: { Label("从文件选截图", systemImage: "photo") }
            #if os(iOS)
            PhotoInput { data in await loadImage(data) } onError: { message = $0 }
            #endif
            if DeviceServices.canUseModel {
                Toggle("用设备上的中文模型提取", isOn: $useModel)
            }
            Button { Task { await extract() } } label: {
                Label("提取提醒", systemImage: "checklist").frame(maxWidth: .infinity).padding(.vertical, 4)
            }.buttonStyle(.borderedProminent).disabled(NoticeParser.clean(text).isEmpty)
            Label("截图与文字在本机处理", systemImage: "lock").foregroundStyle(.secondary).font(.caption)
        }
    }

    private var selected: [NoticeTask] { tasks.filter { $0.selected && !$0.saved } }
    private var canSave: Bool { !selected.isEmpty && selected.allSatisfy { $0.confirmed && !NoticeParser.clean($0.title).isEmpty } }

    private var review: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Button("查看整段通知") { source = "" }; Spacer()
                Button(tasks.contains(where: { $0.saved }) ? "下一则通知" : "返回编辑") {
                    if tasks.contains(where: { $0.saved }) { text = ""; imageData = nil }
                    tasks = []; reviewed = false; message = ""
                }
            }
            if !tasks.isEmpty { Text("请对照通知发送日期，逐条确认提醒时间。").font(.subheadline).foregroundStyle(.secondary) }
            ForEach($tasks) { $task in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Button { task.selected.toggle() } label: {
                            Image(systemName: task.saved || task.selected ? "checkmark.square.fill" : "square").font(.title2)
                        }.buttonStyle(.plain).foregroundStyle(pine).accessibilityLabel(task.selected ? "取消选择" : "选择提醒")
                        TextField("提醒内容", text: $task.title, axis: .vertical).font(.headline)
                        if task.saved { Text("已添加").font(.caption).foregroundStyle(pine) }
                    }.disabled(task.saved)
                    Button { source = task.evidence } label: { Label("对照原文", systemImage: "text.quote") }.font(.caption)
                    if task.selected && !task.saved {
                        Text((task.dayHint.isEmpty ? "原文日期待核对" : "原文日期 · " + task.dayHint) + "　" +
                             (task.timeHint.isEmpty ? "请自选提醒时刻" : "原文时间 · " + task.timeHint))
                            .font(.caption).foregroundStyle(.secondary)
                        DatePicker("提醒时间", selection: $task.date, displayedComponents: [.date, .hourAndMinute])
                            .onChange(of: task.date) { _, _ in task.confirmed = false }
                        Button { task.confirmed.toggle() } label: {
                            Label(task.confirmed ? "已确认日期与时间" : "确认这个日期与时间",
                                  systemImage: task.confirmed ? "checkmark.circle.fill" : "circle")
                        }.buttonStyle(.bordered)
                    }
                }.padding(15).background(.white, in: RoundedRectangle(cornerRadius: 14))
            }
            Button { tasks.append(NoticeParser.make(title: "", evidence: text, day: "", clock: "", now: Date())) } label: {
                Label("手动补一条", systemImage: "plus")
            }
            Button { Task { await save() } } label: {
                Label("添加到系统提醒事项（" + String(selected.count) + "）", systemImage: "bell")
                    .frame(maxWidth: .infinity).padding(.vertical, 4)
            }.buttonStyle(.borderedProminent).disabled(!canSave)
        }
    }

    @MainActor private func extract() async {
        guard busy.isEmpty else { return }
        busy = "正在提取…"; defer { busy = "" }
        do {
            tasks = useModel ? try await DeviceServices.modelTasks(text) : NoticeParser.parse(text)
            message = tasks.isEmpty ? "没有找到明确的待办，可以手动补一条。" : ""
            reviewed = true
        } catch { message = error.localizedDescription }
    }
    @MainActor private func save() async {
        guard busy.isEmpty, canSave else { return }
        busy = "正在添加…"; defer { busy = "" }
        let pending = selected
        do {
            try await DeviceServices.save(pending)
            let ids = Set(pending.map(\.id))
            for i in tasks.indices where ids.contains(tasks[i].id) { tasks[i].saved = true }
            message = "已添加 " + String(pending.count) + " 条系统提醒。"
        } catch { message = error.localizedDescription }
    }
    @MainActor private func loadImage(_ data: Data) async {
        busy = "正在本机识别截图…"; defer { busy = "" }
        do {
            let recognized = try await DeviceServices.recognize(data)
            text = recognized; imageData = data; message = ""
        } catch { message = error.localizedDescription }
    }
    @MainActor private func readFile(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do { try await loadImage(Data(contentsOf: url, options: .mappedIfSafe)) }
        catch { message = error.localizedDescription }
    }
    private func preview(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1800, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary)
    }
}

#if os(iOS)
import PhotosUI

private struct PhotoInput: View {
    var receive: (Data) async -> Void
    var onError: (String) -> Void
    @State private var selected: PhotosPickerItem?
    var body: some View {
        PhotosPicker(selection: $selected, matching: .images) { Label("从相册选截图", systemImage: "photo.on.rectangle") }
            .onChange(of: selected) { _, item in
                guard let item else { return }
                Task {
                    defer { selected = nil }
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self) else { throw NoticeError("无法读取这张照片。") }
                        await receive(data)
                    } catch { onError(error.localizedDescription) }
                }
            }
    }
}
#endif
