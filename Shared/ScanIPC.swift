//
//  ScanIPC.swift
//  DuiCuo
//

import Foundation

enum ScanIPC {
    static var appGroupID: String { configured("AppGroupID") }
    static var broadcastExtensionID: String { configured("BroadcastExtensionID") }
    static var startedNotification: String { notification("scan.started") }
    static var updatedNotification: String { notification("scan.updated") }
    static var finishedNotification: String { notification("scan.finished") }
    static var startReadingNotification: String { notification("scan.startReading") }
    static var pauseReadingNotification: String { notification("scan.pauseReading") }
    static var stopRequestNotification: String { notification("scan.stop") }
    static let userStopCode = 1001

    private static func notification(_ suffix: String) -> String {
        "\(configured("NotificationPrefix")).\(suffix)"
    }

    private static func configured(_ key: String) -> String {
        let raw = Bundle.main.object(forInfoDictionaryKey: key) as? String ?? ""
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("$(") else { return "" }
        return trimmed
    }

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
    }

    static var sessionURL: URL? {
        containerURL?.appendingPathComponent("scan-session.json")
    }
}

enum ScanSessionStatus: String, Codable {
    case idle
    case scanning
    case stopped
    case failed
}

struct CapturedMessage: Codable, Hashable, Identifiable {
    var id: UUID
    var speaker: String
    var text: String
    var kind: String
    var quote: String?
    var fingerprint: String?
    var imageFile: String?

    init(
        id: UUID = UUID(),
        speaker: String,
        text: String,
        kind: String = "text",
        quote: String? = nil,
        fingerprint: String? = nil,
        imageFile: String? = nil
    ) {
        self.id = id
        self.speaker = speaker
        self.text = text
        self.kind = kind
        self.quote = quote
        self.fingerprint = fingerprint
        self.imageFile = imageFile
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        speaker = try container.decode(String.self, forKey: .speaker)
        text = try container.decode(String.self, forKey: .text)
        kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? "text"
        quote = try container.decodeIfPresent(String.self, forKey: .quote)
        fingerprint = try container.decodeIfPresent(String.self, forKey: .fingerprint)
        imageFile = try container.decodeIfPresent(String.self, forKey: .imageFile)
    }

    enum CodingKeys: String, CodingKey {
        case id, speaker, text, kind, quote, fingerprint, imageFile
    }
}

struct ScanSessionState: Codable {
    var status: ScanSessionStatus
    var startedAt: Date?
    var finishedAt: Date?
    var failureReason: String?
    var frameCount: Int
    var titleHint: String?
    var messages: [CapturedMessage]
    var isReading: Bool
    var readingStartsAt: Date?

    enum CodingKeys: String, CodingKey {
        case status, startedAt, finishedAt, failureReason, frameCount, titleHint, messages, isReading, readingStartsAt
    }

    init(
        status: ScanSessionStatus,
        startedAt: Date?,
        finishedAt: Date?,
        failureReason: String?,
        frameCount: Int,
        titleHint: String?,
        messages: [CapturedMessage],
        isReading: Bool,
        readingStartsAt: Date?
    ) {
        self.status = status
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.failureReason = failureReason
        self.frameCount = frameCount
        self.titleHint = titleHint
        self.messages = messages
        self.isReading = isReading
        self.readingStartsAt = readingStartsAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try container.decode(ScanSessionStatus.self, forKey: .status)
        startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt)
        finishedAt = try container.decodeIfPresent(Date.self, forKey: .finishedAt)
        failureReason = try container.decodeIfPresent(String.self, forKey: .failureReason)
        frameCount = try container.decodeIfPresent(Int.self, forKey: .frameCount) ?? 0
        titleHint = try container.decodeIfPresent(String.self, forKey: .titleHint)
        messages = try container.decodeIfPresent([CapturedMessage].self, forKey: .messages) ?? []
        isReading = try container.decodeIfPresent(Bool.self, forKey: .isReading) ?? false
        readingStartsAt = try container.decodeIfPresent(Date.self, forKey: .readingStartsAt)
    }

    static var empty: ScanSessionState {
        ScanSessionState(
            status: .idle,
            startedAt: nil,
            finishedAt: nil,
            failureReason: nil,
            frameCount: 0,
            titleHint: nil,
            messages: [],
            isReading: false,
            readingStartsAt: nil
        )
    }
}

enum ScanSessionStore {
    private static let lock = NSLock()

    static func load() -> ScanSessionState {
        lock.lock()
        defer { lock.unlock() }
        guard let url = ScanIPC.sessionURL,
              let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(ScanSessionState.self, from: data) else {
            return .empty
        }
        return state
    }

    static func save(_ state: ScanSessionState) {
        lock.lock()
        defer { lock.unlock() }
        guard let url = ScanIPC.sessionURL else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(state)
            try data.write(to: url, options: .atomic)
        } catch {
            // Extension must keep running even if a write fails.
        }
    }

    static func resetToScanning() {
        MediaStore.clearGroupCaptures()
        var state = ScanSessionState.empty
        state.status = .scanning
        state.startedAt = Date()
        state.isReading = false
        state.readingStartsAt = nil
        save(state)
    }

    static func startReading(after delay: TimeInterval = 1.2) {
        var state = load()
        state.isReading = true
        state.readingStartsAt = Date().addingTimeInterval(delay)
        save(state)
    }

    static func pauseReading() {
        var state = load()
        state.isReading = false
        state.readingStartsAt = nil
        save(state)
    }

    static func shouldRecognize(at date: Date = Date()) -> Bool {
        let state = load()
        guard state.status == .scanning, state.isReading else { return false }
        if let readingStartsAt = state.readingStartsAt, date < readingStartsAt {
            return false
        }
        return true
    }

    static func update(titleHint: String?, newMessages: [CapturedMessage], incrementFrame: Bool) {
        var state = load()
        guard state.isReading else { return }
        if incrementFrame {
            state.frameCount += 1
        }
        if let titleHint, state.titleHint == nil || state.titleHint?.isEmpty == true {
            state.titleHint = titleHint
        }
        state.messages = ChatOCR.merge(existing: state.messages, incoming: newMessages)
        save(state)
    }

    static func markFinished() {
        var state = load()
        if state.status == .scanning {
            state.status = .stopped
        }
        state.finishedAt = Date()
        save(state)
    }

    static func markFailed(_ reason: String) {
        var state = load()
        state.status = .failed
        state.failureReason = reason
        state.finishedAt = Date()
        save(state)
    }
}
