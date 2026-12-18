import AppKit
import UniformTypeIdentifiers

/// Puts a GIF on the pasteboard so it keeps its animation wherever it is pasted.
///
/// One item carries two representations: the raw GIF bytes (`com.compuserve.gif`, read by chat apps and
/// browsers) and the file URL (read by Finder and by apps that attach files). An `NSImage` would be flattened
/// to a still frame, so it is never used.
public enum GIFClipboard {
    public static let gifType = NSPasteboard.PasteboardType(UTType.gif.identifier)

    @discardableResult
    public static func copy(gifData: Data, fileURL: URL, to pasteboard: NSPasteboard = .general) -> Bool {
        let item = NSPasteboardItem()
        item.setData(gifData, forType: gifType)
        item.setString(fileURL.absoluteString, forType: .fileURL)
        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }
}
