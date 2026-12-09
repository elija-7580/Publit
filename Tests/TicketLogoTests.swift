import Foundation
import XCTest
@testable import Publit

/// Logo files in the store, code formats and regions.
final class TicketLogoTests: XCTestCase {
    func testWalletTakesOnlyItsFourFormats() {
        XCTAssertTrue(TicketPass.Barcode(format: .qr, message: "A").walletReady)
        XCTAssertTrue(TicketPass.Barcode(format: .code128, message: "A").walletReady)
        XCTAssertFalse(TicketPass.Barcode(format: .dataMatrix, message: "A").walletReady)
        XCTAssertFalse(TicketPass.Barcode(format: .ean13, message: "4006381333931").walletReady)
        XCTAssertTrue(TicketPass.Barcode.Format.ean13.isLinear)
        XCTAssertFalse(TicketPass.Barcode.Format.ean13.canRedraw)
        XCTAssertTrue(TicketPass.Barcode.Format.dataMatrix.isSquare)
    }

    func testWalletRefusesCodesItCannotShow() throws {
        let config = try XCTUnwrap(WalletPassConfig(passTypeIdentifier: "pass.test", teamIdentifier: "ABCDE12345",
                                                    signerURL: "https://example.com/sign"))
        var pass = TicketPass(title: "T", barcode: .init(format: .ean13, message: "4006381333931"))
        XCTAssertThrowsError(try WalletPassBuilder.pass(for: pass, config: config))
        pass.barcode = .init(format: .aztec, message: "A")
        XCTAssertNoThrow(try WalletPassBuilder.pass(for: pass, config: config))
    }

    func testRegionKeepsAQuietZoneInsideThePage() {
        let r = TicketPass.Barcode.Region(x: 0.02, y: 0.5, width: 0.5, height: 0.1).padded()
        XCTAssertEqual(r.x, 0, accuracy: 1e-9)
        XCTAssertEqual(r.y, 0.488, accuracy: 1e-9)
        XCTAssertEqual(r.x + r.width, 0.58, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(r.y + r.height, 1)
    }

    func testOldPassesWithoutLogoOrRegionStillLoad() throws {
        let json = #"{"id":"p","title":"Old","category":"single","symbol":"train","style":{"background":"D70015"},"barcode":{"format":"qr","message":"X"},"createdAt":0,"updatedAt":0}"#
        let pass = try JSONDecoder().decode(TicketPass.self, from: Data(json.utf8))
        XCTAssertNil(pass.logo)
        XCTAssertNil(pass.barcode?.region)
        XCTAssertEqual(pass.barcode?.format, .qr)
    }
}

@MainActor
final class PassLogoStoreTests: XCTestCase {
    func testLogoIsStoredReplacedAndRemovedWithThePass() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("logos-\(UUID().uuidString)", isDirectory: true)
        let store = PassStore(directory: dir)
        let legacy = TicketPass(title: "T", legacyId: "old-1")
        store.insert(legacy)
        XCTAssertEqual(store.pass(linkedTo: "old-1")?.id, legacy.id)
        XCTAssertEqual(store.pass(linkedTo: legacy.id)?.id, legacy.id)
        store.setLogo(Data([1, 2]), source: "Wikimedia Commons: X.svg", for: legacy.id)
        let first = try XCTUnwrap(store.logoURL(XCTUnwrap(store.pass(legacy.id))))
        XCTAssertEqual(try Data(contentsOf: first), Data([1, 2]))
        XCTAssertEqual(store.pass(legacy.id)?.logo?.source, "Wikimedia Commons: X.svg")
        store.setLogo(nil, source: nil, for: legacy.id)
        XCTAssertNil(store.pass(legacy.id)?.logo)
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.path))
        store.setLogo(Data([3]), source: nil, for: legacy.id)
        let second = try XCTUnwrap(store.logoURL(XCTUnwrap(store.pass(legacy.id))))
        store.remove(legacy.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: second.path))
    }
}
