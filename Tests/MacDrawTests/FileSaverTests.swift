import XCTest
@testable import MacDraw

final class FileSaverTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacDrawTests-\(UUID().uuidString)", isDirectory: true)
        FileSaver.folderOverride = dir
    }

    override func tearDownWithError() throws {
        FileSaver.folderOverride = nil
        try? FileManager.default.removeItem(at: dir)
    }

    private func touch(_ name: String) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data().write(to: dir.appendingPathComponent(name))
    }

    func testMissingFolderStartsAtOne() {
        XCTAssertEqual(FileSaver.highestNumber(), 0)
        XCTAssertEqual(FileSaver.nextURL().lastPathComponent, "drawing-0001.png")
    }

    func testFileNamesArePadded() {
        XCTAssertEqual(FileSaver.url(for: 7).lastPathComponent, "drawing-0007.png")
        XCTAssertEqual(FileSaver.url(for: 12345).lastPathComponent, "drawing-12345.png")
    }

    func testHighestNumberIgnoresOtherFiles() throws {
        try touch("drawing-0003.png")
        try touch("DRAWING-0010.PNG")
        try touch("drawing-0099.jpg")
        try touch("drawing-abc.png")
        try touch("drawing-.png")
        try touch("notes.txt")
        try touch("my-drawing-0500.png")
        XCTAssertEqual(FileSaver.highestNumber(), 10)
    }

    func testNumbersAreNotReusedAfterDelete() throws {
        try touch("drawing-0005.png")
        XCTAssertEqual(FileSaver.nextURL().lastPathComponent, "drawing-0006.png")
    }

    func testQuickSaveCreatesFolderAndNumbersInOrder() throws {
        let first = try FileSaver.quickSave(Data([1]))
        let second = try FileSaver.quickSave(Data([2]))
        XCTAssertEqual(first.lastPathComponent, "drawing-0001.png")
        XCTAssertEqual(second.lastPathComponent, "drawing-0002.png")
        XCTAssertEqual(try Data(contentsOf: first), Data([1]))
        XCTAssertEqual(try Data(contentsOf: second), Data([2]))
    }

    func testQuickSaveNeverOverwrites() throws {
        try touch("drawing-0002.png")
        let saved = try FileSaver.quickSave(Data([9]))
        XCTAssertEqual(saved.lastPathComponent, "drawing-0003.png")
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("drawing-0002.png")), Data())
    }

    func testWriteTemporary() throws {
        let url = try FileSaver.writeTemporary(Data([4, 5]))
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertTrue(url.lastPathComponent.hasPrefix("drawing-"))
        XCTAssertEqual(url.pathExtension, "png")
        XCTAssertEqual(try Data(contentsOf: url), Data([4, 5]))
    }
}
