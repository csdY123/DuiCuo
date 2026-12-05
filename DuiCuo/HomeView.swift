//
//  HomeView.swift
//  DuiCuo
//

import SwiftUI

struct HomeView: View {
    @Environment(AppStore.self) private var store
    var onOpenRecords: () -> Void = {}
    @Binding var externalFlow: FlowCoordinator?
    @Binding var externalSettings: Bool

    @State private var showSettings = false
    @State private var flow: FlowCoordinator?
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 32

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(alignment: .center, spacing: 12) {
                    Text("吵架判官")
                        .font(AppFont.title(titleSize))
                        .foregroundStyle(AppPalette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(AppPalette.ink)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("设置")
                }

                ScanHeroCard {
                    flow = FlowCoordinator(origin: .scan)
                }

                sampleEntry

                recentSection
            }
            .screenPadding()
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(AppPalette.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: settingsPresented) {
            NavigationStack {
                SettingsView()
            }
        }
        .fullScreenCover(item: presentedFlow) { coordinator in
            FlowContainer(coordinator: coordinator)
                .environment(store)
        }
    }

    private var presentedFlow: Binding<FlowCoordinator?> {
        Binding(
            get: { flow ?? externalFlow },
            set: { newValue in
                flow = newValue
                if newValue == nil {
                    externalFlow = nil
                }
            }
        )
    }

    private var settingsPresented: Binding<Bool> {
        Binding(
            get: { showSettings || externalSettings },
            set: { newValue in
                showSettings = newValue
                if !newValue {
                    externalSettings = false
                }
            }
        )
    }

    private var sampleEntry: some View {
        Button {
            flow = FlowCoordinator(origin: .sample)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "text.bubble")
                    .font(.title3)
                    .foregroundStyle(AppPalette.forest)
                    .frame(width: 28)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text("体验示例")
                        .font(AppFont.body(17))
                        .fontWeight(.semibold)
                        .foregroundStyle(AppPalette.ink)
                    Text(SampleContent.sampleSubtitle)
                        .font(AppFont.body(15))
                        .foregroundStyle(AppPalette.secondaryInk)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(AppPalette.secondaryInk)
            }
            .padding(.vertical, 4)
        }
        .accessibilityLabel("体验示例")
        .accessibilityHint(SampleContent.sampleSubtitle)
    }

    @ViewBuilder
    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("最近复盘")
                .font(AppFont.section(21))
                .foregroundStyle(AppPalette.ink)

            let items = store.recentReports
            if items.isEmpty {
                EmptyNote(text: "还没有保存过的复盘。扫一段聊天，或先走一遍示例。")
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, record in
                        HStack(alignment: .center, spacing: 12) {
                            Button {
                                open(record)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(record.title)
                                        .font(AppFont.body(17))
                                        .foregroundStyle(AppPalette.ink)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text(record.subtitle)
                                        .font(AppFont.caption(13))
                                        .foregroundStyle(AppPalette.secondaryInk)
                                }
                                .padding(.vertical, 12)
                            }
                            .accessibilityLabel("\(record.title)，\(record.subtitle)")
                            Button("重新分析") {
                                open(record, reanalyze: true)
                            }
                            .font(AppFont.caption(13))
                            .foregroundStyle(AppPalette.forest)
                            .accessibilityLabel("重新分析\(record.title)")
                        }
                        if index < items.count - 1 {
                            Hairline()
                        }
                    }
                }
                if store.records.filter({ $0.kind != .draft }).count > 2 {
                    Button("查看全部记录", action: onOpenRecords)
                        .font(AppFont.body(15))
                        .foregroundStyle(AppPalette.forest)
                        .accessibilityLabel("查看全部记录")
                }
            }
        }
    }

    private func open(_ record: SavedRecord, reanalyze: Bool = false) {
        let coordinator: FlowCoordinator
        if let report = record.report {
            coordinator = FlowCoordinator(
                origin: .savedReport,
                conversation: record.conversation,
                report: report,
                recordID: record.id
            )
        } else {
            coordinator = FlowCoordinator(
                origin: .draft,
                conversation: record.conversation,
                recordID: record.id
            )
        }
        coordinator.pendingReanalysis = reanalyze
        flow = coordinator
    }
}

extension FlowCoordinator: Identifiable {
    var id: ObjectIdentifier { ObjectIdentifier(self) }
}

struct ScanHeroCard: View {
    var onStart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScanHeroGraphic()
                .frame(maxWidth: .infinity)
                .frame(height: 148)
                .padding(.horizontal, 18)
                .padding(.top, 18)

            VStack(alignment: .leading, spacing: 10) {
                Text("扫描一段聊天")
                    .font(AppFont.section(22))
                    .foregroundStyle(.white)
                Text("从头滑过对话，再回来看看双方怎么说。")
                    .font(AppFont.body(16))
                    .foregroundStyle(Color.white.opacity(0.86))
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: onStart) {
                    Text("开始扫描")
                        .font(AppFont.body(17))
                        .fontWeight(.semibold)
                        .foregroundStyle(AppPalette.forestFill)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .accessibilityLabel("开始扫描")
                .padding(.top, 6)
            }
            .padding(18)
        }
        .background(AppPalette.forestFill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

struct ScanHeroGraphic: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.white.opacity(0.55), lineWidth: 1.5)
                .frame(width: 168, height: 108)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    bubble(width: 92, isMe: false)
                    Spacer()
                }
                HStack {
                    Spacer()
                    bubble(width: 78, isMe: true)
                }
                HStack {
                    bubble(width: 64, isMe: false)
                    Spacer()
                }
            }
            .frame(width: 150)
        }
        .accessibilityHidden(true)
    }

    private func bubble(width: CGFloat, isMe: Bool) -> some View {
        Capsule()
            .fill(isMe ? Color.white.opacity(0.88) : Color.white.opacity(0.38))
            .frame(width: width, height: 18)
    }
}
