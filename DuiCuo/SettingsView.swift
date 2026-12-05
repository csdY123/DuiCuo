//
//  SettingsView.swift
//  DuiCuo
//

import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false
    @AppStorage("ollama.baseURL") private var baseURL = ""
    @AppStorage("ollama.model") private var model = AnalysisSettings.defaultModel
    @AppStorage("ollama.token") private var token = ""
    @State private var probeText = "还没有检测。"
    @State private var isProbing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                service
                Hairline()
                privacy
                Hairline()
                data
                Hairline()
                version
            }
            .screenPadding()
            .padding(.vertical, 20)
        }
        .background(AppPalette.canvas.ignoresSafeArea())
        .onAppear {
            if baseURL.trimmingCharacters(in: .whitespacesAndNewlines) == "http://127.0.0.1:11434" {
                baseURL = ""
            }
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("完成") { dismiss() }
                    .accessibilityLabel("关闭设置")
            }
        }
        .confirmationDialog("清除本机全部记录？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清除全部", role: .destructive) {
                store.clearAll()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("草稿和已保存的报告都会从这台设备删掉。示例内容仍可从首页重新体验。")
        }
    }

    private var service: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("本机分析")
                .font(AppFont.section(20))
                .foregroundStyle(AppPalette.ink)
            Text("地址留空时，分析发到 https://api.csdapp.cn。密钥留空时，使用本机配置里的访问密钥。要改连别的服务，再填写这两项。")
                .font(AppFont.body(16))
                .foregroundStyle(AppPalette.ink)
                .fixedSize(horizontal: false, vertical: true)
            TextField("分析地址", text: $baseURL, prompt: Text(AnalysisSettings.defaultBaseURL))
                .font(AppFont.body(16))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("分析地址")
            TextField("访问密钥", text: $token, prompt: Text("本机配置"))
                .font(AppFont.body(16))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("访问密钥")
            TextField("模型名称", text: $model)
                .font(AppFont.body(16))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("模型名称")
            QuietButton(title: isProbing ? "正在检测" : "检测连接") {
                guard !isProbing else { return }
                Task { await probe() }
            }
            .disabled(isProbing)
            Text(probeText)
                .font(AppFont.caption(13))
                .foregroundStyle(AppPalette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func probe() async {
        isProbing = true
        defer { isProbing = false }
        do {
            let result = try await OllamaClient.probe()
            let names = result.models.isEmpty ? "没有列出模型" : result.models.joined(separator: "、")
            probeText = "已连通，Ollama \(result.version)。可用模型：\(names)"
        } catch {
            probeText = error.localizedDescription
        }
    }

    private var privacy: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("隐私与数据")
                .font(AppFont.section(20))
                .foregroundStyle(AppPalette.ink)
            Text("核对过的对话、草稿和报告都只写在这台 iPhone 上，存放在应用自己的文件里。卸载应用后，这些内容会一起消失。")
                .font(AppFont.body(16))
                .foregroundStyle(AppPalette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("扫描时，系统会把整屏画面交给本应用的录屏扩展。扩展只在这台设备和同一台 iPhone 的主应用之间传递识别结果，不会上传。核对前会留下识别出的文字，以及裁下来的聊天图片。")
                .font(AppFont.body(16))
                .foregroundStyle(AppPalette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("生成复盘前会先展示即将送出的原文，需要你点「发送并分析」才会发给上面的地址。送出的是文字，图片文件不会上传。未改过的示例对话不会发给模型。分享出去的默认是报告摘要，不含聊天原文。")
                .font(AppFont.body(16))
                .foregroundStyle(AppPalette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var data: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("本机记录")
                .font(AppFont.section(20))
                .foregroundStyle(AppPalette.ink)
            Text("现在有 \(store.records.count) 条草稿或报告。")
                .font(AppFont.body(16))
                .foregroundStyle(AppPalette.secondaryInk)
            Button("清除本机记录") {
                confirmClear = true
            }
            .font(AppFont.body(16))
            .foregroundStyle(store.records.isEmpty ? AppPalette.secondaryInk : Color.red)
            .disabled(store.records.isEmpty)
            .accessibilityLabel("清除本机记录")
        }
    }

    private var version: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("版本")
                .font(AppFont.section(20))
                .foregroundStyle(AppPalette.ink)
            Text(versionText)
                .font(AppFont.body(16))
                .foregroundStyle(AppPalette.secondaryInk)
        }
        .accessibilityElement(children: .combine)
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "吵架判官 \(short)（\(build)）"
    }
}
