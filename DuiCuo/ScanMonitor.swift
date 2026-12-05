//
//  ScanMonitor.swift
//  DuiCuo
//

import Foundation
import Observation
import UIKit

@Observable
final class ScanMonitor {
    var state = ScanSessionState.empty

    private var startedObserver: DarwinObserver?
    private var updatedObserver: DarwinObserver?
    private var finishedObserver: DarwinObserver?
    private var foregroundObserver: NSObjectProtocol?
    private var isRunning = false

    var recognizedCount: Int { state.messages.count }
    var isReading: Bool { state.isReading }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        reload()
        startedObserver = DarwinObserver(name: ScanIPC.startedNotification) { [weak self] in
            DispatchQueue.main.async { self?.reload() }
        }
        updatedObserver = DarwinObserver(name: ScanIPC.updatedNotification) { [weak self] in
            DispatchQueue.main.async { self?.reload() }
        }
        finishedObserver = DarwinObserver(name: ScanIPC.finishedNotification) { [weak self] in
            DispatchQueue.main.async { self?.reload() }
        }
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reload()
        }
    }

    func stop() {
        isRunning = false
        startedObserver = nil
        updatedObserver = nil
        finishedObserver = nil
        if let foregroundObserver {
            NotificationCenter.default.removeObserver(foregroundObserver)
            self.foregroundObserver = nil
        }
    }

    func reload() {
        state = ScanSessionStore.load()
    }

    func requestStartReading() {
        ScanSessionStore.startReading()
        DarwinNotify.post(ScanIPC.startReadingNotification)
        reload()
    }

    func requestPauseReading() {
        ScanSessionStore.pauseReading()
        DarwinNotify.post(ScanIPC.pauseReadingNotification)
        reload()
    }

    func requestStop() {
        DarwinNotify.post(ScanIPC.stopRequestNotification)
    }

    private func chatMessage(from item: CapturedMessage) -> ChatMessage {
        let speaker = Speaker(rawValue: item.speaker) ?? .other
        switch item.kind {
        case "image":
            return ChatMessage(
                id: item.id,
                speaker: speaker,
                text: item.text.isEmpty ? "[图片]" : item.text,
                isImage: true,
                imageFile: item.imageFile
            )
        case "quote":
            return ChatMessage(
                id: item.id,
                speaker: speaker,
                text: item.text,
                quote: item.quote,
                imageFile: item.imageFile
            )
        default:
            return ChatMessage(
                id: item.id,
                speaker: speaker,
                text: item.text,
                quote: item.quote,
                imageFile: item.imageFile
            )
        }
    }

    func conversation(from state: ScanSessionState) -> Conversation {
        let title = (state.titleHint?.isEmpty == false) ? state.titleHint! : "扫描的对话"
        let messages = ChatOCR.compact(state.messages).map { item in
            chatMessage(from: item)
        }
        return Conversation(title: title, messages: messages)
    }

    func phase(from state: ScanSessionState) -> ScanPhase {
        switch state.status {
        case .idle:
            return .preparing
        case .scanning:
            return state.isReading ? .scanning : .connected
        case .stopped:
            return state.messages.isEmpty ? .noResult : .stopped
        case .failed:
            return .failed(state.failureReason ?? "扫描失败。")
        }
    }
}
