//
//  Services.swift
//  DuiCuo
//

import Foundation

enum ScanService {
    static let broadcastExtensionID = ScanIPC.broadcastExtensionID

    static var availability: ScanAvailability {
        #if targetEnvironment(simulator)
        return .unavailable(
            reason: "模拟器没有系统屏幕共享。请用真机打开屏幕共享，切到微信慢慢滑过对话。"
        )
        #else
        return .available
        #endif
    }
}

enum AnalysisService {
    static var availability: AnalysisAvailability {
        guard AnalysisSettings.endpoint != nil else {
            return .missing(reason: "分析地址不是有效链接。请在设置里填写本机 Ollama 地址。")
        }
        if AnalysisSettings.model.isEmpty {
            return .missing(reason: "还没有填写模型名称。")
        }
        return .configured
    }

    static var isConfigured: Bool {
        if case .configured = availability { return true }
        return false
    }
}
