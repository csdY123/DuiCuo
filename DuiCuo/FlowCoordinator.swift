//
//  FlowCoordinator.swift
//  DuiCuo
//

import Foundation
import Observation

enum FlowPage: Hashable {
    case scanSession
    case review
    case report
}

@Observable
final class FlowCoordinator {
    var path: [FlowPage] = []
    var conversation: Conversation
    var report: ReviewReport?
    var scanPhase: ScanPhase = .preparing
    var recognizedCount = 0
    let scanMonitor = ScanMonitor()
    var recordID: UUID?
    var origin: Origin
    var dismissRequested = false
    var toast: String?
    var pendingReanalysis = false

    enum Origin: Hashable {
        case scan
        case sample
        case manual
        case draft
        case savedReport
    }

    init(origin: Origin, conversation: Conversation? = nil, report: ReviewReport? = nil, recordID: UUID? = nil) {
        self.origin = origin
        self.recordID = recordID
        self.report = report
        switch origin {
        case .sample:
            self.conversation = conversation ?? SampleContent.conversation()
        case .manual:
            self.conversation = conversation ?? SampleContent.emptyConversation()
        case .scan, .draft, .savedReport:
            self.conversation = conversation ?? SampleContent.emptyConversation()
        }
    }

    var startsAtPrepare: Bool {
        origin == .scan
    }

    func openReviewFromSample() {
        conversation = SampleContent.conversation()
        report = nil
        if !path.contains(.review) {
            path.append(.review)
        }
    }

    func openReviewFromManual() {
        conversation = SampleContent.emptyConversation()
        report = nil
        if !path.contains(.review) {
            path.append(.review)
        }
    }

    func beginListeningForScan() {
        scanMonitor.start()
        applyScanState(scanMonitor.state)
    }

    func endListeningForScan() {
        scanMonitor.stop()
    }

    func applyScanState(_ state: ScanSessionState) {
        let previous = scanPhase
        recognizedCount = state.messages.count
        if state.status == .scanning || state.status == .stopped, !state.messages.isEmpty {
            conversation = scanMonitor.conversation(from: state)
        }
        let next = scanMonitor.phase(from: state)
        switch next {
        case .connected, .scanning:
            scanPhase = next
            if !path.contains(.scanSession) {
                path.append(.scanSession)
            }
        case .stopped, .noResult, .failed:
            scanPhase = next
            if previous == .preparing, !path.contains(.scanSession) {
                path.append(.scanSession)
            }
        default:
            if scanPhase == .scanning {
                scanPhase = next
            }
        }
    }

    func startReading() {
        scanMonitor.requestStartReading()
        scanPhase = .scanning
    }

    func pauseReading() {
        scanMonitor.requestPauseReading()
        scanPhase = .connected
    }

    func stopScan() {
        scanMonitor.requestStop()
    }

    func cancelScan() {
        scanMonitor.requestStop()
        scanPhase = .cancelled
    }

    func generateReview() -> GenerateOutcome {
        conversation.messages = conversation.messages.filter { !$0.isBlank }
        if conversation.isPristineSample {
            let built = SampleContent.report(for: conversation)
            report = built
            path.append(.report)
            return .openedSampleReport
        }
        if AnalysisService.isConfigured {
            return .needsSendConfirmation
        }
        return .analysisUnavailable
    }

    func dismiss() {
        dismissRequested = true
    }

    func showToast(_ text: String) {
        toast = text
    }

    enum GenerateOutcome {
        case openedSampleReport
        case analysisUnavailable
        case needsSendConfirmation
    }
}
