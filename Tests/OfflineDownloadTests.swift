// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

#if canImport(Compression)
import XCTest
@testable import Publit

/// The way from a downloaded file to a timetable on the phone. Not in the Linux tests: Apple's Compression unpacks.
final class OfflineDownloadTests: XCTestCase {
    /// 20,000 times "Publit timetable ", packed by Python's zlib like the published files (raw DEFLATE).
    private let packed = Data(base64Encoded: "7cgxDQAgDAAwK0iaBZZwLIFv+McHac/GzV09us7qmXuNEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCPFDPA==")!
    private let size = 340000
    private let sha256 = "e28fbf74a7549424a387a2827ade7e3be4f5b93766069e4b3012a6e6e60650fa"

    private func file(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try data.write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testUnpacksWhatTheWeeklyBuildPacks() throws {
        let out = try OfflineUnpacker.unpack(file(packed), size: size, sha256: sha256)
        defer { try? FileManager.default.removeItem(at: out) }
        XCTAssertEqual(try Data(contentsOf: out), Data(String(repeating: "Publit timetable ", count: 20_000).utf8))
    }

    func testRefusesAnythingElse() throws {
        XCTAssertThrowsError(try OfflineUnpacker.unpack(file(packed.prefix(packed.count / 2)), size: size, sha256: sha256), "half a file")
        XCTAssertThrowsError(try OfflineUnpacker.unpack(file(packed), size: size - 1, sha256: sha256), "more than announced")
        XCTAssertThrowsError(try OfflineUnpacker.unpack(file(packed), size: size, sha256: String(repeating: "0", count: 64)), "another file")
        XCTAssertThrowsError(try OfflineUnpacker.unpack(file(Data("<html>".utf8)), size: size, sha256: sha256), "an error page")
    }

    /// Settings → search: found by what people type, and on the first page.
    func testSettingsFindOfflineTimetables() {
        XCTAssertTrue(SettingsCategory.offline.isShown)
        for words in ["offline", "download timetables"] {
            XCTAssertEqual(SettingsCategory.search(words) { $0 }.first?.category, .offline, words)
        }
    }
}
#endif
