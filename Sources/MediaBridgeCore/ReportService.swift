import CoreGraphics
import CoreText
import Foundation

public enum ReportService {
    public static func export(job: CopyJob, entries: [ManifestEntry], events: [AuditEvent], to directory: URL) throws -> [URL] {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var urls: [URL] = []
        if job.policy.generateJSONReport {
            let url = directory.appendingPathComponent("MediaBridge-\(job.id.uuidString)-report.json")
            let report = MachineReport(schema: "mediabridge.report/1", job: job, files: entries, auditEvents: events)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(report).write(to: url, options: .atomic)
            urls.append(url)
        }
        if job.policy.generateCSVReport {
            let url = directory.appendingPathComponent("MediaBridge-\(job.id.uuidString)-files.csv")
            var csv = "relative_path,size,xxh64,sha256\n"
            for entry in entries {
                csv += "\(csvField(entry.relativePath)),\(entry.size),\(entry.xxh64),\(entry.sha256 ?? "")\n"
            }
            try Data(csv.utf8).write(to: url, options: .atomic)
            urls.append(url)
        }
        if job.policy.generatePDFReport {
            let url = directory.appendingPathComponent("MediaBridge-\(job.id.uuidString)-summary.pdf")
            try makePDF(job: job, entries: entries, url: url)
            urls.append(url)
        }
        return urls
    }

    private static func csvField(_ value: String) -> String {
        "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    private static func makePDF(job: CopyJob, entries: [ManifestEntry], url: URL) throws {
        var mediaBox = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(url: url as CFURL),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
        else { throw MediaBridgeError.io("无法创建 PDF 报告") }
        context.beginPDFPage(nil)
        context.translateBy(x: 0, y: mediaBox.height)
        context.scaleBy(x: 1, y: -1)
        let lines = [
            "MediaBridge 安全复制报告",
            "项目：\(job.projectName)",
            "任务：\(job.id.uuidString)",
            "源：\(job.sourcePath)",
            "状态：\(job.status.rawValue)",
            "文件：\(entries.count)",
            "字节：\(job.totalBytes)",
            "校验：XXH64\(job.policy.verification.usesSHA256 ? " + SHA-256" : "")",
            "审计链头：\(job.auditHeadHash ?? "-")",
            "完成时间：\((job.completedAt ?? Date()).formatted(.iso8601))"
        ]
        let text = lines.joined(separator: "\n\n") as CFString
        let attributes: [CFString: Any] = [
            kCTFontAttributeName: CTFontCreateWithName("PingFangSC-Regular" as CFString, 14, nil),
            kCTForegroundColorAttributeName: CGColor(gray: 0.12, alpha: 1)
        ]
        let attributed = CFAttributedStringCreate(nil, text, attributes as CFDictionary)!
        let framesetter = CTFramesetterCreateWithAttributedString(attributed)
        let path = CGPath(rect: CGRect(x: 48, y: 56, width: 499, height: 730), transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(), path, nil)
        CTFrameDraw(frame, context)
        context.endPDFPage()
        context.closePDF()
    }
}

private struct MachineReport: Codable {
    let schema: String
    let job: CopyJob
    let files: [ManifestEntry]
    let auditEvents: [AuditEvent]
}
