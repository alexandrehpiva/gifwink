import Foundation
import Testing

/// AC: no user-visible string lives outside the locale files. This scans the UI sources for
/// SwiftUI/AppKit calls that take a string literal.
@Suite("UI literal scan")
struct LiteralScanTests {
    private static let forbiddenPatterns = [
        #"Text\(\s*""#, #"Button\(\s*""#, #"Label\(\s*""#, #"Toggle\(\s*""#, #"Picker\(\s*""#,
        #"Section\(\s*""#, #"Stepper\(\s*""#, #"Slider\(.*label"#,
        #"\.help\(\s*""#, #"\.accessibilityLabel\(\s*""#, #"\.accessibilityHint\(\s*""#,
        #"\.title\s*=\s*""#, #"\.stringValue\s*=\s*""#, #"\.toolTip\s*=\s*""#,
        #"NSMenuItem\(title:\s*""#, #"\.messageText\s*=\s*""#, #"informativeText\s*=\s*""#,
    ]

    @Test("Given the UI target, when its sources are scanned, then no UI string literal is found")
    func noLiteralsInUI() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Gifwink", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        var findings = [String]()
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for (index, line) in text.components(separatedBy: "\n").enumerated() {
                for pattern in Self.forbiddenPatterns
                where line.range(of: pattern, options: .regularExpression) != nil {
                    if line.contains("verbatim:") { continue }
                    findings.append(
                        "\(file.lastPathComponent):\(index + 1): \(line.trimmingCharacters(in: .whitespaces))"
                    )
                }
            }
        }
        #expect(findings.isEmpty, "UI literals found:\n\(findings.joined(separator: "\n"))")
    }
}
