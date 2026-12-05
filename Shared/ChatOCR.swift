//
//  ChatOCR.swift
//  DuiCuo
//

import CoreGraphics
import CoreVideo
import Foundation
import Vision

enum ChatOCR {
    private static let chrome: Set<String> = [
        "微信", "WeChat", "视频通话", "语音通话", "发送", "按住 说话", "按住说话",
        "相册", "拍摄", "已读", "送达", "正在输入", "对方正在输入", "关闭"
    ]

    /// Extra wait after the frame hash has already stopped changing. Motion itself resets the timer.
    private static let settleDelay: CFTimeInterval = 0.12
    private static let settleLock = NSLock()
    private static var hasPreviousHash = false
    private static var previousHash: UInt64 = 0
    private static var settledAt: CFTimeInterval = 0
    private static var hasReadHash = false
    private static var lastReadHash: UInt64 = 0
    private static var pendingHash: UInt64 = 0
    private static var readInFlight = false

    static func resetSettle() {
        settleLock.lock()
        hasPreviousHash = false
        previousHash = 0
        settledAt = 0
        hasReadHash = false
        lastReadHash = 0
        pendingHash = 0
        readInFlight = false
        settleLock.unlock()
    }

    /// Vision only runs after the screen has stayed still. Scrolling frames are blurred and produce junk.
    /// Returns the frame hash when this settled screen still needs a read.
    static func shouldRead(pixelBuffer: CVPixelBuffer, now: CFTimeInterval) -> UInt64? {
        let hash = coarseHash(pixelBuffer)
        settleLock.lock()
        defer { settleLock.unlock() }
        let moved = !hasPreviousHash || (hash ^ previousHash).nonzeroBitCount > 16
        previousHash = hash
        hasPreviousHash = true
        if moved {
            settledAt = now
            return nil
        }
        guard now - settledAt >= settleDelay else { return nil }
        if hasReadHash, (hash ^ lastReadHash).nonzeroBitCount <= 6 { return nil }
        if readInFlight, (hash ^ pendingHash).nonzeroBitCount <= 6 { return nil }
        pendingHash = hash
        readInFlight = true
        return hash
    }

    static func markRead(_ hash: UInt64) {
        settleLock.lock()
        lastReadHash = hash
        hasReadHash = true
        if (hash ^ pendingHash).nonzeroBitCount <= 6 {
            readInFlight = false
        }
        settleLock.unlock()
    }

    static func recognize(pixelBuffer: CVPixelBuffer) -> (title: String?, messages: [CapturedMessage]) {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.011
        if #available(iOS 16.0, *) {
            request.revision = VNRecognizeTextRequestRevision3
        }

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return (nil, [])
        }

        let boxes = (request.results ?? []).compactMap { observation -> TextBox? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let box = observation.boundingBox
            let rect = CGRect(
                x: box.minX,
                y: 1 - box.maxY,
                width: box.width,
                height: box.height
            )
            return TextBox(text: text, rect: rect, confidence: candidate.confidence)
        }

        let title = extractTitle(from: boxes)
        let media = MediaProbe.detect(in: pixelBuffer, texts: boxes)
        let readable = boxes.filter { box in
            if quoteLead(box.text) != nil { return true }
            return !media.contains { block in
                block.swallowsText
                    && block.rect.contains(CGPoint(x: box.rect.midX, y: box.rect.midY))
            }
        }
        let textItems = clusterMessages(from: readable, buffer: pixelBuffer)
        return (title, assemble(text: textItems, media: media))
    }

    static func merge(existing: [CapturedMessage], incoming: [CapturedMessage]) -> [CapturedMessage] {
        let incoming = collapseAdjacent(incoming)
        guard !existing.isEmpty else { return compact(incoming) }
        if let joined = stitch(existing, incoming) {
            return compact(joined)
        }
        return compact(existing + incoming)
    }

    /// Repeated one-word replies are real messages. A sentence seen again on the next
    /// screen is the same line, and a wrapped tail that starts with 的 belongs to the line above.
    static func compact(_ messages: [CapturedMessage]) -> [CapturedMessage] {
        foldQuoteReplies(
            collapseRepeatedBlocks(
                prune(joinContinuations(collapseAdjacent(messages)))
            )
        )
    }

    private struct TextBox {
        var text: String
        var rect: CGRect
        var confidence: Float
    }

    private struct Line {
        var text: String
        var rect: CGRect
    }

    private struct Cluster {
        var lines: [Line]
        var rect: CGRect
        var speaker: String
        var tone: BubbleTone
    }

    private enum BubbleTone {
        case me
        case other
        case unknown
    }

    private struct LocatedMessage {
        var y: CGFloat
        var rect: CGRect
        var message: CapturedMessage
    }

    private static func extractTitle(from boxes: [TextBox]) -> String? {
        let candidates = boxes.filter { box in
            box.rect.maxY < 0.14
                && box.rect.midX > 0.28
                && box.rect.midX < 0.72
                && box.text.count >= 2
                && box.text.count <= 16
                && !isChrome(box.text)
        }
        return candidates.sorted { $0.rect.midY < $1.rect.midY }.first?.text
    }

    private static func clusterMessages(from boxes: [TextBox], buffer: CVPixelBuffer) -> [LocatedMessage] {
        let usable = boxes
            .filter { box in
                let center = box.rect.midY
                return center > 0.105
                    && center < 0.915
                    && !isChrome(box.text)
                    && box.confidence >= 0.28
            }
            .sorted { lhs, rhs in
                if abs(lhs.rect.minY - rhs.rect.minY) > 0.01 {
                    return lhs.rect.minY < rhs.rect.minY
                }
                return lhs.rect.minX < rhs.rect.minX
            }

        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }

        var clusters: [Cluster] = []
        for box in usable {
            let tone = bubbleTone(around: box.rect, in: buffer)
            let lineSpeaker = speaker(tone: tone, rect: box.rect)
            if var last = clusters.last,
               !tonesConflict(last.tone, tone),
               !geometryConflict(last, tone: tone, lineSpeaker: lineSpeaker),
               sameBubble(last.rect, box.rect, lineSpeaker: lineSpeaker) {
                last.lines.append(Line(text: box.text, rect: box.rect))
                last.rect = last.rect.union(box.rect)
                if last.tone == .unknown, tone != .unknown {
                    last.tone = tone
                    last.speaker = lineSpeaker
                }
                clusters[clusters.count - 1] = last
                continue
            }
            clusters.append(
                Cluster(
                    lines: [Line(text: box.text, rect: box.rect)],
                    rect: box.rect,
                    speaker: lineSpeaker,
                    tone: tone
                )
            )
        }

        return clusters.compactMap { cluster -> LocatedMessage? in
            let trimmed = cluster.lines.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
            guard isKeptLine(trimmed) else { return nil }
            let probed = bubbleTone(around: cluster.rect, in: buffer)
            let owner = speaker(tone: probed == .unknown ? cluster.tone : probed, rect: cluster.rect)
            let message = message(from: cluster, speaker: owner, fallback: trimmed)
            return LocatedMessage(y: cluster.rect.midY, rect: cluster.rect, message: message)
        }
    }

    private static func tonesConflict(_ existing: BubbleTone, _ incoming: BubbleTone) -> Bool {
        existing != .unknown && incoming != .unknown && existing != incoming
    }

    /// Two undecided lines on opposite sides are different people.
    private static func geometryConflict(_ cluster: Cluster, tone: BubbleTone, lineSpeaker: String) -> Bool {
        cluster.tone == .unknown && tone == .unknown && cluster.speaker != lineSpeaker
    }

    /// A quote is only the WeChat pattern: a visibly smaller first line that starts with a short name and a colon.
    /// Ordinary sentences that contain a colon stay as normal text.
    private static func message(from cluster: Cluster, speaker: String, fallback: String) -> CapturedMessage {
        guard cluster.lines.count >= 2,
              let lead = quoteLead(cluster.lines[0].text),
              let replyHeight = cluster.lines.dropFirst().map(\.rect.height).max(),
              cluster.lines[0].rect.height + 0.004 < replyHeight else {
            return CapturedMessage(speaker: speaker, text: fallback)
        }
        let reply = cluster.lines.dropFirst().map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        return CapturedMessage(
            speaker: speaker,
            text: reply.isEmpty ? lead.excerpt : reply,
            kind: "quote",
            quote: quotedText(lead)
        )
    }

    /// WeChat draws the quoted line above the reply inside one bubble. OCR often splits them.
    private static func assemble(text: [LocatedMessage], media: [MediaBlock]) -> [CapturedMessage] {
        var located: [LocatedMessage] = []
        var usedImages = Set<Int>()
        var index = 0
        while index < text.count {
            let item = text[index]
            if index + 2 < text.count,
               quoteLead(text[index + 1].message.text) != nil,
               pairedQuote(text[index + 1], text[index + 2]) != nil {
                located.append(item)
                index += 1
                continue
            }
            if item.message.kind != "quote",
               index + 1 < text.count,
               let paired = pairedQuote(item, text[index + 1]) {
                var message = paired.message
                if let imageIndex = media.firstIndex(where: { besideQuote($0, text: paired.quoteRect) }) {
                    usedImages.insert(imageIndex)
                    message.imageFile = media[imageIndex].imageFile
                    message.fingerprint = media[imageIndex].fingerprint
                }
                located.append(
                    LocatedMessage(
                        y: item.y,
                        rect: item.rect.union(text[index + 1].rect),
                        message: message
                    )
                )
                index += 2
                continue
            }
            if let label = quoteLabelOnly(item.message.text),
               let imageIndex = media.firstIndex(where: { besideQuote($0, text: item.rect) }) {
                usedImages.insert(imageIndex)
                let block = media[imageIndex]
                located.append(
                    LocatedMessage(
                        y: item.y,
                        rect: item.rect.union(block.rect),
                        message: CapturedMessage(
                            speaker: item.message.speaker,
                            text: "",
                            kind: "quote",
                            quote: label + "：[图片]",
                            fingerprint: block.fingerprint,
                            imageFile: block.imageFile
                        )
                    )
                )
                index += 1
                continue
            }
            located.append(item)
            index += 1
        }

        for (imageIndex, block) in media.enumerated() where !usedImages.contains(imageIndex) {
            located.append(
                LocatedMessage(
                    y: block.rect.midY,
                    rect: block.rect,
                    message: CapturedMessage(
                        speaker: block.speaker,
                        text: "[图片]",
                        kind: "image",
                        fingerprint: block.fingerprint,
                        imageFile: block.imageFile
                    )
                )
            )
        }
        return located.sorted { $0.y < $1.y }.map(\.message)
    }

    private struct QuotePair {
        var message: CapturedMessage
        var quoteRect: CGRect
    }

    /// The quoted line may sit above or below the reply. The reply bubble owns the speaker,
    /// because a quote card is often white even inside a green message.
    private static func pairedQuote(_ first: LocatedMessage, _ second: LocatedMessage) -> QuotePair? {
        let gap = verticalGap(first.rect, second.rect)
        guard gap < 0.06 else { return nil }
        guard overlapsHorizontally(first.rect, second.rect) else { return nil }
        let lead: QuoteLead
        let reply: LocatedMessage
        let quoted: LocatedMessage
        if let found = quoteLead(first.message.text), second.message.kind != "quote" {
            lead = found
            quoted = first
            reply = second
        } else if let found = quoteLead(second.message.text), first.message.kind != "quote" {
            lead = found
            quoted = second
            reply = first
        } else {
            return nil
        }
        guard !reply.message.text.isEmpty else { return nil }
        return QuotePair(
            message: CapturedMessage(
                speaker: reply.message.speaker,
                text: reply.message.text,
                kind: "quote",
                quote: quotedText(lead)
            ),
            quoteRect: quoted.rect
        )
    }

    private static func verticalGap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        if a.maxY <= b.minY { return b.minY - a.maxY }
        if b.maxY <= a.minY { return a.minY - b.maxY }
        return 0
    }

    private static func foldQuoteReplies(_ messages: [CapturedMessage]) -> [CapturedMessage] {
        var folded: [CapturedMessage] = []
        var index = 0
        while index < messages.count {
            let item = messages[index]
            if item.kind == "text",
               let lead = quoteLead(item.text),
               index + 1 < messages.count,
               messages[index + 1].kind == "text",
               messages[index + 1].speaker == item.speaker {
                folded.append(
                    CapturedMessage(
                        speaker: item.speaker,
                        text: messages[index + 1].text,
                        kind: "quote",
                        quote: quotedText(lead),
                        imageFile: item.imageFile ?? messages[index + 1].imageFile
                    )
                )
                index += 2
                continue
            }
            folded.append(item)
            index += 1
        }
        return folded.filter { item in
            guard item.kind == "text" else { return true }
            let key = normalize(item.text)
            guard key.count >= 2 else { return true }
            let duplicatedQuoteLine = folded.contains { other in
                other.kind == "quote"
                    && other.speaker == item.speaker
                    && normalize(other.quote ?? "") == key
            }
            return !duplicatedQuoteLine
        }
    }

    private static func quotedText(_ lead: QuoteLead) -> String {
        lead.excerpt.isEmpty ? "\(lead.name)：" : "\(lead.name)：\(lead.excerpt)"
    }

    private static func overlapsHorizontally(_ a: CGRect, _ b: CGRect) -> Bool {
        let overlap = min(a.maxX, b.maxX) - max(a.minX, b.minX)
        let shorter = min(a.width, b.width)
        return shorter > 0 && overlap / shorter > 0.35
    }

    private struct QuoteLead {
        var name: String
        var excerpt: String
    }

    private static func quoteLead(_ text: String) -> QuoteLead? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let colon = trimmed.firstIndex(where: { $0 == "：" || $0 == ":" }) else { return nil }
        let name = String(trimmed[..<colon]).trimmingCharacters(in: .whitespacesAndNewlines)
        let excerpt = String(trimmed[trimmed.index(after: colon)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count >= 1, name.count <= 12, !isChrome(name) else { return nil }
        guard !name.contains(where: { $0.isNumber }) else { return nil }
        guard trimmed.distance(from: trimmed.startIndex, to: colon) <= 12 else { return nil }
        return QuoteLead(name: name, excerpt: excerpt)
    }

    private static func quoteLabelOnly(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix("：") || trimmed.hasSuffix(":") else { return nil }
        guard trimmed.count <= 14 else { return nil }
        return quoteLead(trimmed)?.name
    }

    private static func besideQuote(_ block: MediaBlock, text: CGRect) -> Bool {
        guard block.rect.height < 0.2, block.rect.width < 0.36 else { return false }
        let vertical = abs(block.rect.midY - text.midY) < 0.08
        guard vertical else { return false }
        let grown = text.insetBy(dx: -0.06, dy: -0.05)
        if block.rect.intersects(grown) { return true }
        let gap = max(text.minX, block.rect.minX) - min(text.maxX, block.rect.maxX)
        return gap < 0.14
    }

    private static func keepBetterImage(on existing: inout CapturedMessage, from incoming: CapturedMessage) {
        guard let incomingFile = incoming.imageFile else { return }
        if existing.imageFile == nil {
            existing.imageFile = incomingFile
            return
        }
        if MediaStore.fileSize(incomingFile) > MediaStore.fileSize(existing.imageFile) {
            existing.imageFile = incomingFile
        }
    }

    private static func hashDistance(_ a: String, _ b: String) -> Int {
        guard let left = UInt64(a, radix: 16), let right = UInt64(b, radix: 16) else { return 64 }
        return (left ^ right).nonzeroBitCount
    }

    /// Long bubbles from both people span almost the same width, so edges cannot tell them apart.
    /// WeChat paints outgoing bubbles green and incoming bubbles white.
    private static func speaker(tone: BubbleTone, rect: CGRect) -> String {
        switch tone {
        case .me:
            return "me"
        case .other:
            return "other"
        case .unknown:
            return speaker(for: rect)
        }
    }

    /// Used when the padding sample is wallpaper or a sticker. Short bubbles still separate cleanly.
    private static func speaker(for rect: CGRect) -> String {
        let leftGap = rect.minX
        let rightGap = 1 - rect.maxX
        if leftGap < 0.24, rightGap > leftGap + 0.08 {
            return "other"
        }
        if rightGap < 0.2, leftGap > rightGap + 0.08 {
            return "me"
        }
        if rightGap + 0.03 < leftGap {
            return "me"
        }
        return "other"
    }

    private static func bubbleTone(around rect: CGRect, in buffer: CVPixelBuffer) -> BubbleTone {
        var green = 0
        var white = 0
        let vertical: [CGFloat] = [-0.01, -0.005, 0.005, 0.01]
        let horizontal: [CGFloat] = [-0.018, -0.009, 0.009, 0.018]
        let columns = [rect.minX + rect.width * 0.2, rect.midX, rect.maxX - rect.width * 0.2]
        for dy in vertical {
            for x in columns {
                vote(at: CGPoint(x: x, y: rect.minY + dy), green: &green, white: &white, buffer: buffer)
                vote(at: CGPoint(x: x, y: rect.maxY + dy), green: &green, white: &white, buffer: buffer)
            }
        }
        for dx in horizontal {
            vote(at: CGPoint(x: rect.minX + dx, y: rect.midY), green: &green, white: &white, buffer: buffer)
            vote(at: CGPoint(x: rect.maxX + dx, y: rect.midY), green: &green, white: &white, buffer: buffer)
        }
        if green >= 2, green > white { return .me }
        if white >= 2, white > green { return .other }
        return .unknown
    }

    private static func vote(
        at point: CGPoint,
        green: inout Int,
        white: inout Int,
        buffer: CVPixelBuffer
    ) {
        guard let sample = rgb(at: point, in: buffer) else { return }
        if isOutgoingFill(sample) {
            green += 1
        } else if isIncomingFill(sample) {
            white += 1
        }
    }

    /// Light green, and the darker green used when the phone is in dark mode.
    private static func isOutgoingFill(_ sample: (r: Int, g: Int, b: Int)) -> Bool {
        let green = sample.g
        return green > 90 && green > sample.r + 24 && green > sample.b + 12 && sample.r < 210
    }

    /// White incoming bubbles. Near-black pixels are the glyphs, not the bubble.
    private static func isIncomingFill(_ sample: (r: Int, g: Int, b: Int)) -> Bool {
        let brightest = max(sample.r, sample.g, sample.b)
        let dullest = min(sample.r, sample.g, sample.b)
        return brightest > 210 && dullest > 200 && brightest - dullest < 30
    }

    private static func rgb(at point: CGPoint, in buffer: CVPixelBuffer) -> (r: Int, g: Int, b: Int)? {
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        guard width > 0, height > 0 else { return nil }
        let x = min(max(Int(point.x * CGFloat(width)), 0), width - 1)
        let y = min(max(Int(point.y * CGFloat(height)), 0), height - 1)
        let format = CVPixelBufferGetPixelFormatType(buffer)
        if format == kCVPixelFormatType_32BGRA, let base = CVPixelBufferGetBaseAddress(buffer) {
            let row = CVPixelBufferGetBytesPerRow(buffer)
            let pixel = base.advanced(by: y * row + x * 4).assumingMemoryBound(to: UInt8.self)
            return (r: Int(pixel[2]), g: Int(pixel[1]), b: Int(pixel[0]))
        }
        guard CVPixelBufferGetPlaneCount(buffer) >= 2,
              let luma = CVPixelBufferGetBaseAddressOfPlane(buffer, 0),
              let chroma = CVPixelBufferGetBaseAddressOfPlane(buffer, 1) else {
            return nil
        }
        let lumaRow = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let chromaRow = CVPixelBufferGetBytesPerRowOfPlane(buffer, 1)
        let yValue = Int(luma.advanced(by: y * lumaRow + x).assumingMemoryBound(to: UInt8.self).pointee)
        let chromaWidth = CVPixelBufferGetWidthOfPlane(buffer, 1)
        let chromaHeight = CVPixelBufferGetHeightOfPlane(buffer, 1)
        guard chromaWidth > 0, chromaHeight > 0 else { return nil }
        let chromaX = min(x / 2, chromaWidth - 1)
        let chromaY = min(y / 2, chromaHeight - 1)
        let pair = chroma.advanced(by: chromaY * chromaRow + chromaX * 2).assumingMemoryBound(to: UInt8.self)
        let cb = Double(Int(pair[0]) - 128)
        let cr = Double(Int(pair[1]) - 128)
        let videoRange = format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let lifted = videoRange ? Double(yValue - 16) * 255 / 219 : Double(yValue)
        return (
            r: clampChannel(lifted + 1.402 * cr),
            g: clampChannel(lifted - 0.344136 * cb - 0.714136 * cr),
            b: clampChannel(lifted + 1.772 * cb)
        )
    }

    private static func clampChannel(_ value: Double) -> Int {
        Int(min(max(value, 0), 255).rounded())
    }

    /// Full wrapped lines share both edges. The last line keeps only the aligned edge.
    /// Two boxes on one row are a line the recognizer split in half.
    /// WeChat text is left-aligned inside the bubble, so a short last line such as "片呢"
    /// shares the left edge and stops early. It does not share the right edge.
    private static func sameBubble(_ previous: CGRect, _ next: CGRect, lineSpeaker: String) -> Bool {
        if sameRow(previous, next) { return true }
        let gap = next.minY - previous.maxY
        guard gap < 0.03, gap > -0.008 else { return false }
        let left = abs(previous.minX - next.minX)
        let right = abs(previous.maxX - next.maxX)
        if left < 0.05, right < 0.05 { return true }
        guard gap < 0.02, left < 0.05 else { return false }
        return insetLine(previous, next, lineSpeaker: lineSpeaker)
    }

    private static func sameRow(_ previous: CGRect, _ next: CGRect) -> Bool {
        let overlap = min(previous.maxY, next.maxY) - max(previous.minY, next.minY)
        let height = min(previous.height, next.height)
        guard height > 0, overlap / height > 0.55 else { return false }
        let gap = next.minX - previous.maxX
        return gap < 0.05 && gap > -0.02
    }

    private static func insetLine(_ previous: CGRect, _ next: CGRect, lineSpeaker: String) -> Bool {
        _ = lineSpeaker
        let longer = max(previous.width, next.width)
        let shorter = min(previous.width, next.width)
        guard longer > 0, shorter < longer * 0.85 else { return false }
        let longerRight = max(previous.maxX, next.maxX)
        let shorterRight = min(previous.maxX, next.maxX)
        return shorterRight <= longerRight + 0.02
    }

    private static func isChrome(_ text: String) -> Bool {
        if chrome.contains(text) { return true }
        if text.contains("微信"), text.count <= 6 { return true }
        if text.range(of: #"\d{1,2}[:：]\d{2}"#, options: .regularExpression) != nil,
           text.range(of: #"星期|昨天|今天|上午|下午|凌晨"#, options: .regularExpression) != nil {
            return true
        }
        if text.range(of: #"^\d{1,2}[:：]\d{2}$"#, options: .regularExpression) != nil { return true }
        return false
    }

    private static func normalize(_ text: String) -> String {
        text.filter { $0.isLetter || $0.isNumber }
    }

    private struct Run {
        var existingStart: Int
        var incomingStart: Int
        var length: Int
        var score: Double
    }

    private static func isKeptLine(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isChrome(trimmed), !isGarbage(trimmed) else { return false }
        if trimmed.count == 1, let character = trimmed.first, character.isPunctuation {
            return false
        }
        return true
    }

    /// Sticker noise and cut-off glyphs: "J1>", "コイユ", "期m71 · 1つ".
    private static func isGarbage(_ text: String) -> Bool {
        var readable = 0
        var other = 0
        for character in text {
            if character.isWhitespace || character.isPunctuation { continue }
            if isCJK(character) {
                readable += 1
            } else {
                other += 1
            }
        }
        let considered = readable + other
        if considered == 0 { return true }
        if readable == 0 { return true }
        return considered >= 3 && Double(readable) / Double(considered) < 0.5
    }

    private static func isCJK(_ character: Character) -> Bool {
        character.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
        }
    }

    /// Drop cut-off pieces and a second copy of a sentence already kept.
    /// "好" can be said again. A six-character line repeated on the next screen cannot.
    private static func prune(_ messages: [CapturedMessage]) -> [CapturedMessage] {
        var result: [CapturedMessage] = []
        for item in messages {
            if item.kind == "image" {
                result.append(item)
                continue
            }
            let key = normalize(item.text)
            if key.isEmpty || isGarbage(item.text) || isChrome(item.text) { continue }
            if let earlier = result.lastIndex(where: { other in
                other.kind != "image"
                    && other.speaker == item.speaker
                    && sameUtterance(key, normalize(other.text))
            }) {
                let distance = result.count - earlier
                let weight = droppingFillers(key).count
                // One-character replies can be said again. Two or more characters
                // repeated on the next screen are the same line captured twice.
                if weight >= 8 || (weight >= 2 && distance <= 12) {
                    continue
                }
            }
            let tailStart = max(0, result.count - 18)
            let tail = result.suffix(from: tailStart)
            if tail.contains(where: { other in
                other.kind != "image" && isFragment(key, of: normalize(other.text))
            }) {
                continue
            }
            var index = result.count - 1
            while index >= tailStart {
                if result[index].kind != "image", isFragment(normalize(result[index].text), of: key) {
                    result.remove(at: index)
                }
                index -= 1
            }
            result.append(item)
        }
        return result
    }

    private static func isFragment(_ short: String, of long: String) -> Bool {
        guard !short.isEmpty, long.count > short.count else { return false }
        if short.count <= 2 { return long.contains(short) }
        let gap = long.count - short.count
        if long.hasPrefix(short) || long.hasSuffix(short) {
            return short.count >= 6 || gap <= 2
        }
        let softShort = droppingFillers(short)
        let softLong = droppingFillers(long)
        guard softShort.count >= 4 else { return false }
        if softShort == softLong { return true }
        if gap <= 4, softLong.hasPrefix(softShort) || softLong.hasSuffix(softShort) {
            return true
        }
        guard short.count <= 8, gap >= 4 else { return false }
        let tail = String(short.suffix(3))
        return tail.count >= 2 && long.hasSuffix(tail)
    }

    /// "备课的时候" and "备课时候" are the same line with one filler missed.
    private static func sameUtterance(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let left = droppingFillers(a)
        let right = droppingFillers(b)
        return left.count >= 4 && left == right
    }

    private static func droppingFillers(_ text: String) -> String {
        String(text.filter { $0 != "的" && $0 != "了" })
    }

    /// A tail clipped by the screen edge often comes back as its own bubble starting with 的.
    private static func joinContinuations(_ messages: [CapturedMessage]) -> [CapturedMessage] {
        var result: [CapturedMessage] = []
        for item in messages {
            if let index = result.indices.last, continues(result[index], item) {
                result[index].text += item.text
                if result[index].quote == nil {
                    result[index].quote = item.quote
                }
                keepBetterImage(on: &result[index], from: item)
            } else {
                result.append(item)
            }
        }
        return result
    }

    private static func continues(_ earlier: CapturedMessage, _ later: CapturedMessage) -> Bool {
        guard earlier.speaker == later.speaker else { return false }
        guard earlier.kind == "text", later.kind == "text" else { return false }
        let left = earlier.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let right = later.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard left.count >= 6 else { return false }
        guard let last = left.last, !Self.sentenceEnd.contains(last) else { return false }
        if wrappedTail(left, right) { return true }
        guard right.count >= 4, right.count <= 18 else { return false }
        guard let first = right.first, first == "的" || first == "了" else { return false }
        return true
    }

    /// "吃饭图" + "片呢" is the last wrapped line, not a new message.
    private static func wrappedTail(_ earlier: String, _ later: String) -> Bool {
        guard earlier.count >= 8, later.count >= 2, later.count <= 3 else { return false }
        let replies: Set<String> = ["好的", "好吧", "好啊", "是吧", "是吗", "行吧", "对吧"]
        guard !replies.contains(later) else { return false }
        guard let end = later.last else { return false }
        return "呢吗吧啊呀".contains(end)
    }

    private static let sentenceEnd = "。！？!?…～~"

    /// The same two lines captured again, with nothing new between them.
    private static func collapseRepeatedBlocks(_ messages: [CapturedMessage]) -> [CapturedMessage] {
        guard messages.count >= 4 else { return messages }
        var result = messages
        var index = 0
        while index < result.count {
            var removed = false
            let maxSize = min(4, (result.count - index) / 2)
            if maxSize >= 2 {
                for size in stride(from: maxSize, through: 2, by: -1) {
                    let end = index + size * 2
                    guard end <= result.count else { continue }
                    let repeated = (0..<size).allSatisfy { offset in
                        sameMessage(result[index + offset], result[index + size + offset])
                    }
                    if repeated {
                        result.removeSubrange((index + size)..<end)
                        removed = true
                        break
                    }
                }
            }
            if !removed { index += 1 }
        }
        return result
    }

    private static func sameMessage(_ existing: CapturedMessage, _ incoming: CapturedMessage) -> Bool {
        guard existing.speaker == incoming.speaker, existing.kind == incoming.kind else { return false }
        if existing.kind == "image" {
            guard let left = existing.fingerprint, let right = incoming.fingerprint else { return false }
            return hashDistance(left, right) <= 18
        }
        return sameUtterance(normalize(existing.text), normalize(incoming.text))
    }

    /// Join the new screen onto the previous one only where the lines actually overlap.
    private static func stitch(_ existing: [CapturedMessage], _ incoming: [CapturedMessage]) -> [CapturedMessage]? {
        let forward = bestRun(
            existing,
            incoming,
            existingIndexes: Array(existing.indices.suffix(12)),
            incomingIndexes: Array(incoming.indices.prefix(12))
        )
        let backward = bestRun(
            existing,
            incoming,
            existingIndexes: Array(existing.indices.prefix(12)),
            incomingIndexes: Array(incoming.indices.suffix(12))
        )
        let runs = [forward, backward].compactMap { $0 }.filter { run in
            accepts(run, existing) && coversBoundary(run, existingCount: existing.count)
        }
        guard let run = runs.max(by: { lhs, rhs in
            if lhs.length != rhs.length { return lhs.length < rhs.length }
            return lhs.score < rhs.score
        }) else {
            return nil
        }
        let coversTail = run.existingStart + run.length >= existing.count - 1
        let coversHead = run.existingStart == 0

        var result = existing
        for offset in 0..<run.length {
            absorb(&result[run.existingStart + offset], incoming[run.incomingStart + offset])
        }
        if coversHead, run.incomingStart > 0 {
            result.insert(contentsOf: incoming[..<run.incomingStart], at: 0)
        }
        let after = run.incomingStart + run.length
        if coversTail, after < incoming.count {
            if existing.count - (run.existingStart + run.length) == 1,
               extends(result[result.count - 1], incoming[after]) {
                result.removeLast()
            }
            result.append(contentsOf: incoming[after...])
        }
        return result
    }

    private static func bestRun(
        _ existing: [CapturedMessage],
        _ incoming: [CapturedMessage],
        existingIndexes: [Int],
        incomingIndexes: [Int]
    ) -> Run? {
        var best: Run?
        for existingStart in existingIndexes {
            for incomingStart in incomingIndexes {
                var length = 0
                var score = 0.0
                while existingStart + length < existing.count, incomingStart + length < incoming.count {
                    let pair = matchScore(existing[existingStart + length], incoming[incomingStart + length])
                    if pair < 0.82 { break }
                    score += pair
                    length += 1
                }
                guard length > 0 else { continue }
                let run = Run(
                    existingStart: existingStart,
                    incomingStart: incomingStart,
                    length: length,
                    score: score
                )
                if best == nil || run.score > best!.score {
                    best = run
                }
            }
        }
        return best
    }

    private static func coversBoundary(_ run: Run, existingCount: Int) -> Bool {
        run.existingStart == 0 || run.existingStart + run.length >= existingCount - 1
    }

    private static func accepts(_ run: Run, _ existing: [CapturedMessage]) -> Bool {
        if run.length >= 2 { return true }
        let text = normalize(existing[run.existingStart].text)
        if text.count >= 8 && run.score >= 0.9 { return true }
        return text.count >= 6 && run.score >= 0.99
    }

    private static func collapseAdjacent(_ messages: [CapturedMessage]) -> [CapturedMessage] {
        var result: [CapturedMessage] = []
        for item in messages {
            if let index = result.indices.last, shouldCollapse(result[index], item) {
                absorb(&result[index], item)
            } else {
                result.append(item)
            }
        }
        return result
    }

    private static func shouldCollapse(_ existing: CapturedMessage, _ incoming: CapturedMessage) -> Bool {
        if existing.kind == "image" || incoming.kind == "image" {
            return matchScore(existing, incoming) >= 1
        }
        let left = normalize(existing.text)
        let right = normalize(incoming.text)
        guard left.count >= 8, right.count >= 8 else { return false }
        return matchScore(existing, incoming) >= 0.92
    }

    private static func matchScore(_ existing: CapturedMessage, _ incoming: CapturedMessage) -> Double {
        if existing.kind == "image" || incoming.kind == "image" {
            guard existing.kind == incoming.kind else { return 0 }
            if let left = existing.fingerprint, let right = incoming.fingerprint {
                return hashDistance(left, right) <= 18 ? 1 : 0
            }
            return ImageIdentity.same(existing.imageFile, incoming.imageFile) ? 1 : 0
        }
        let left = normalize(existing.text)
        let right = normalize(incoming.text)
        if left.isEmpty || right.isEmpty { return 0 }
        if min(left.count, right.count) <= 4 { return left == right ? 1 : 0 }
        if sameUtterance(left, right) { return left == right ? 1 : 0.95 }
        return similarity(left, right)
    }

    private static func absorb(_ existing: inout CapturedMessage, _ incoming: CapturedMessage) {
        if normalize(incoming.text).count > normalize(existing.text).count {
            existing.text = incoming.text
        }
        if existing.quote == nil {
            existing.quote = incoming.quote
        }
        keepBetterImage(on: &existing, from: incoming)
        if existing.kind == "text", incoming.kind != "text" {
            existing.kind = incoming.kind
        }
    }

    private static func extends(_ shorter: CapturedMessage, _ longer: CapturedMessage) -> Bool {
        let left = normalize(shorter.text)
        let right = normalize(longer.text)
        guard left.count >= 4, right.count > left.count else { return false }
        return right.contains(left)
    }

    private static func similarity(_ a: String, _ b: String) -> Double {
        if a == b { return 1 }
        if a.isEmpty || b.isEmpty { return 0 }
        let shorter = min(a.count, b.count)
        let longer = max(a.count, b.count)
        if shorter >= 6, a.contains(b) || b.contains(a) {
            return Double(shorter) / Double(longer)
        }
        if longer >= 24, abs(a.count - b.count) > longer / 2 {
            return 0
        }
        if longer >= 36 {
            return jaccard(a, b)
        }
        return levenshteinRatio(a, b)
    }

    private static func jaccard(_ a: String, _ b: String) -> Double {
        let left = grams(a)
        let right = grams(b)
        let intersection = left.intersection(right).count
        let union = left.union(right).count
        guard union > 0 else { return 0 }
        return Double(intersection) / Double(union)
    }

    private static func grams(_ text: String) -> Set<String> {
        let chars = Array(text)
        guard chars.count >= 2 else { return [text] }
        var set = Set<String>()
        set.reserveCapacity(chars.count)
        for index in 0..<(chars.count - 1) {
            set.insert(String(chars[index...index + 1]))
        }
        return set
    }

    private static func levenshteinRatio(_ a: String, _ b: String) -> Double {
        let left = Array(a)
        let right = Array(b)
        if left.isEmpty || right.isEmpty { return 0 }
        var previous = Array(0...right.count)
        var current = Array(repeating: 0, count: right.count + 1)
        for i in 1...left.count {
            current[0] = i
            for j in 1...right.count {
                let cost = left[i - 1] == right[j - 1] ? 0 : 1
                current[j] = min(
                    previous[j] + 1,
                    current[j - 1] + 1,
                    previous[j - 1] + cost
                )
            }
            swap(&previous, &current)
        }
        let distance = previous[right.count]
        return 1 - Double(distance) / Double(max(left.count, right.count))
    }

    private static func coarseHash(_ buffer: CVPixelBuffer) -> UInt64 {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        guard width > 8, height > 8 else { return 0 }
        var samples: [Int] = []
        samples.reserveCapacity(64)
        for row in 0..<8 {
            for col in 0..<8 {
                let x = min((col * width) / 8 + width / 16, width - 1)
                let y = min((row * height) / 8 + height / 16, height - 1)
                samples.append(luma(buffer, x: x, y: y))
            }
        }
        let average = samples.reduce(0, +) / max(samples.count, 1)
        var bits: UInt64 = 0
        for (index, value) in samples.enumerated() where value >= average {
            bits |= 1 << index
        }
        return bits
    }

    private static func luma(_ buffer: CVPixelBuffer, x: Int, y: Int) -> Int {
        if CVPixelBufferGetPlaneCount(buffer) >= 1, let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) {
            let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
            return Int(base.advanced(by: y * bytesPerRow + x).assumingMemoryBound(to: UInt8.self).pointee)
        }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return 0 }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let pixel = base.advanced(by: y * bytesPerRow + x * 4).assumingMemoryBound(to: UInt8.self)
        return (Int(pixel[0]) + Int(pixel[1]) * 2 + Int(pixel[2])) / 4
    }

    private struct MediaBlock {
        var rect: CGRect
        var speaker: String
        var fingerprint: String
        var imageFile: String?
        var swallowsText: Bool
    }

    private enum MediaProbe {
        /// WeChat pictures are rectangular cards. Rectangle detection follows those edges.
        /// Color blobs also match wallpaper, stickers' surroundings, and the avatar column.
        static func detect(in buffer: CVPixelBuffer, texts: [TextBox]) -> [MediaBlock] {
            let request = VNDetectRectanglesRequest()
            request.minimumAspectRatio = 0.3
            request.maximumAspectRatio = 2.2
            request.minimumSize = 0.07
            request.maximumObservations = 8
            request.minimumConfidence = 0.4
            request.quadratureTolerance = 30

            let handler = VNImageRequestHandler(cvPixelBuffer: buffer, options: [:])
            do {
                try handler.perform([request])
            } catch {
                return []
            }

            let rects = (request.results ?? []).compactMap { observation -> CGRect? in
                let box = observation.boundingBox
                let rect = CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
                guard rect.minY >= 0.14, rect.maxY <= 0.86 else { return nil }
                guard rect.width >= 0.16, rect.height >= 0.08 else { return nil }
                if rect.minX < 0.16 && rect.width < 0.24 { return nil }
                if rect.width > 0.92 { return nil }
                if isChatCard(rect, texts: texts) { return nil }
                return rect
            }

            return keepLargestOverlaps(rects).map { rect in
                let fingerprint = averageHash(buffer, rect: rect)
                let imageFile = MediaStore.saveCrop(from: buffer, rect: rect, fingerprint: fingerprint)
                return MediaBlock(
                    rect: rect,
                    speaker: ChatOCR.speaker(for: rect),
                    fingerprint: fingerprint,
                    imageFile: imageFile,
                    swallowsText: rect.height >= 0.12 && rect.width >= 0.2
                )
            }
        }
        /// A green bubble plus a quote card is a rectangle full of chat, not a picture.
        private static func isChatCard(_ rect: CGRect, texts: [TextBox]) -> Bool {
            let inside = texts.filter { text in
                rect.insetBy(dx: -0.015, dy: -0.012).contains(CGPoint(x: text.rect.midX, y: text.rect.midY))
            }
            if inside.contains(where: { ChatOCR.isChrome($0.text) }) { return true }
            let lines = inside.filter { text in
                text.rect.height >= 0.01
                    && !text.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && !ChatOCR.isChrome(text.text)
            }
            return !lines.isEmpty
        }

        private static func keepLargestOverlaps(_ rects: [CGRect]) -> [CGRect] {
            let sorted = rects.sorted { $0.width * $0.height > $1.width * $1.height }
            var kept: [CGRect] = []
            for rect in sorted {
                let covered = kept.contains { existing in
                    let intersection = existing.intersection(rect)
                    guard !intersection.isNull, intersection.width > 0, intersection.height > 0 else { return false }
                    let area = intersection.width * intersection.height
                    let smaller = min(existing.width * existing.height, rect.width * rect.height)
                    return smaller > 0 && area / smaller > 0.35
                }
                if !covered { kept.append(rect) }
            }
            return kept
        }
        private static func averageHash(_ buffer: CVPixelBuffer, rect: CGRect) -> String {
            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            let width = CVPixelBufferGetWidth(buffer)
            let height = CVPixelBufferGetHeight(buffer)
            let planeCount = CVPixelBufferGetPlaneCount(buffer)
            let x0 = max(Int(rect.minX * CGFloat(width)), 0)
            let y0 = max(Int(rect.minY * CGFloat(height)), 0)
            let x1 = min(Int(rect.maxX * CGFloat(width)), width)
            let y1 = min(Int(rect.maxY * CGFloat(height)), height)
            guard x1 > x0, y1 > y0 else { return "0" }

            func luma(x: Int, y: Int) -> Int {
                if planeCount >= 1, let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) {
                    let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
                    return Int(base.advanced(by: y * bytesPerRow + x).assumingMemoryBound(to: UInt8.self).pointee)
                }
                guard let base = CVPixelBufferGetBaseAddress(buffer) else { return 0 }
                let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
                let pixel = base.advanced(by: y * bytesPerRow + x * 4).assumingMemoryBound(to: UInt8.self)
                return (Int(pixel[0]) + Int(pixel[1]) * 2 + Int(pixel[2])) / 4
            }

            var samples: [Int] = []
            samples.reserveCapacity(64)
            for row in 0..<8 {
                for col in 0..<8 {
                    let x = x0 + (col * (x1 - x0)) / 8
                    let y = y0 + (row * (y1 - y0)) / 8
                    samples.append(luma(x: min(x, width - 1), y: min(y, height - 1)))
                }
            }
            let average = samples.reduce(0, +) / max(samples.count, 1)
            var bits: UInt64 = 0
            for (index, value) in samples.enumerated() where value >= average {
                bits |= 1 << index
            }
            return String(bits, radix: 16)
        }
    }
}
