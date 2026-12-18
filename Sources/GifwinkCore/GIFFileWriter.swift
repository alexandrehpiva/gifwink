import Foundation

/// Saves GIF bytes into the user's folder with a readable, collision-free name.
public enum GIFFileWriter {
    public static let baseName = "Gifwink"

    public static func fileName(for date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return "\(baseName) \(formatter.string(from: date)).gif"
    }

    /// Writes `data` into `folder` (created when missing) and returns the final URL.
    public static func save(
        _ data: Data, in folder: URL, date: Date = Date(), fileManager: FileManager = .default
    ) throws -> URL {
        do {
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            try ensureFreeSpace(for: data.count, in: folder)
            let target = uniqueURL(in: folder, name: fileName(for: date), fileManager: fileManager)
            try data.write(to: target, options: .atomic)
            return target
        } catch let failure as RecordingFailure {
            throw failure
        } catch let error as NSError where isOutOfSpace(error) {
            throw RecordingFailure.diskFull
        } catch {
            throw RecordingFailure.saveFailed(error.localizedDescription)
        }
    }

    private static func ensureFreeSpace(for byteCount: Int, in folder: URL) throws {
        let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let available = values?.volumeAvailableCapacityForImportantUsage, available < Int64(byteCount) * 2
        {
            throw RecordingFailure.diskFull
        }
    }

    private static func isOutOfSpace(_ error: NSError) -> Bool {
        if error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError { return true }
        if error.domain == NSPOSIXErrorDomain && error.code == Int(ENOSPC) { return true }
        return false
    }

    private static func uniqueURL(in folder: URL, name: String, fileManager: FileManager) -> URL {
        var candidate = folder.appendingPathComponent(name)
        var counter = 2
        let stem = (name as NSString).deletingPathExtension
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(stem) \(counter).gif")
            counter += 1
        }
        return candidate
    }
}
