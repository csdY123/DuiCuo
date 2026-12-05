//
//  Models.swift
//  DuiCuo
//

import Foundation

enum Speaker: String, Codable, CaseIterable, Hashable {
    case me
    case other

    var displayName: String {
        switch self {
        case .me: return "我方"
        case .other: return "对方"
        }
    }

    var opposite: Speaker {
        self == .me ? .other : .me
    }
}

enum RecordKind: String, Codable, Hashable {
    case draft
    case sampleReport
    case report

    var badge: String {
        switch self {
        case .draft: return "草稿"
        case .sampleReport: return "示例报告"
        case .report: return "复盘"
        }
    }
}

struct ChatMessage: Identifiable, Codable, Hashable {
    var id: UUID
    var speaker: Speaker
    var text: String
    var quote: String?
    var isImage: Bool
    var imageFile: String?

    init(
        id: UUID = UUID(),
        speaker: Speaker,
        text: String,
        quote: String? = nil,
        isImage: Bool = false,
        imageFile: String? = nil
    ) {
        self.id = id
        self.speaker = speaker
        self.text = text
        self.quote = quote
        self.isImage = isImage
        self.imageFile = imageFile
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        speaker = try container.decode(Speaker.self, forKey: .speaker)
        text = try container.decode(String.self, forKey: .text)
        quote = try container.decodeIfPresent(String.self, forKey: .quote)
        isImage = try container.decodeIfPresent(Bool.self, forKey: .isImage) ?? false
        imageFile = try container.decodeIfPresent(String.self, forKey: .imageFile)
    }

    enum CodingKeys: String, CodingKey {
        case id, speaker, text, quote, isImage, imageFile
    }

    var isBlank: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (quote ?? "").isEmpty
            && !isImage
            && (imageFile ?? "").isEmpty
    }

    var lineForAnalysis: String {
        var parts: [String] = []
        if let quote, !quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append("引用：\(quote)")
        }
        if imageFile != nil, quote != nil {
            parts.append("引用内容：[图片]")
        }
        let caption = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if quote != nil {
            if !caption.isEmpty, caption != "[图片]" {
                parts.append("回复：\(caption)")
            }
        } else if isImage {
            if caption.isEmpty || caption == "[图片]" {
                parts.append("[图片]")
            } else if caption.contains("[图片]") {
                parts.append(caption)
            } else {
                parts.append("[图片] \(caption)")
            }
        } else if !caption.isEmpty {
            parts.append(caption)
        }
        return parts.joined(separator: "\n")
    }
}

struct Conversation: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var messages: [ChatMessage]
    var isSample: Bool
    var sampleFingerprint: String?

    init(
        id: UUID = UUID(),
        title: String,
        messages: [ChatMessage],
        isSample: Bool = false,
        sampleFingerprint: String? = nil
    ) {
        self.id = id
        self.title = title
        self.messages = messages
        self.isSample = isSample
        self.sampleFingerprint = sampleFingerprint
    }

    var nonEmptyMessages: [ChatMessage] {
        messages.filter { !$0.isBlank }
    }

    var canSubmit: Bool {
        let filled = nonEmptyMessages
        return filled.contains(where: { $0.speaker == .me })
            && filled.contains(where: { $0.speaker == .other })
    }

    var isPristineSample: Bool {
        guard isSample, let fingerprint = sampleFingerprint else { return false }
        return fingerprint == SampleContent.fingerprint(for: messages)
    }

    mutating func swapAllSpeakers() {
        messages = messages.map { message in
            var copy = message
            copy.speaker = message.speaker.opposite
            return copy
        }
    }
}

enum ScoreValue: Codable, Hashable {
    case points(Int)
    case insufficient

    var display: String {
        switch self {
        case .points(let value): return "\(value)"
        case .insufficient: return "依据不足"
        }
    }
}

struct DimensionScore: Identifiable, Codable, Hashable {
    var id: String
    var title: String
    var value: ScoreValue
    var reason: String
}

struct PartyReview: Codable, Hashable {
    var speaker: Speaker
    var dimensions: [DimensionScore]
    var didWell: String
    var couldAdjust: String
}

struct MessageNote: Identifiable, Codable, Hashable {
    var id: UUID
    var messageID: UUID
    var tag: String
    var impact: String
    var rewrite: String
}

struct TurningPoint: Codable, Hashable {
    var beforeMessageID: UUID
    var afterMessageID: UUID
    var explanation: String
}

struct NextTimeAdvice: Codable, Hashable {
    var mine: String
    var theirs: String
    var agreement: String
}

enum ConflictMoveKind: String, Codable, Hashable {
    case criticism
    case contempt
    case defensiveness
    case stonewalling
    case repair

    var title: String {
        switch self {
        case .criticism: return "指责人品"
        case .contempt: return "轻蔑"
        case .defensiveness: return "辩解"
        case .stonewalling: return "关掉"
        case .repair: return "修复"
        }
    }
}

struct ConflictMove: Identifiable, Codable, Hashable {
    var id: UUID
    var messageID: UUID
    var kind: ConflictMoveKind
    var note: String
    var received: Bool?
}

enum CycleRole: String, Codable, Hashable {
    case pursue
    case withdraw

    var title: String {
        self == .pursue ? "追" : "躲"
    }
}

struct CycleTurn: Identifiable, Codable, Hashable {
    var id: UUID
    var messageID: UUID
    var role: CycleRole
}

struct PursuitCycle: Codable, Hashable {
    var summary: String
    var pursuer: Speaker?
    var withdrawer: Speaker?
    var turns: [CycleTurn]
}

struct LineReading: Identifiable, Codable, Hashable {
    var id: UUID
    var messageID: UUID
    var observation: String
    var feeling: String
    var need: String
    var request: String
}

struct ReviewReport: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var createdAt: Date
    var conversation: Conversation
    var isSample: Bool
    var turningPoint: TurningPoint
    var myReview: PartyReview
    var theirReview: PartyReview
    var notes: [MessageNote]
    var nextTime: NextTimeAdvice
    var moves: [ConflictMove]? = nil
    var cycle: PursuitCycle? = nil
    var readings: [LineReading]? = nil

    var messageCount: Int {
        conversation.nonEmptyMessages.count
    }

    var shareSummary: String {
        """
        \(title)
        \(isSample ? "示例报告" : "复盘报告") · \(formattedDate)

        争执从这里升级
        \(turningPoint.explanation)

        \(cycle.map { "谁在追，谁在躲\n\($0.summary)\n\n" } ?? "")下次可以这样说
        我方：\(nextTime.mine)
        对方：\(nextTime.theirs)
        约定：\(nextTime.agreement)
        """
    }

    var formattedDate: String {
        ReviewReport.dateFormatter.string(from: createdAt)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日"
        return formatter
    }()
}

struct SavedRecord: Identifiable, Codable, Hashable {
    var id: UUID
    var kind: RecordKind
    var title: String
    var updatedAt: Date
    var conversation: Conversation
    var report: ReviewReport?

    var subtitle: String {
        let date = SavedRecord.dateFormatter.string(from: updatedAt)
        switch kind {
        case .draft:
            return "\(date) · 草稿 · \(conversation.nonEmptyMessages.count) 条"
        case .sampleReport:
            return "\(date) · 示例报告"
        case .report:
            return "\(date) · \(conversation.nonEmptyMessages.count) 条消息"
        }
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return formatter
    }()
}

enum ScanPhase: Equatable {
    case preparing
    case connected
    case scanning
    case stopped
    case cancelled
    case noResult
    case failed(String)
}

enum ScanAvailability: Equatable {
    case available
    case unavailable(reason: String)
}

enum AnalysisAvailability: Equatable {
    case configured
    case missing(reason: String)
}
