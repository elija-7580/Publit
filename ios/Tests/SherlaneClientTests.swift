// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import Publit

/// Answers every request through `handler` (path without its leading slash, method, headers, body → status and body).
final class MockURLProtocol: URLProtocol {
    typealias Handler = (_ path: String, _ request: URLRequest) -> (status: Int, body: String)

    nonisolated(unsafe) static var handler: Handler?

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let path = request.url.map { String($0.path.drop(while: { $0 == "/" })) } ?? ""
        guard let handler = MockURLProtocol.handler, let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let answer = handler(path, request)
        let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// Counts what the mocked server saw. A reference type, so the handler's closure can write it.
private final class Recorder {
    var sessionsIssued = 0
    var stationCalls: [String?] = []
    var stationCallCount = 0
    var refreshCalls = 0
    var profileBearers: [String?] = []
}

/// Attests nothing: the server decides, as on a device with no App Attest.
private struct NoAttestation: AppAttesting {
    func result(nonce: String) async -> AppAttestResult { .none }
    func discardKey() async {}
}

final class SherlaneClientTests: XCTestCase {
    private let mapBase = URL(string: "https://map.example.test/")!
    private let apiBase = URL(string: "https://api.example.test/")!

    private func mockedSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    private struct Profile: Decodable, Equatable {
        let email: String
    }

    override func tearDown() {
        MockURLProtocol.handler = nil
        super.tearDown()
    }

    // MARK: 401 APP_SESSION_REQUIRED on the map: the session is dropped and the call is tried once more

    func testMapCallRetriesOnceWhenTheSessionIsRequired() async throws {
        let seen = Recorder()
        MockURLProtocol.handler = { path, request in
            switch path {
            case "app/session/nonce":
                return (200, #"{"nonce":"nonce-\#(seen.sessionsIssued + 1)"}"#)
            case "app/session":
                seen.sessionsIssued += 1
                return (200, #"{"accessToken":"session-\#(seen.sessionsIssued)","expiresInSeconds":3600}"#)
            case "stations":
                seen.stationCalls.append(request.value(forHTTPHeaderField: AppSession.headerName))
                if seen.stationCalls.count == 1 {
                    return (401, #"{"status":401,"code":"APP_SESSION_REQUIRED","title":"The app is not verified."}"#)
                }
                return (200, #"{"email":"ok@example.test"}"#)
            default:
                return (404, #"{"code":"NOT_FOUND"}"#)
            }
        }

        let appSession = AppSession(session: mockedSession(), secrets: MemorySecretStore(),
                                    attestation: NoAttestation(), baseURL: { self.mapBase })
        let client = TransitGraphClient(session: mockedSession(), appSession: appSession, baseURL: { self.mapBase })

        let profile: Profile = try await client.get("stations")

        XCTAssertEqual(profile, Profile(email: "ok@example.test"))
        XCTAssertEqual(seen.sessionsIssued, 2, "the refused session is replaced by a new one")
        XCTAssertEqual(seen.stationCalls, ["session-1", "session-2"])
    }

    func testMapCallDoesNotRetryMoreThanOnce() async {
        let seen = Recorder()
        MockURLProtocol.handler = { path, _ in
            switch path {
            case "app/session/nonce": return (200, #"{"nonce":"n"}"#)
            case "app/session": return (200, #"{"accessToken":"s","expiresInSeconds":3600}"#)
            default:
                seen.stationCallCount += 1
                return (401, #"{"code":"APP_SESSION_REQUIRED"}"#)
            }
        }
        let appSession = AppSession(session: mockedSession(), secrets: MemorySecretStore(),
                                    attestation: NoAttestation(), baseURL: { self.mapBase })
        let client = TransitGraphClient(session: mockedSession(), appSession: appSession, baseURL: { self.mapBase })

        do {
            let _: Profile = try await client.get("stations")
            XCTFail("a second refusal must be thrown")
        } catch let problem as ApiProblem {
            XCTAssertEqual(problem.status, 401)
            XCTAssertEqual(problem.code, "APP_SESSION_REQUIRED")
        } catch {
            XCTFail("unexpected error \(error)")
        }
        XCTAssertEqual(seen.stationCallCount, 2)
    }

    // MARK: Bearer refresh on the business API: once, then the call is tried again

    func testBusinessCallRefreshesTheBearerOnceAndKeepsTheRotatedPair() async throws {
        let secrets = MemorySecretStore()
        secrets.write(SherlaneTokens.Key.access, "old-access")
        secrets.write(SherlaneTokens.Key.refresh, "refresh-1")
        let seen = Recorder()
        MockURLProtocol.handler = { path, request in
            switch path {
            case "auth/refresh":
                seen.refreshCalls += 1
                return (200, #"{"accessToken":"new-access","refreshToken":"refresh-2"}"#)
            case "profile":
                let bearer = request.value(forHTTPHeaderField: "Authorization")
                seen.profileBearers.append(bearer)
                if bearer == "Bearer old-access" {
                    return (401, #"{"title":"Not signed in."}"#)
                }
                return (200, #"{"email":"rider@example.test"}"#)
            default:
                return (404, "{}")
            }
        }
        let tokens = SherlaneTokens(secrets: secrets, session: mockedSession(), baseURL: { self.apiBase })
        let client = SherlaneClient(session: mockedSession(), tokens: tokens, baseURL: { self.apiBase })

        let profile: Profile = try await client.get("profile")

        XCTAssertEqual(profile, Profile(email: "rider@example.test"))
        XCTAssertEqual(seen.refreshCalls, 1)
        XCTAssertEqual(seen.profileBearers, ["Bearer old-access", "Bearer new-access"])
        XCTAssertEqual(secrets.read(SherlaneTokens.Key.refresh), "refresh-2")
        XCTAssertEqual(secrets.read(SherlaneTokens.Key.access), "new-access")
    }

    func testRefusedRefreshEndsTheSessionAndThrowsTheRefusal() async {
        let secrets = MemorySecretStore()
        secrets.write(SherlaneTokens.Key.access, "old-access")
        secrets.write(SherlaneTokens.Key.refresh, "revoked")
        MockURLProtocol.handler = { path, _ in
            switch path {
            case "auth/refresh": return (401, #"{"code":"REFRESH_TOKEN_EXPIRED"}"#)
            default: return (401, #"{"title":"Not signed in."}"#)
            }
        }
        let tokens = SherlaneTokens(secrets: secrets, session: mockedSession(), baseURL: { self.apiBase })
        let client = SherlaneClient(session: mockedSession(), tokens: tokens, baseURL: { self.apiBase })

        do {
            let _: Profile = try await client.get("profile")
            XCTFail("a refused refresh must end the call")
        } catch let problem as ApiProblem {
            XCTAssertEqual(problem.status, 401)
        } catch {
            XCTFail("unexpected error \(error)")
        }
        XCTAssertNil(secrets.read(SherlaneTokens.Key.access))
        XCTAssertNil(secrets.read(SherlaneTokens.Key.refresh))
    }

    func testAnAnonymousCallCarriesNoBearerAndIsNotRefreshed() async {
        let secrets = MemorySecretStore()
        secrets.write(SherlaneTokens.Key.refresh, "refresh-1")
        let seen = Recorder()
        MockURLProtocol.handler = { path, _ in
            if path == "auth/refresh" { seen.refreshCalls += 1 }
            return (401, #"{"code":"INVALID_CREDENTIALS"}"#)
        }
        let tokens = SherlaneTokens(secrets: secrets, session: mockedSession(), baseURL: { self.apiBase })
        let client = SherlaneClient(session: mockedSession(), tokens: tokens, baseURL: { self.apiBase })

        do {
            let _: Profile = try await client.post("auth/login", body: ["email": "a@b.c"], authorized: false)
            XCTFail("the refusal must be thrown")
        } catch let problem as ApiProblem {
            XCTAssertEqual(problem.code, "INVALID_CREDENTIALS")
        } catch {
            XCTFail("unexpected error \(error)")
        }
        XCTAssertEqual(seen.refreshCalls, 0)
    }

    // MARK: ProblemDetails decoding

    func testProblemDetailsDecodeCodeAndTitle() {
        let body = Data(#"{"status":404,"title":"Station not found","code":"STATION_NOT_FOUND","traceId":"abc"}"#.utf8)
        let problem = ApiProblem.decode(status: 404, data: body)
        XCTAssertEqual(problem, ApiProblem(status: 404, code: "STATION_NOT_FOUND", title: "Station not found", traceId: "abc"))
    }

    func testProblemDetailsWithoutAJsonBodyHaveNoCode() {
        let problem = ApiProblem.decode(status: 502, data: Data("<html>bad gateway</html>".utf8))
        XCTAssertEqual(problem, ApiProblem(status: 502, code: nil, title: nil))
    }

    // MARK: Addresses

    func testConfiguredAddressesMustBeCompleteHttpsAddresses() {
        XCTAssertNil(AppConfig.parse(nil))
        XCTAssertNil(AppConfig.parse(""))
        XCTAssertNil(AppConfig.parse("$(MAP_BASE_URL)"), "an unexpanded build setting falls back")
        XCTAssertNil(AppConfig.parse("http://insecure.example.test/"))
        XCTAssertEqual(AppConfig.parse("https://api.example.test")?.absoluteString, "https://api.example.test/")
        XCTAssertEqual(AppConfig.parse("https://api.example.test/v1/")?.absoluteString, "https://api.example.test/v1/")
    }
}
