//
//  MediaStore.swift
//  DuiCuo
//

import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import UIKit
import Vision

enum ImageIdentity {
    private static let lock = NSLock()
    private static var cache: [String: VNFeaturePrintObservation] = [:]

    /// Feature prints stay close when the same picture is cropped a little differently.
    static func same(_ fileA: String?, _ fileB: String?) -> Bool {
        guard let fileA, let fileB, !fileA.isEmpty, !fileB.isEmpty else { return false }
        if fileA == fileB { return true }
        guard let left = featurePrint(for: fileA), let right = featurePrint(for: fileB) else { return false }
        var distance: Float = .greatestFiniteMagnitude
        guard (try? left.computeDistance(&distance, to: right)) != nil else { return false }
        return distance < 12
    }

    private static func featurePrint(for fileName: String) -> VNFeaturePrintObservation? {
        lock.lock()
        if let cached = cache[fileName] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        guard let url = MediaStore.url(for: fileName),
              let data = try? Data(contentsOf: url),
              let image = UIImage(data: data),
              let cgImage = image.cgImage else {
            return nil
        }
        let request = VNGenerateImageFeaturePrintRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        guard let observation = request.results?.first else { return nil }
        lock.lock()
        cache[fileName] = observation
        lock.unlock()
        return observation
    }
}

enum MediaStore {
    private static let lock = NSLock()
    private static let context = CIContext(options: [.cacheIntermediates: false])
    private static let maxSide: CGFloat = 720
    private static let jpegQuality: CGFloat = 0.78

    static var groupDirectory: URL? {
        ScanIPC.containerURL?.appendingPathComponent("captures", isDirectory: true)
    }

    static var documentsDirectory: URL? {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("captures", isDirectory: true)
    }

    static func url(for fileName: String) -> URL? {
        let trimmed = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let group = groupDirectory?.appendingPathComponent(trimmed),
           FileManager.default.fileExists(atPath: group.path) {
            return group
        }
        if let documents = documentsDirectory?.appendingPathComponent(trimmed),
           FileManager.default.fileExists(atPath: documents.path) {
            return documents
        }
        return groupDirectory?.appendingPathComponent(trimmed)
    }

    static func image(named fileName: String) -> UIImage? {
        guard let url = url(for: fileName) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    static func exists(_ fileName: String) -> Bool {
        guard let url = url(for: fileName) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    static func fileSize(_ fileName: String?) -> Int {
        guard let fileName, let url = url(for: fileName),
              let values = try? url.resourceValues(forKeys: [.fileSizeKey]) else {
            return 0
        }
        return values.fileSize ?? 0
    }

    @discardableResult
    static func saveCrop(from buffer: CVPixelBuffer, rect: CGRect, fingerprint: String) -> String? {
        let fileName = "\(fingerprint).jpg"
        if exists(fileName) { return fileName }
        guard let data = jpegData(from: buffer, rect: rect) else { return nil }
        return write(data, named: fileName)
    }

    @discardableResult
    static func promoteToDocuments(_ fileName: String) -> String {
        guard let source = url(for: fileName),
              let directory = documentsDirectory else {
            return fileName
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let destination = directory.appendingPathComponent(fileName)
            if !FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.copyItem(at: source, to: destination)
            }
        } catch {
            return fileName
        }
        return fileName
    }

    static func clearGroupCaptures() {
        guard let directory = groupDirectory else { return }
        try? FileManager.default.removeItem(at: directory)
    }

    private static func write(_ data: Data, named fileName: String) -> String? {
        guard let directory = groupDirectory else { return nil }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appendingPathComponent(fileName), options: .atomic)
            return fileName
        } catch {
            return nil
        }
    }

    private static func jpegData(from buffer: CVPixelBuffer, rect: CGRect) -> Data? {
        lock.lock()
        defer { lock.unlock() }

        let image = CIImage(cvPixelBuffer: buffer)
        let extent = image.extent
        guard extent.width > 8, extent.height > 8 else { return nil }

        var crop = CGRect(
            x: extent.minX + rect.minX * extent.width,
            y: extent.minY + (1 - rect.maxY) * extent.height,
            width: rect.width * extent.width,
            height: rect.height * extent.height
        ).integral
        crop = crop.intersection(extent)
        guard crop.width >= 8, crop.height >= 8 else { return nil }

        var cropped = image.cropped(to: crop)
        cropped = cropped.transformed(
            by: CGAffineTransform(translationX: -cropped.extent.origin.x, y: -cropped.extent.origin.y)
        )

        let longest = max(cropped.extent.width, cropped.extent.height)
        if longest > maxSide {
            let scale = maxSide / longest
            cropped = cropped.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }

        guard let cgImage = context.createCGImage(cropped, from: cropped.extent) else { return nil }
        return jpegData(from: cgImage)
    }

    private static func jpegData(from image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(
            destination,
            image,
            [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
