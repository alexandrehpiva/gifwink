import AppKit
import Foundation
import Testing

@testable import GifwinkCore

/// A throwaway `UserDefaults` domain that is removed again when the test ends.
struct EphemeralDefaults {
    let defaults: UserDefaults
    private let suiteName: String

    init() {
        suiteName = "gifwink.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }
}

@Suite("Settings persistence")
struct SettingsStoreTests {
    @Test("Given saved settings, when loaded by a new store, then every field survives")
    func roundTrip() {
        let scratch = EphemeralDefaults()
        defer { scratch.tearDown() }
        var settings = AppSettings(
            framesPerSecond: 24, preset: .best, useAdvanced: true,
            advanced: EncodingOptions(colorCount: 48, dither: .strong, scalePercent: 50, changeTolerance: 6),
            saveFolderPath: "/tmp/gifs",
            captureShortcut: GlobalShortcut(keyCode: KeyCode.k, modifiers: [.control, .command]),
            pauseShortcut: .defaultPauseResume, language: .portugueseBrazil, showsCursor: false)
        settings.saveFolderPath = "/tmp/gifs"
        UserDefaultsSettingsStore(defaults: scratch.defaults).save(settings)
        let loaded = UserDefaultsSettingsStore(defaults: scratch.defaults).load()
        #expect(loaded == settings)
    }

    @Test("Given nothing saved, when loaded, then defaults are returned")
    func defaultsWhenEmpty() {
        let scratch = EphemeralDefaults()
        defer { scratch.tearDown() }
        #expect(UserDefaultsSettingsStore(defaults: scratch.defaults).load() == AppSettings())
    }

    @Test("Given corrupt stored data, when loaded, then defaults are returned instead of crashing")
    func corruptData() {
        let scratch = EphemeralDefaults()
        defer { scratch.tearDown() }
        scratch.defaults.set(Data([0x00, 0x01]), forKey: UserDefaultsSettingsStore.storageKey)
        #expect(UserDefaultsSettingsStore(defaults: scratch.defaults).load() == AppSettings())
    }

    @Test("Given no folder chosen, when the save folder is read, then it is Pictures/Gifwink")
    func defaultFolder() {
        #expect(AppSettings().saveFolderURL.path.hasSuffix("/Pictures/Gifwink"))
    }
}

@Suite("Formatting and linger policy")
struct FormattingTests {
    @Test("Given durations, when formatted for the HUD, then they read m:ss")
    func clock() {
        #expect(Formatting.clock(0) == "0:00")
        #expect(Formatting.clock(7.9) == "0:07")
        #expect(Formatting.clock(65) == "1:05")
        #expect(Formatting.clock(754) == "12:34")
    }

    @Test("Given a short and a long GIF, when the duration is formatted, then seconds or m:ss is used")
    func duration() {
        #expect(Formatting.duration(7.44, secondsSuffix: "s") == "7.4 s")
        #expect(Formatting.duration(75, secondsSuffix: "s") == "1:15")
    }

    @Test("Given a popup, when nothing happens, then it is dismissed after four seconds")
    func lingerExpires() {
        var policy = PopupLingerPolicy()
        let expiredEarly = policy.advance(by: 3.9)
        #expect(!expiredEarly)
        let finalCheck = policy.advance(by: 0.2)
        #expect(finalCheck)
    }

    @Test("Given the pointer is over the popup, when time passes, then it stays")
    func lingerPausesOnHover() {
        var policy = PopupLingerPolicy()
        policy.pointerEntered()
        let expiredHover = policy.advance(by: 60)
        #expect(!expiredHover)
    }

    @Test("Given the pointer leaves late, when it exits, then a grace period of 1.5 s remains")
    func lingerGraceAfterHover() {
        var policy = PopupLingerPolicy()
        _ = policy.advance(by: 3.8)
        policy.pointerEntered()
        policy.pointerExited()
        let expiredGrace = policy.advance(by: 1.4)
        #expect(!expiredGrace)
        let finalGrace = policy.advance(by: 0.2)
        #expect(finalGrace)
    }
}

@Suite("File writing and clipboard")
struct OutputTests {
    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("gifwink-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test("Given a date, when the file name is built, then it follows 'Gifwink yyyy-MM-dd HH.mm.ss.gif'")
    func fileName() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 18, hour: 14, minute: 3, second: 9))!
        #expect(GIFFileWriter.fileName(for: date, calendar: calendar) == "Gifwink 2026-12-18 14.03.09.gif")
    }

    @Test("Given a missing folder, when a GIF is saved, then the folder is created and the bytes match")
    func savesAndCreatesFolder() throws {
        let root = try makeFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("nested/out")
        let data = Data("GIF89a-test".utf8)
        let url = try GIFFileWriter.save(data, in: folder)
        #expect(try Data(contentsOf: url) == data)
        #expect(url.pathExtension == "gif")
    }

    @Test("Given two saves in the same second, when saved, then neither overwrites the other")
    func avoidsCollisions() throws {
        let root = try makeFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let date = Date()
        let first = try GIFFileWriter.save(Data([1]), in: root, date: date)
        let second = try GIFFileWriter.save(Data([2]), in: root, date: date)
        #expect(first != second)
        #expect(try Data(contentsOf: first) == Data([1]))
    }

    @Test("Given a GIF, when copied, then the pasteboard holds the GIF bytes and the file URL")
    func clipboardHoldsGIFAndURL() throws {
        let board = NSPasteboard(name: NSPasteboard.Name("gifwink.tests.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let data = Data("GIF89a-animated".utf8)
        let url = URL(fileURLWithPath: "/tmp/example.gif")
        #expect(GIFClipboard.copy(gifData: data, fileURL: url, to: board))
        let item = try #require(board.pasteboardItems?.first)
        #expect(item.data(forType: GIFClipboard.gifType) == data)
        #expect(item.string(forType: .fileURL) == url.absoluteString)
        #expect(GIFClipboard.gifType.rawValue == "com.compuserve.gif")
        let flattened = item.types.contains(.tiff) || item.types.contains(.png)
        #expect(!flattened, "no flattened still image is written")
    }
}
