//
//  ReportView.swift
//  DuiCuo
//

import SwiftUI
import UIKit

enum ReportTab: String, CaseIterable, Identifiable {
    case overview = "总览"
    case lines = "逐句"
    case next = "下次怎么说"
    var id: String { rawValue }
}

enum LineFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case me = "我方"
    case other = "对方"
    var id: String { rawValue }
}

struct ReportView: View {
    @Bindable var coordinator: FlowCoordinator
    @Environment(AppStore.self) private var store
    let report: ReviewReport

    @State private var tab: ReportTab = .overview
    @State private var filter: LineFilter = .all
    @State private var expanded: Set<UUID> = []
    @State private var highlightID: UUID?
    @State private var showSharePreview = false
    @State private var showReanalysis = false
    @State private var showAnalysisMissing = false
    @State private var savedNotice = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Picker("报告分段", selection: $tab) {
                ForEach(ReportTab.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .accessibilityLabel("报告分段")

            Hairline()

            ScrollViewReader { proxy in
                ScrollView {
                    Group {
                        switch tab {
                        case .overview:
                            overview
                        case .lines:
                            lines
                        case .next:
                            nextTime
                        }
                    }
                    .screenPadding()
                    .padding(.vertical, 20)
                }
                .onChange(of: tab) { _, newTab in
                    if newTab == .lines, let highlightID {
                        DispatchQueue.main.async {
                            withAnimation {
                                proxy.scrollTo(highlightID, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
        .background(AppPalette.canvas.ignoresSafeArea())
        .navigationTitle("复盘报告")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("完成") { coordinator.dismiss() }
                    .accessibilityLabel("完成并关闭报告")
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("重新分析", systemImage: "arrow.clockwise") {
                        beginReanalysis()
                    }
                    Button("分享摘要", systemImage: "square.and.arrow.up") {
                        showSharePreview = true
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("更多操作")
            }
        }
        .sheet(isPresented: $showSharePreview) {
            SharePreviewSheet(text: report.shareSummary)
        }
        .sheet(isPresented: $showReanalysis) {
            AnalysisConfirmContainer(coordinator: coordinator, staysOnReport: true)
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
            }
        }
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
            HStack(alignment: .firstTextBaseline) {
                Text(report.title)
                    .font(AppFont.section(22))
                    .foregroundStyle(AppPalette.ink)
                Spacer()
            }
            Text("\(report.formattedDate) · 我方 / 对方 · \(report.messageCount) 条消息")
                .font(AppFont.caption(13))
                .foregroundStyle(AppPalette.secondaryInk)
            if report.isSample {
                Text("示例报告")
                    .font(AppFont.caption(13))
                    .fontWeight(.medium)
                    .foregroundStyle(AppPalette.forest)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(AppPalette.apricot, in: Capsule())
                    .accessibilityLabel("示例报告")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .screenPadding()
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 28) {
            ScoreRadar(mine: report.myReview.dimensions, theirs: report.theirReview.dimensions)
            turningPoint
            conflictMoves
            pursuitCycle
            scores(report.myReview)
            scores(report.theirReview)
            notes(report.myReview)
            notes(report.theirReview)
        }
    }

    private var turningPoint: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("争执从这里升级")
                .font(AppFont.section(20))
                .foregroundStyle(AppPalette.ink)

            if let before = message(report.turningPoint.beforeMessageID),
               let after = message(report.turningPoint.afterMessageID) {
                quoteButton(before)
                quoteButton(after)
            }

            Text(report.turningPoint.explanation)
                .font(AppFont.body(16.5))
                .foregroundStyle(AppPalette.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func quoteButton(_ item: ChatMessage) -> some View {
        Button {
            tab = .lines
            filter = .all
            expanded.insert(item.id)
            highlightID = item.id
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.speaker.displayName)
                    .font(AppFont.caption(12))
                    .foregroundStyle(AppPalette.secondaryInk)
                StoredPhoto(fileName: item.imageFile, maxHeight: 140)
                Text(item.lineForAnalysis)
                    .font(AppFont.quote(18))
                    .foregroundStyle(AppPalette.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(item.speaker == .me ? AppPalette.meTint : AppPalette.otherTint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .accessibilityLabel("\(item.speaker.displayName)的原话，点按跳到逐句")
        .accessibilityHint(item.lineForAnalysis)
    }

    private var conflictMoves: some View {
        let items = report.moves ?? []
        return VStack(alignment: .leading, spacing: 12) {
            if !items.isEmpty {
                Text("这一句在做什么")
                    .font(AppFont.section(20))
                    .foregroundStyle(AppPalette.ink)
                ForEach(items) { move in
                    if let item = message(move.messageID) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Text(move.kind.title)
                                    .font(AppFont.caption(12))
                                    .foregroundStyle(AppPalette.forest)
                                if move.kind == .repair, let received = move.received {
                                    Text(received ? "下一句接住了" : "下一句没接住")
                                        .font(AppFont.caption(12))
                                        .foregroundStyle(AppPalette.secondaryInk)
                                }
                            }
                            quoteButton(item)
                            Text(move.note)
                                .font(AppFont.body(15))
                                .foregroundStyle(AppPalette.secondaryInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private var pursuitCycle: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let cycle = report.cycle {
                Text("谁在追，谁在躲")
                    .font(AppFont.section(20))
                    .foregroundStyle(AppPalette.ink)
                if let pursuer = cycle.pursuer, let withdrawer = cycle.withdrawer {
                    Text("\(pursuer.displayName)在追，\(withdrawer.displayName)在躲。这是这一段的走法，不是人格结论。")
                        .font(AppFont.caption(13))
                        .foregroundStyle(AppPalette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(cycle.summary)
                    .font(AppFont.body(16.5))
                    .foregroundStyle(AppPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(cycle.turns) { turn in
                    if let item = message(turn.messageID) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(turn.role.title)
                                .font(AppFont.caption(12))
                                .foregroundStyle(AppPalette.forest)
                            quoteButton(item)
                        }
                    }
                }
            }
        }
    }

    private func scores(_ party: PartyReview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(party.speaker.displayName)
                .font(AppFont.section(20))
                .foregroundStyle(AppPalette.ink)
            ForEach(party.dimensions) { dimension in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(dimension.title)
                            .font(AppFont.body(16))
                            .foregroundStyle(AppPalette.ink)
                        Spacer()
                        Text(scoreText(dimension.value))
                            .font(AppFont.body(16))
                            .fontWeight(.medium)
                            .foregroundStyle(AppPalette.forest)
                    }
                    Text(dimension.reason)
                        .font(AppFont.body(15))
                        .foregroundStyle(AppPalette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func scoreText(_ value: ScoreValue) -> String {
        switch value {
        case .points(let points):
            return "\(points) / 5"
        case .insufficient:
            return "依据不足"
        }
    }

    private func notes(_ party: PartyReview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(party.speaker.displayName)的两处")
                .font(AppFont.body(17))
                .fontWeight(.semibold)
                .foregroundStyle(AppPalette.ink)
            labeledBlock(title: "做得好的地方", body: party.didWell)
            labeledBlock(title: "可以调整的地方", body: party.couldAdjust)
        }
    }

    private func labeledBlock(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(AppFont.caption(13))
                .foregroundStyle(AppPalette.secondaryInk)
            Text(body)
                .font(AppFont.body(16.5))
                .foregroundStyle(AppPalette.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("筛选说话人", selection: $filter) {
                ForEach(LineFilter.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("筛选说话人")

            ForEach(filteredMessages) { item in
                lineRow(item)
                    .id(item.id)
            }
        }
    }

    private var filteredMessages: [ChatMessage] {
        report.conversation.nonEmptyMessages.filter { message in
            switch filter {
            case .all: return true
            case .me: return message.speaker == .me
            case .other: return message.speaker == .other
            }
        }
    }

    private func lineRow(_ item: ChatMessage) -> some View {
        let note = report.notes.first { $0.messageID == item.id }
        let move = report.moves?.first { $0.messageID == item.id }
        let reading = report.readings?.first { $0.messageID == item.id }
        let isOpen = expanded.contains(item.id)
        let isHighlight = highlightID == item.id
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                if isOpen {
                    expanded.remove(item.id)
                } else {
                    expanded.insert(item.id)
                }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(item.speaker.displayName)
                            .font(AppFont.caption(12))
                            .foregroundStyle(AppPalette.secondaryInk)
                        Spacer()
                        if let move {
                            Text(move.kind.title)
                                .font(AppFont.caption(12))
                                .foregroundStyle(AppPalette.forest)
                        }
                        if let note {
                            Text(note.tag)
                                .font(AppFont.caption(12))
                                .foregroundStyle(AppPalette.secondaryInk)
                        }
                    }
                    StoredPhoto(fileName: item.imageFile, maxHeight: 160)
                    Text(item.lineForAnalysis)
                        .font(AppFont.quote(17))
                        .foregroundStyle(AppPalette.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityLabel("\(item.speaker.displayName)，\(note?.tag ?? "")")
            .accessibilityHint(item.lineForAnalysis)

            if isOpen, reading != nil || note != nil {
                VStack(alignment: .leading, spacing: 10) {
                    if let reading {
                        labeledBlock(title: "看见的事实", body: reading.observation)
                        labeledBlock(title: "感受", body: reading.feeling)
                        labeledBlock(title: "需要", body: reading.need)
                        labeledBlock(title: "请求", body: reading.request)
                    }
                    if let note {
                        labeledBlock(title: "对对话的影响", body: note.impact)
                        labeledBlock(title: "可以换个说法", body: note.rewrite)
                    }
                }
                .padding(.top, 4)
            }
            Hairline()
        }
        .padding(.vertical, 8)
        .padding(.horizontal, isHighlight ? 8 : 0)
        .background(
            isHighlight ? AppPalette.apricot : Color.clear,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    private var nextTime: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("可以直接说出口")
                .font(AppFont.section(20))
                .foregroundStyle(AppPalette.ink)

            CopyableLine(speaker: "我方", text: report.nextTime.mine) {
                copy(report.nextTime.mine, toast: "已复制我方的话")
            }
            Hairline()
            CopyableLine(speaker: "对方", text: report.nextTime.theirs) {
                copy(report.nextTime.theirs, toast: "已复制对方的话")
            }
            Hairline()
            CopyableLine(speaker: "双方约定", text: report.nextTime.agreement) {
                copy(report.nextTime.agreement, toast: "已复制约定")
            }

            ForestButton(title: savedNotice ? "已保存" : "保存报告") {
                store.saveReport(report)
                savedNotice = true
                coordinator.showToast("报告已保存在本机")
            }
            .disabled(savedNotice)

            QuietButton(title: "预览并分享摘要") {
                showSharePreview = true
            }
        }
    }

    private func consumeReanalysisRequest() {
        guard coordinator.pendingReanalysis else { return }
        coordinator.pendingReanalysis = false
        beginReanalysis()
    }

    private func beginReanalysis() {
        switch Reanalysis.prepare(coordinator: coordinator, store: store) {
        case .sampleReady:
            coordinator.showToast("示例不发给模型，已换上内置报告")
        case .unavailable:
            showAnalysisMissing = true
        case .confirmSend:
            showReanalysis = true
        }
    }

    private func message(_ id: UUID) -> ChatMessage? {
        report.conversation.messages.first { $0.id == id }
    }

    private func copy(_ text: String, toast: String) {
        UIPasteboard.general.string = text
        coordinator.showToast(toast)
    }
}

struct SharePreviewSheet: View {
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("默认不带聊天原文，只分享这份摘要。")
                        .font(AppFont.body(15))
                        .foregroundStyle(AppPalette.secondaryInk)
                    Text(text)
                        .font(AppFont.body(16.5))
                        .foregroundStyle(AppPalette.ink)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .screenPadding()
                .padding(.vertical, 16)
            }
            .background(AppPalette.canvas.ignoresSafeArea())
            .navigationTitle("分享预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: text) {
                        Text("系统分享")
                    }
                    .accessibilityLabel("用系统分享面板发出摘要")
                }
            }
        }
    }
}

struct ScoreRadar: View {
    let mine: [DimensionScore]
    let theirs: [DimensionScore]

    private var titles: [String] {
        var order: [String] = []
        for item in mine + theirs where !order.contains(item.title) {
            order.append(item.title)
        }
        return order
    }

    var body: some View {
        let axes = titles
        if axes.count >= 3 {
            VStack(alignment: .leading, spacing: 12) {
                Text("双方分数")
                    .font(AppFont.section(20))
                    .foregroundStyle(AppPalette.ink)
                HStack(spacing: 16) {
                    legendSwatch(color: AppPalette.forest, title: "我方")
                    legendSwatch(color: ScoreRadar.otherStroke, title: "对方")
                }
                radar(axes)
                    .frame(maxWidth: .infinity)
                    .frame(height: 320)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(spokenSummary(axes))
                Text("外圈是 5 分。依据不足的维度落在中心。")
                    .font(AppFont.caption(13))
                    .foregroundStyle(AppPalette.secondaryInk)
            }
        }
    }

    private func radar(_ axes: [String]) -> some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2 - 46
            guard radius > 36 else { return }
            drawGrid(in: &context, count: axes.count, center: center, radius: radius)
            drawSeries(
                in: &context,
                scores: theirs,
                axes: axes,
                center: center,
                radius: radius,
                color: ScoreRadar.otherStroke
            )
            drawSeries(
                in: &context,
                scores: mine,
                axes: axes,
                center: center,
                radius: radius,
                color: AppPalette.forest
            )
            for (index, title) in axes.enumerated() {
                let point = vertex(index: index, count: axes.count, center: center, radius: radius + 10)
                context.draw(
                    Text(title)
                        .font(AppFont.caption(12))
                        .foregroundStyle(AppPalette.ink),
                    at: point,
                    anchor: outwardAnchor(index: index, count: axes.count)
                )
            }
        }
    }

    private func drawGrid(in context: inout GraphicsContext, count: Int, center: CGPoint, radius: CGFloat) {
        for ring in 1...5 {
            var path = Path()
            let ringRadius = radius * CGFloat(ring) / 5
            for index in 0..<count {
                let point = vertex(index: index, count: count, center: center, radius: ringRadius)
                if index == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }
            path.closeSubpath()
            let ink = AppPalette.forest.opacity(ring == 5 ? 0.45 : 0.16)
            context.stroke(path, with: .color(ink), lineWidth: ring == 5 ? 1.5 : 1)
        }
        for index in 0..<count {
            var path = Path()
            path.move(to: center)
            path.addLine(to: vertex(index: index, count: count, center: center, radius: radius))
            context.stroke(path, with: .color(AppPalette.forest.opacity(0.16)), lineWidth: 1)
        }
    }

    private func drawSeries(
        in context: inout GraphicsContext,
        scores: [DimensionScore],
        axes: [String],
        center: CGPoint,
        radius: CGFloat,
        color: Color
    ) {
        let points = axes.enumerated().map { index, title in
            vertex(
                index: index,
                count: axes.count,
                center: center,
                radius: radius * CGFloat(plotValue(scores, title: title) / 5)
            )
        }
        guard points.count >= 3 else { return }
        var path = Path()
        path.move(to: points[0])
        for point in points.dropFirst() {
            path.addLine(to: point)
        }
        path.closeSubpath()
        context.fill(path, with: .color(color.opacity(0.28)))
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
        for point in points {
            let dot = Path(ellipseIn: CGRect(x: point.x - 3.5, y: point.y - 3.5, width: 7, height: 7))
            context.fill(dot, with: .color(color))
        }
    }

    private func plotValue(_ scores: [DimensionScore], title: String) -> Double {
        guard let score = scores.first(where: { $0.title == title }) else { return 0 }
        if case .points(let points) = score.value {
            return Double(min(max(points, 0), 5))
        }
        return 0
    }

    private func vertex(index: Int, count: Int, center: CGPoint, radius: CGFloat) -> CGPoint {
        let angle = -Double.pi / 2 + (2 * Double.pi * Double(index) / Double(count))
        return CGPoint(
            x: center.x + CGFloat(cos(angle)) * radius,
            y: center.y + CGFloat(sin(angle)) * radius
        )
    }

    private func outwardAnchor(index: Int, count: Int) -> UnitPoint {
        let angle = -Double.pi / 2 + (2 * Double.pi * Double(index) / Double(count))
        let x = cos(angle)
        let y = sin(angle)
        return UnitPoint(x: (1 - x) / 2, y: (1 - y) / 2)
    }

    private func legendSwatch(color: Color, title: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(color)
                .frame(width: 14, height: 14)
            Text(title)
                .font(AppFont.caption(13))
                .foregroundStyle(AppPalette.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private func spokenSummary(_ axes: [String]) -> String {
        let mineText = axes.map { "\($0) \(spoken($0, in: mine))" }.joined(separator: "，")
        let theirText = axes.map { "\($0) \(spoken($0, in: theirs))" }.joined(separator: "，")
        return "双方分数雷达图。我方 \(mineText)。对方 \(theirText)。"
    }

    private func spoken(_ title: String, in scores: [DimensionScore]) -> String {
        guard let score = scores.first(where: { $0.title == title }) else { return "没有这项" }
        switch score.value {
        case .points(let points):
            return "\(points)分"
        case .insufficient:
            return "依据不足"
        }
    }

    private static let otherStroke = Color(red: 0.55, green: 0.36, blue: 0.46)
}
