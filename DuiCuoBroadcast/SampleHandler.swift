//
//  SampleHandler.swift
//  DuiCuoBroadcast
//

import Foundation
import CoreMedia
import QuartzCore
import ReplayKit

final class SampleHandler: RPBroadcastSampleHandler {
    private let workQueue = DispatchQueue(label: "\(Bundle.main.bundleIdentifier ?? "DuiCuo").ocr")
    private let gate = NSLock()
    private var busy = false
    private var latest: (buffer: CMSampleBuffer, hash: UInt64)?
    private var readingCached = false
    private var readingCheckedAt: CFTimeInterval = 0
    private var stopObserver: DarwinObserver?

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        ChatOCR.resetSettle()
        ScanSessionStore.resetToScanning()
        DarwinNotify.post(ScanIPC.startedNotification)
        stopObserver = DarwinObserver(name: ScanIPC.stopRequestNotification) { [weak self] in
            self?.stopFromApp()
        }
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let now = CACurrentMediaTime()
        guard readingEnabled(at: now) else { return }
        guard let hash = ChatOCR.shouldRead(pixelBuffer: pixelBuffer, now: now) else { return }

        gate.lock()
        latest = (sampleBuffer, hash)
        let start = !busy
        if start { busy = true }
        gate.unlock()
        guard start else { return }

        workQueue.async { [weak self] in
            self?.drain()
        }
    }

    private func drain() {
        while true {
            gate.lock()
            let pending = latest
            latest = nil
            gate.unlock()
            if let pending {
                recognize(pending.buffer, hash: pending.hash)
            }
            gate.lock()
            let more = latest != nil
            if !more { busy = false }
            gate.unlock()
            if !more { return }
        }
    }

    private func recognize(_ sampleBuffer: CMSampleBuffer, hash: UInt64) {
        defer { ChatOCR.markRead(hash) }
        guard ScanSessionStore.shouldRecognize() else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let result = ChatOCR.recognize(pixelBuffer: pixelBuffer)
        guard !result.messages.isEmpty || result.title != nil else { return }
        ScanSessionStore.update(
            titleHint: result.title,
            newMessages: result.messages,
            incrementFrame: true
        )
        DarwinNotify.post(ScanIPC.updatedNotification)
    }

    private func readingEnabled(at now: CFTimeInterval) -> Bool {
        if now - readingCheckedAt < 0.25 { return readingCached }
        readingCheckedAt = now
        readingCached = ScanSessionStore.shouldRecognize()
        return readingCached
    }

    override func broadcastPaused() {}

    override func broadcastResumed() {}

    override func broadcastFinished() {
        stopObserver = nil
        ScanSessionStore.markFinished()
        DarwinNotify.post(ScanIPC.finishedNotification)
    }

    private func stopFromApp() {
        let error = NSError(
            domain: Bundle.main.bundleIdentifier ?? "DuiCuo",
            code: ScanIPC.userStopCode,
            userInfo: [NSLocalizedDescriptionKey: "Stopped from DuiCuo"]
        )
        finishBroadcastWithError(error)
    }
}
