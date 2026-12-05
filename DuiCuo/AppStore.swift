//
//  AppStore.swift
//  DuiCuo
//

import Foundation
import Observation

@Observable
final class AppStore {
    var records: [SavedRecord] = []

    private let fileURL: URL
    private static let sampleRecordID = UUID(uuidString: "B1B1B1B1-B1B1-B1B1-B1B1-B1B1B1B1B1B1")!

    init(fileURL: URL? = nil) {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        self.fileURL = fileURL ?? documents!.appendingPathComponent("duicuo-records.json")
        load()
    }

    var recentReports: [SavedRecord] {
        records
            .filter { $0.kind != .draft }
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(2)
            .map { $0 }
    }

    func records(matching query: String) -> [SavedRecord] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sorted = records.sorted { $0.updatedAt > $1.updatedAt }
        guard !trimmed.isEmpty else { return sorted }
        return sorted.filter { record in
            record.title.localizedCaseInsensitiveContains(trimmed)
                || record.subtitle.localizedCaseInsensitiveContains(trimmed)
                || Self.dayText(from: record.updatedAt).contains(trimmed)
        }
    }

    @discardableResult
    func saveDraft(_ conversation: Conversation, existingID: UUID? = nil) -> SavedRecord {
        var draft = persistMedia(conversation)
        if draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            draft.title = "未命名对话"
        }
        let id = existingID ?? conversation.id
        if let index = records.firstIndex(where: { $0.id == id }) {
            records[index].conversation = draft
            records[index].kind = .draft
            records[index].title = draft.title
            records[index].updatedAt = Date()
            records[index].report = nil
            persist()
            return records[index]
        }
        let record = SavedRecord(
            id: id,
            kind: .draft,
            title: draft.title,
            updatedAt: Date(),
            conversation: draft,
            report: nil
        )
        records.insert(record, at: 0)
        persist()
        return record
    }

    @discardableResult
    func saveReport(_ report: ReviewReport) -> SavedRecord {
        var report = report
        report.conversation = persistMedia(report.conversation)
        if report.isSample {
            if let index = records.firstIndex(where: { $0.kind == .sampleReport }) {
                records[index].title = report.title
                records[index].updatedAt = Date()
                records[index].conversation = report.conversation
                records[index].report = report
                persist()
                return records[index]
            }
            let record = SavedRecord(
                id: Self.sampleRecordID,
                kind: .sampleReport,
                title: report.title,
                updatedAt: Date(),
                conversation: report.conversation,
                report: report
            )
            records.insert(record, at: 0)
            persist()
            return record
        }

        if let index = records.firstIndex(where: { $0.id == report.id || $0.conversation.id == report.conversation.id }) {
            records[index].kind = .report
            records[index].title = report.title
            records[index].updatedAt = Date()
            records[index].conversation = report.conversation
            records[index].report = report
            persist()
            return records[index]
        }

        let record = SavedRecord(
            id: report.id,
            kind: .report,
            title: report.title,
            updatedAt: Date(),
            conversation: report.conversation,
            report: report
        )
        records.insert(record, at: 0)
        persist()
        return record
    }

    func delete(_ record: SavedRecord) {
        records.removeAll { $0.id == record.id }
        persist()
    }

    func clearAll() {
        records.removeAll()
        persist()
    }

    func record(id: UUID) -> SavedRecord? {
        records.first { $0.id == id }
    }

    private func persistMedia(_ conversation: Conversation) -> Conversation {
        var copy = conversation
        copy.messages = copy.messages.map { message in
            var item = message
            if let fileName = item.imageFile {
                item.imageFile = MediaStore.promoteToDocuments(fileName)
            }
            return item
        }
        return copy
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            records = try JSONDecoder().decode([SavedRecord].self, from: data)
        } catch {
            records = []
        }
    }

    private func persist() {
        do {
            let data = try JSONEncoder().encode(records)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            // Local persistence failure is surfaced by missing records on next launch.
        }
    }

    private static func dayText(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日"
        return formatter.string(from: date)
    }
}
