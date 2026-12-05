//
//  RecordsView.swift
//  DuiCuo
//

import SwiftUI

struct RecordsView: View {
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @State private var pendingDelete: SavedRecord?
    @State private var flow: FlowCoordinator?

    var body: some View {
        Group {
            let items = store.records(matching: query)
            if items.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(items) { record in
                        Button {
                            open(record)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(record.title)
                                        .font(AppFont.body(17))
                                        .foregroundStyle(AppPalette.ink)
                                    Spacer()
                                    Text(record.kind.badge)
                                        .font(AppFont.caption(12))
                                        .foregroundStyle(AppPalette.forest)
                                }
                                Text(record.subtitle)
                                    .font(AppFont.caption(13))
                                    .foregroundStyle(AppPalette.secondaryInk)
                            }
                            .padding(.vertical, 4)
                        }
                        .accessibilityLabel("\(record.title)，\(record.kind.badge)，\(record.subtitle)")
                        .swipeActions {
                            Button("删除", role: .destructive) {
                                pendingDelete = record
                            }
                            .accessibilityLabel("删除\(record.title)")
                        }
                        .swipeActions(edge: .leading) {
                            Button("重新分析") {
                                open(record, reanalyze: true)
                            }
                            .accessibilityLabel("重新分析\(record.title)")
                        }
                        .listRowBackground(AppPalette.canvas)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .background(AppPalette.canvas.ignoresSafeArea())
        .navigationTitle("记录")
        .searchable(text: $query, prompt: "标题或日期")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("手动录入") {
                    flow = FlowCoordinator(origin: .manual)
                }
                .accessibilityLabel("手动录入一段对话")
            }
        }
        .confirmationDialog(
            "删除这条记录？",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let pendingDelete {
                    store.delete(pendingDelete)
                }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) {
                pendingDelete = nil
            }
        } message: {
            Text("删除后，退出再打开也不会回来。")
        }
        .fullScreenCover(item: $flow) { coordinator in
            FlowContainer(coordinator: coordinator)
                .environment(store)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            if query.isEmpty {
                EmptyNote(text: "还没有草稿或报告。首页可以走示例，也可以在这里手动录入。")
            } else {
                EmptyNote(text: "没有找到“\(query)”。")
            }
            Spacer()
        }
        .screenPadding()
        .padding(.top, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func open(_ record: SavedRecord, reanalyze: Bool = false) {
        let coordinator: FlowCoordinator
        switch record.kind {
        case .draft:
            coordinator = FlowCoordinator(
                origin: .draft,
                conversation: record.conversation,
                recordID: record.id
            )
        case .sampleReport, .report:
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
        }
        coordinator.pendingReanalysis = reanalyze
        flow = coordinator
    }
}

