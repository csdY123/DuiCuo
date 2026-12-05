//
//  ScanViews.swift
//  DuiCuo
//

import SwiftUI

struct FlowContainer: View {
    @Bindable var coordinator: FlowCoordinator
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack(path: $coordinator.path) {
            root
                .navigationDestination(for: FlowPage.self) { page in
                    switch page {
                    case .scanSession:
                        ScanSessionView(coordinator: coordinator)
                    case .review:
                        ReviewView(coordinator: coordinator)
                    case .report:
                        if let report = coordinator.report {
                            ReportView(coordinator: coordinator, report: report)
                        } else {
                            ReviewView(coordinator: coordinator)
                        }
                    }
                }
        }
        .tint(AppPalette.forest)
        .onChange(of: coordinator.dismissRequested) { _, requested in
            if requested { dismiss() }
        }
    }

    @ViewBuilder
    private var root: some View {
        if coordinator.origin == .savedReport, let report = coordinator.report {
            ReportView(coordinator: coordinator, report: report)
        } else if coordinator.startsAtPrepare {
            ScanPrepareView(coordinator: coordinator)
        } else {
            ReviewView(coordinator: coordinator)
        }
    }
}

struct ScanPrepareView: View {
    @Bindable var coordinator: FlowCoordinator

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("开始前看一眼")
                    .font(AppFont.section(22))
                    .foregroundStyle(AppPalette.ink)

                VStack(alignment: .leading, spacing: 18) {
                    step(number: "1", title: "打开系统屏幕共享", detail: "先让系统接上画面。接上之后还不会读字，要等你点「开始识别」。")
                    Hairline()
                    step(number: "2", title: "滑一屏，停大约一秒", detail: "画面还在动的时候不会读。停稳后才识别这一屏的字和图片。再滑下一屏，再停一秒。")
                    Hairline()
                    step(number: "3", title: "停下来，再回来核对", detail: "核对文字和说话人。认错的引用可以改掉，漏掉的图可以在核对页标出来。")
                }

                notice("屏幕通知、弹窗、其他聊天预览都可能被捕捉到。只扫你们打算复盘的那一段。")

                switch ScanService.availability {
                case .available:
                    VStack(alignment: .leading, spacing: 12) {
                        ZStack {
                            ForestButton(title: "打开屏幕共享") {}
                            BroadcastPicker()
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                                .accessibilityLabel("打开屏幕共享")
                        }
                        Text("在系统列表里选「吵架判官」，不要打开麦克风。接上画面后，还要再点一次「开始识别」才会读字。")
                            .font(AppFont.caption(13))
                            .foregroundStyle(AppPalette.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                        QuietButton(title: "体验示例") {
                            coordinator.openReviewFromSample()
                        }
                        QuietButton(title: "手动录入") {
                            coordinator.openReviewFromManual()
                        }
                    }
                    .padding(.top, 4)
                case .unavailable(let reason):
                    VStack(alignment: .leading, spacing: 14) {
                        Text("现在还不能扫描")
                            .font(AppFont.body(17))
                            .fontWeight(.semibold)
                            .foregroundStyle(AppPalette.ink)
                        Text(reason)
                            .font(AppFont.body(16))
                            .foregroundStyle(AppPalette.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                        ForestButton(title: "体验示例") {
                            coordinator.openReviewFromSample()
                        }
                        QuietButton(title: "手动录入") {
                            coordinator.openReviewFromManual()
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .screenPadding()
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .background(AppPalette.canvas.ignoresSafeArea())
        .navigationTitle("扫描聊天")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("关闭") { coordinator.dismiss() }
                    .accessibilityLabel("关闭扫描")
            }
        }
        .onAppear { coordinator.beginListeningForScan() }
        .onChange(of: coordinator.scanMonitor.state.status) { _, _ in
            coordinator.applyScanState(coordinator.scanMonitor.state)
        }
        .onChange(of: coordinator.scanMonitor.recognizedCount) { _, _ in
            coordinator.applyScanState(coordinator.scanMonitor.state)
        }
        .onChange(of: coordinator.scanMonitor.isReading) { _, _ in
            coordinator.applyScanState(coordinator.scanMonitor.state)
        }
    }

    private func step(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(AppFont.body(15))
                .fontWeight(.semibold)
                .foregroundStyle(AppPalette.forest)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(AppFont.body(17))
                    .foregroundStyle(AppPalette.ink)
                Text(detail)
                    .font(AppFont.body(15))
                    .foregroundStyle(AppPalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func notice(_ text: String) -> some View {
        Text(text)
            .font(AppFont.body(15))
            .foregroundStyle(AppPalette.ink)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppPalette.apricot, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct ScanSessionView: View {
    @Bindable var coordinator: FlowCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            statusBlock
            Spacer()
            controls
        }
        .screenPadding()
        .padding(.top, 16)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppPalette.canvas.ignoresSafeArea())
        .navigationTitle("扫描")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") {
                    coordinator.cancelScan()
                }
                .accessibilityLabel("取消扫描")
            }
        }
        .onAppear { coordinator.beginListeningForScan() }
        .onChange(of: coordinator.scanMonitor.state.status) { _, _ in
            coordinator.applyScanState(coordinator.scanMonitor.state)
        }
        .onChange(of: coordinator.scanMonitor.recognizedCount) { _, _ in
            coordinator.applyScanState(coordinator.scanMonitor.state)
        }
        .onChange(of: coordinator.scanMonitor.isReading) { _, _ in
            coordinator.applyScanState(coordinator.scanMonitor.state)
        }
    }

    @ViewBuilder
    private var statusBlock: some View {
        switch coordinator.scanPhase {
        case .preparing:
            labeledStatus(title: "准备中", detail: "等待系统确认屏幕共享。确认之前不会开始捕捉。")
        case .connected:
            labeledStatus(
                title: "画面已接上",
                detail: "现在还没有读任何文字。请先打开微信，滑到要复盘的那段开头，再回到这里点「开始识别」。"
            )
        case .scanning:
            labeledStatus(
                title: "正在识别",
                detail: "每屏停大约一秒再滑。已识别 \(coordinator.recognizedCount) 条。"
            )
        case .stopped:
            labeledStatus(
                title: "已停止",
                detail: "捕捉已经停下，识别到 \(coordinator.recognizedCount) 条。现在可以去核对。"
            )
        case .cancelled:
            labeledStatus(title: "已取消", detail: "这次扫描没有保存。可以重新开始，或改用示例和手动录入。")
        case .noResult:
            labeledStatus(title: "没有识别到对话", detail: "画面里可能没有聊天气泡，或文字没能识别。可以再扫一次，或手动录入。")
        case .failed(let message):
            labeledStatus(title: "扫描失败", detail: message)
        }
    }

    private func labeledStatus(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(AppFont.section(22))
                .foregroundStyle(AppPalette.ink)
            Text(detail)
                .font(AppFont.body(16))
                .foregroundStyle(AppPalette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var controls: some View {
        switch coordinator.scanPhase {
        case .preparing:
            Text("系统还没有确认开始，因此没有识别条数。")
                .font(AppFont.caption(13))
                .foregroundStyle(AppPalette.secondaryInk)
        case .connected:
            ForestButton(title: "开始识别") {
                coordinator.startReading()
            }
            Text("点了之后请马上切到微信。前一秒不读字，方便你切过去。")
                .font(AppFont.caption(13))
                .foregroundStyle(AppPalette.secondaryInk)
            QuietButton(title: "结束共享") {
                coordinator.stopScan()
            }
        case .scanning:
            ForestButton(title: "停止识别") {
                coordinator.pauseReading()
            }
            Text("一直滑不停留，这一段不会被读到。停稳约一秒再滑下一屏。")
                .font(AppFont.caption(13))
                .foregroundStyle(AppPalette.secondaryInk)
            QuietButton(title: "结束共享") {
                coordinator.stopScan()
            }
        case .stopped:
            ForestButton(title: "去核对") { coordinator.path.append(.review) }
        case .cancelled, .noResult, .failed:
            ForestButton(title: "体验示例") { coordinator.openReviewFromSample() }
            QuietButton(title: "手动录入") { coordinator.openReviewFromManual() }
        }
    }
}
