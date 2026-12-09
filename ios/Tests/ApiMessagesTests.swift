// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import Publit

/// A failed call reads as the MAUI app's `ApiMessageMapper` read it (owner, 2026-12-09).
final class ApiMessagesTests: XCTestCase {
    private var generic: String { L10n.t("Something went wrong. Please try again.") }
    private var network: String { L10n.t("Can't reach the server. Check your connection and try again.") }

    func testAKnownCodeIsItsSentence() {
        XCTAssertEqual(ApiMessages.text(code: "INVALID_CREDENTIALS", fallback: "Wrong"), L10n.t("Invalid credentials."))
        let problem = ApiProblem(status: 409, code: "EMAIL_ALREADY_IN_USE", title: "Email already in use.")
        XCTAssertEqual(ApiMessages.text(for: problem), L10n.t("Email already in use"))
    }

    func testAnUnknownCodeShowsTheServersHumanTitle() {
        let problem = ApiProblem(status: 400, code: "SOMETHING_NEW", title: "This seat is no longer free.")
        XCTAssertEqual(ApiMessages.text(for: problem), "This seat is no longer free.")
    }

    func testACodeShapedTitleIsNeverShown() {
        XCTAssertEqual(ApiMessages.text(code: nil, fallback: "INVALID_CREDENTIALS_V2"), generic)
        XCTAssertEqual(ApiMessages.text(for: ApiProblem(status: 400, code: "SOMETHING_NEW", title: "SOMETHING_NEW")), generic)
        XCTAssertEqual(ApiMessages.text(code: nil, fallback: "   "), generic)
        XCTAssertEqual(ApiMessages.text(code: nil, fallback: nil), generic)
        XCTAssertTrue(ApiMessages.isCodeShaped("A1_B"))
        XCTAssertFalse(ApiMessages.isCodeShaped("Not found"))
        XCTAssertFalse(ApiMessages.isCodeShaped("_A"))
    }

    func testInternalErrorIsTheGenericSentenceAndNeverTheTraceId() {
        let problem = ApiProblem(status: 500, code: "INTERNAL_ERROR", title: "An unexpected error occurred.",
                                 detail: "Reference 00-abc-01", traceId: "00-abc-01")
        XCTAssertEqual(ApiMessages.text(for: problem), generic)
    }

    func testATransportFailureIsTheNetworkSentence() {
        XCTAssertEqual(ApiMessages.text(for: URLError(.notConnectedToInternet)), network)
        XCTAssertEqual(ApiMessages.text(for: URLError(.timedOut)), network)
        XCTAssertEqual(ApiMessages.text(for: ApiProblem(status: 0, code: ApiProblem.networkCode, title: nil,
                                                        detail: "The Internet connection appears to be offline.")), network)
        XCTAssertEqual(ApiMessages.code(of: URLError(.cannotFindHost)), "NETWORK_UNREACHABLE")
    }

    func testACancellationShowsNothing() {
        XCTAssertNil(ApiMessages.message(for: CancellationError()))
        XCTAssertNil(ApiMessages.message(for: URLError(.cancelled)))
        XCTAssertTrue(ApiMessages.isCancellation(URLError(.cancelled)))
        XCTAssertFalse(ApiMessages.isTransportFailure(URLError(.cancelled)))
    }

    func testAScreenWithItsOwnWordingKeepsItUnlessTheCodeIsKnown() {
        let own = "Couldn't save this usual route."
        XCTAssertEqual(ApiMessages.textOr(code: "USUAL_ROUTE_LIMIT", screenGeneric: own), L10n.t("You can keep up to 10 usual routes"))
        XCTAssertEqual(ApiMessages.textOr(code: "SOMETHING_NEW", screenGeneric: own), own)
        XCTAssertEqual(ApiMessages.textOr(for: ApiProblem(status: 400, code: nil, title: "Server English"), screenGeneric: own), own)
        XCTAssertEqual(ApiMessages.textOr(for: URLError(.timedOut), screenGeneric: own), network)
    }

    func testAnUnknownSystemErrorIsTheGenericSentence() {
        struct Opaque: Error {}
        XCTAssertEqual(ApiMessages.text(for: Opaque()), generic)
        XCTAssertEqual(ApiMessages.text(for: APIError(message: "Routing does not cover this place yet.")),
                       "Routing does not cover this place yet.")
    }

    func testTheMapsProblemsFollowTheSameRule() {
        XCTAssertEqual(TransitGraphMapping.error(for: ApiProblem(status: 0, code: ApiProblem.networkCode, title: nil)).message, network)
        XCTAssertEqual(TransitGraphMapping.error(for: ApiProblem(status: 500, code: "INTERNAL_ERROR", title: "Oops")).message, generic)
        XCTAssertEqual(TransitGraphMapping.error(for: ApiProblem(status: 418, code: nil, title: "TEAPOT")).message, generic)
    }

    // MARK: Reading the body as Ballast's ProblemReader does

    func testTheTitleFallsBackToMessageThenError() {
        let message = ApiProblem.decode(status: 400, data: Data(#"{"message":"Bad date."}"#.utf8))
        XCTAssertEqual(message.title, "Bad date.")
        XCTAssertNil(message.code)
        let error = ApiProblem.decode(status: 400, data: Data(#"{"error":"Bad time."}"#.utf8))
        XCTAssertEqual(error.title, "Bad time.")
    }

    func testABareJsonStringIsTheTitleAndNeverACode() {
        let problem = ApiProblem.decode(status: 400, data: Data(#""INVALID_CREDENTIALS""#.utf8))
        XCTAssertNil(problem.code)
        XCTAssertEqual(problem.title, "INVALID_CREDENTIALS")
        XCTAssertEqual(ApiMessages.text(for: problem), generic)
    }

    func testDetailAndTraceIdAreReadButNotShown() {
        let body = #"{"code":"SOMETHING_NEW","title":"Seat taken.","detail":"Reference x","traceId":"t-1"}"#
        let problem = ApiProblem.decode(status: 409, data: Data(body.utf8))
        XCTAssertEqual(problem.detail, "Reference x")
        XCTAssertEqual(problem.traceId, "t-1")
        XCTAssertEqual(ApiMessages.text(for: problem), "Seat taken.")
    }
}
