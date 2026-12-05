//
//  ReviewView.swift
//  DuiCuo
//

import SwiftUI

struct ReviewView: View {
    @Bindable var coordinator: FlowCoordinator
    @Environment(AppStore.self) private var store
    @State private var showDraftSaved = false
    @State private var showAnalysisMissing = false
    @State private var showSendConfirm = false
    @FocusState private var focusedMessage: UUID?

    var body: some View {
        VStack(spacing: 0) {
            header
            Hairline()
            messageList
            Hairline()
            footer
        }
        .background(AppPalette.canvas.ignoresSafeArea())
        .navigationTitle("核对对话")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("关闭") { coordinator.dismiss() }
                    .accessibilityLabel("关闭核对")
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("互换双方身份", systemImage: "arrow.left.arrow.right") {
                        coordinator.conversation.swapAllSpeakers()
                    }
                    Button("添加一条消息", systemImage: "plus") {
                        addMessage()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("更多操作")
            }
        }
        .alert("已存为草稿", isPresented: $showDraftSaved) {
            Button("继续编辑", role: .cancel) {}
            Button("完成") { coordinator.dismiss() }
        } message: {
            Text("分析服务尚未配置，这段对话只保存在本机。可以随时从记录里回来改。")
        }
        .sheet(isPresented: $showSendConfirm) {
            AnalysisConfirmContainer(coordinator: coordinator, staysOnReport: false)
        }
        .alert("分析服务尚未配置", isPresented: $showAnalysisMissing) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("请先在设置里填写本机模型地址。原来的报告还在。")
        }
        .onAppear(perform: consumeReanalysisRequest)
        .overlay(alignment: .top) {
            if let toast = coordinator.toast {
                ToastBanner(text: toast)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: coordinator.toast)
        .onChange(of: coordinator.toast) { _, value in
            guard value != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                if coordinator.toast == value {
                    coordinator.toast = nil
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("对话名称", text: $coordinator.conversation.title)
                .font(AppFont.section(20))
                .foregroundStyle(AppPalette.ink)
                .accessibilityLabel("对话名称")
            Text("\(coordinator.conversation.nonEmptyMessages.count) 条消息")
                .font(AppFont.caption(13))
                .foregroundStyle(AppPalette.secondaryInk)
            if coordinator.conversation.isSample {
                Text(coordinator.conversation.isPristineSample ? "示例对话，可直接生成对应报告。" : "示例已改过，会按自定义对话处理。")
                    .font(AppFont.caption(13))
                    .foregroundStyle(AppPalette.secondaryInk)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .screenPadding()
        .padding(.vertical, 12)
    }

    private var messageList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach($coordinator.conversation.messages) { $message in
                    ReviewBubble(
                        message: $message,
                        onSwap: { message.speaker = message.speaker.opposite },
                        onDelete: { delete(message.id) }
                    )
                    .focused($focusedMessage, equals: message.id)
                }
                Button {
                    addMessage()
                } label: {
                    Label("补一条漏掉的消息", systemImage: "plus")
                        .font(AppFont.body(15))
                        .foregroundStyle(AppPalette.forest)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                }
                .accessibilityLabel("补一条漏掉的消息")
            }
            .screenPadding()
            .padding(.vertical, 16)
            .padding(.bottom, 28)
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if !coordinator.conversation.canSubmit {
                Text("双方都至少留下一条非空消息，才能生成复盘。")
                    .font(AppFont.caption(13))
                    .foregroundStyle(AppPalette.secondaryInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForestButton(title: "生成复盘", enabled: coordinator.conversation.canSubmit) {
                generate()
            }
        }
        .screenPadding()
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(AppPalette.canvas)
    }

    private func addMessage() {
        let last = coordinator.conversation.messages.last?.speaker ?? .me
        let next = ChatMessage(speaker: last.opposite, text: "")
        coordinator.conversation.messages.append(next)
        focusedMessage = next.id
    }

    private func delete(_ id: UUID) {
        coordinator.conversation.messages.removeAll { $0.id == id }
    }

    private func generate() {
        switch coordinator.generateReview() {
        case .openedSampleReport:
            break
        case .analysisUnavailable:
            saveDraft()
            showDraftSaved = true
        case .needsSendConfirmation:
            showSendConfirm = true
        }
    }

    private func consumeReanalysisRequest() {
        guard coordinator.pendingReanalysis else { return }
        coordinator.pendingReanalysis = false
        switch Reanalysis.prepare(coordinator: coordinator, store: store) {
        case .sampleReady:
            if coordinator.path.last != .report {
                coordinator.path.append(.report)
            }
            coordinator.showToast("示例不发给模型，已换上内置报告")
        case .unavailable:
            showAnalysisMissing = true
        case .confirmSend:
            showSendConfirm = true
        }
    }

    private func saveDraft() {
        let saved = store.saveDraft(coordinator.conversation, existingID: coordinator.recordID)
        coordinator.recordID = saved.id
        coordinator.conversation.id = saved.conversation.id
    }
}

struct ReviewBubble: View {
    @Binding var message: ChatMessage
    var onSwap: () -> Void
    var onDelete: () -> Void
    @State private var showPhoto = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if message.speaker == .me { Spacer(minLength: 36) }
            VStack(alignment: message.speaker == .me ? .trailing : .leading, spacing: 6) {
                Text(message.speaker.displayName)
                    .font(AppFont.caption(12))
                    .foregroundStyle(AppPalette.secondaryInk)
                VStack(alignment: .leading, spacing: 8) {
                    if message.quote != nil {
                        Text("引用")
                            .font(AppFont.caption(11))
                            .foregroundStyle(AppPalette.secondaryInk)
                        TextField("引用的内容", text: quoteBinding, axis: .vertical)
                            .font(AppFont.body(14))
                            .foregroundStyle(AppPalette.secondaryInk)
                    }
                    if message.isImage || message.imageFile != nil {
                        imageCard
                    }
                    if message.quote != nil {
                        Text("回复")
                            .font(AppFont.caption(11))
                            .foregroundStyle(AppPalette.secondaryInk)
                    }
                    TextField(captionPlaceholder, text: captionBinding, axis: .vertical)
                        .font(AppFont.quote(17))
                        .foregroundStyle(AppPalette.ink)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: message.speaker == .me ? .trailing : .leading)
                .background(bubbleColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                HStack(spacing: 16) {
                    Button("换说话人", action: onSwap)
                    Button(message.quote == nil ? "标为引用" : "取消引用", action: toggleQuote)
                    Button("删除", role: .destructive, action: onDelete)
                }
                .font(AppFont.caption(13))
                .foregroundStyle(AppPalette.forest)
            }
            if message.speaker == .other { Spacer(minLength: 36) }
        }
        .sheet(isPresented: $showPhoto) {
            photoSheet
        }
    }

    private var bubbleColor: Color {
        message.speaker == .me ? AppPalette.meTint : AppPalette.otherTint
    }

    private var captionPlaceholder: String {
        if message.quote != nil { return "回复" }
        if message.isImage { return "图片说明（可选）" }
        return "输入原话"
    }

    private var captionBinding: Binding<String> {
        Binding(
            get: {
                if message.isImage, message.text == "[图片]" { return "" }
                return message.text
            },
            set: { newValue in
                if message.isImage, newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    message.text = "[图片]"
                } else {
                    message.text = newValue
                }
            }
        )
    }

    private var quoteBinding: Binding<String> {
        Binding(
            get: { message.quote ?? "" },
            set: { message.quote = $0 }
        )
    }

    private func toggleQuote() {
        if message.quote == nil {
            message.quote = ""
        } else {
            message.quote = nil
        }
    }

    @ViewBuilder
    private var imageCard: some View {
        if message.imageFile != nil {
            Button {
                showPhoto = true
            } label: {
                StoredPhoto(fileName: message.imageFile, maxHeight: message.quote == nil ? 220 : 120)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看保存的图片")
        } else {
            HStack(spacing: 10) {
                Image(systemName: "photo")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(AppPalette.forest)
                    .frame(width: 36, height: 36)
                    .background(AppPalette.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("图片")
                        .font(AppFont.body(15))
                        .foregroundStyle(AppPalette.ink)
                    Text("这一帧没裁到图，可补一句说明")
                        .font(AppFont.caption(12))
                        .foregroundStyle(AppPalette.secondaryInk)
                }
                Spacer(minLength: 0)
            }
            .accessibilityLabel("图片占位")
        }
    }

    private var photoSheet: some View {
        NavigationStack {
            Group {
                if let fileName = message.imageFile, let image = MediaStore.image(named: fileName) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(16)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Text("没有找到这张图。")
                        .font(AppFont.body(16))
                        .foregroundStyle(AppPalette.secondaryInk)
                }
            }
            .background(AppPalette.canvas.ignoresSafeArea())
            .navigationTitle("图片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { showPhoto = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

enum ReanalysisStep {
    case sampleReady
    case unavailable
    case confirmSend
}

enum Reanalysis {
    @MainActor
    static func prepare(coordinator: FlowCoordinator, store: AppStore) -> ReanalysisStep {
        if coordinator.conversation.isPristineSample {
            let built = SampleContent.report(for: coordinator.conversation)
            let saved = store.saveReport(built)
            coordinator.recordID = saved.id
            coordinator.conversation = saved.conversation
            coordinator.report = saved.report ?? built
            return .sampleReady
        }
        if !AnalysisService.isConfigured {
            return .unavailable
        }
        return .confirmSend
    }
}

struct AnalysisConfirmContainer: View {
    @Bindable var coordinator: FlowCoordinator
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var staysOnReport: Bool

    @State private var isAnalyzing = false
    @State private var statusText = "正在确认电脑上的模型服务。"
    @State private var errorText: String?
    @State private var task: Task<Void, Never>?

    var body: some View {
        SendConfirmSheet(
            text: OllamaClient.transcript(for: coordinator.conversation),
            endpoint: AnalysisSettings.baseURL,
            model: AnalysisSettings.model,
            isSending: isAnalyzing,
            statusText: statusText,
            errorText: errorText,
            onCancel: {
                task?.cancel()
                isAnalyzing = false
                dismiss()
            },
            onConfirm: {
                task?.cancel()
                task = Task { await run() }
            }
        )
    }

    private func run() async {
        isAnalyzing = true
        errorText = nil
        statusText = "正在确认电脑上的模型服务。"
        defer { isAnalyzing = false }
        do {
            try await OllamaClient.ensureReachable()
            if Task.isCancelled { return }
            statusText = "已经连上，模型正在写报告。"
            let report = try await OllamaClient.analyze(coordinator.conversation)
            if Task.isCancelled { return }
            let saved = store.saveReport(report)
            coordinator.recordID = saved.id
            coordinator.conversation = saved.conversation
            coordinator.report = saved.report ?? report
            dismiss()
            if staysOnReport {
                coordinator.showToast("报告已按新的分析更新")
            } else if coordinator.path.last != .report {
                coordinator.path.append(.report)
            }
        } catch is CancellationError {
            return
        } catch {
            errorText = error.localizedDescription
        }
    }
}

struct SendConfirmSheet: View {
    let text: String
    let endpoint: String
    let model: String
    var isSending: Bool
    var statusText: String
    var errorText: String?
    var onCancel: () -> Void
    var onConfirm: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("下面这段原文会发给 \(endpoint) 上的 \(model)。图片不会上传，只有文字说明。")
                        .font(AppFont.body(16))
                        .foregroundStyle(AppPalette.secondaryInk)
                    Text(text)
                        .font(AppFont.body(16))
                        .foregroundStyle(AppPalette.ink)
                        .textSelection(.enabled)
                    if let errorText {
                        Text(errorText)
                            .font(AppFont.body(16))
                            .foregroundStyle(Color.red)
                    }
                }
                .screenPadding()
                .padding(.vertical, 16)
            }
            .background(AppPalette.canvas.ignoresSafeArea())
            .navigationTitle("确认发送")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: onCancel)
                        .disabled(isSending)
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    if isSending {
                        Text(statusText)
                            .font(AppFont.caption(13))
                            .foregroundStyle(AppPalette.secondaryInk)
                    }
                    ForestButton(title: isSending ? "分析中" : "发送并分析", enabled: !isSending, action: onConfirm)
                }
                .screenPadding()
                .padding(.vertical, 12)
                .background(AppPalette.canvas)
            }
        }
        .interactiveDismissDisabled(isSending)
    }
}
