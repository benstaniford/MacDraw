import Foundation

/// Saves drawings to ~/GraphicsTab as drawing-0001.png, drawing-0002.png, …
enum FileSaver {
    static let prefix = "drawing-"

    /// Tests point this at a temporary folder so they never touch ~/GraphicsTab.
    static var folderOverride: URL?

    static var folder: URL {
        folderOverride ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("GraphicsTab", isDirectory: true)
    }

    static func ensureFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// Highest number used by an existing drawing-NNNN.png, or 0. Numbers are never reused below
    /// it, so deleting an old file can't cause a clash.
    static func highestNumber() -> Int {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        var best = 0
        for name in names {
            let lower = name.lowercased()
            guard lower.hasPrefix(prefix), lower.hasSuffix(".png") else { continue }
            let digits = lower.dropFirst(prefix.count).dropLast(4)
            guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let n = Int(digits) else { continue }
            best = max(best, n)
        }
        return best
    }

    static func url(for number: Int) -> URL {
        folder.appendingPathComponent(prefix + String(format: "%04d", number) + ".png")
    }

    static func nextURL() -> URL {
        url(for: highestNumber() + 1)
    }

    /// Writes to the next free number without ever overwriting an existing file.
    static func quickSave(_ data: Data) throws -> URL {
        try ensureFolder()
        var n = highestNumber() + 1
        for _ in 0..<1000 {
            let target = url(for: n)
            if FileManager.default.fileExists(atPath: target.path) {
                n += 1
                continue
            }
            do {
                try data.write(to: target, options: .withoutOverwriting)
                return target
            } catch {
                // Lost a race with another writer: try the next number.
                if FileManager.default.fileExists(atPath: target.path) {
                    n += 1
                    continue
                }
                throw error
            }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    /// A throwaway copy for drag and drop, so apps that want a file (Teams) get one.
    static func writeTemporary(_ data: Data) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("MacDraw", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        let target = dir.appendingPathComponent("drawing-\(f.string(from: Date())).png")
        try data.write(to: target, options: .atomic)
        return target
    }
}
