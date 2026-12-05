//
//  BroadcastPicker.swift
//  DuiCuo
//

import ReplayKit
import SwiftUI
import UIKit

struct BroadcastPicker: UIViewRepresentable {
    var preferredExtension: String = ScanService.broadcastExtensionID

    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        picker.preferredExtension = preferredExtension
        picker.showsMicrophoneButton = false
        picker.backgroundColor = .clear
        hideDefaultButton(in: picker)
        picker.accessibilityLabel = "打开屏幕共享"
        picker.accessibilityHint = "系统会询问是否把屏幕共享给吵架判官。开始后请切到微信。"
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {
        uiView.preferredExtension = preferredExtension
        hideDefaultButton(in: uiView)
    }

    private func hideDefaultButton(in picker: RPSystemBroadcastPickerView) {
        picker.subviews.forEach { view in
            view.backgroundColor = .clear
            if let button = view as? UIButton {
                button.setImage(nil, for: .normal)
                button.setTitle(nil, for: .normal)
                button.tintColor = .clear
                button.backgroundColor = .clear
            }
        }
    }
}
