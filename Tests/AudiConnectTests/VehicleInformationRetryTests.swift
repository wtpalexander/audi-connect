import Foundation
import Testing
@testable import AudiConnect

/// Replays canned responses for the GraphQL endpoint, in order.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var responses: [(status: Int, body: String)] = []
    nonisolated(unsafe) static var requestCount = 0

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let index = min(Self.requestCount, Self.responses.count - 1)
        Self.requestCount += 1
        let stub = Self.responses[index]
        let response = HTTPURLResponse(url: request.url!, statusCode: stub.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(stub.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite(.serialized)
struct VehicleInformationRetryTests {

    // Captured from app-api.live-my.audi.com.
    static let coreDataError = """
    {"errors":[{"message":"Unable to fetch vehicle core data for given vin","path":["userVehicle","vehicle","core"]}],
     "data":{"userVehicle":{"vehicle":{"core":null,"classification":null,"media":null,"renderPictures":null}}}}
    """
    static let tokenExchangeError = """
    {"errors":[{"message":"client does not have access to the IDP for token exchange"}],"data":null}
    """
    static let success = """
    {"data":{"userVehicle":{"vehicle":{"core":{"modelYear":2018},"classification":{"modelRange":"s5"},
     "media":{"shortName":"Audi S5 Sportback","longName":"Audi S5 Sportback 3.0 TFSI quattro"},
     "renderPictures":[{"mediaType":"MS_MYP5","url":"https://example.com/small.png"},
                       {"mediaType":"MYAPN1NB","url":"https://example.com/side.png"}]}}}}
    """

    func makeClient() -> AudiConnect {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return AudiConnect(
            tokens: AudiConnectTokens(accessToken: "token", refreshToken: "refresh", expiresAt: .distantFuture),
            country: "GB",
            urlSession: URLSession(configuration: configuration)
        )
    }

    @Test func retriesUntilAudiReturnsTheVehicle() async throws {
        // The markets lookup (for the language) fails to decode and falls back to "en".
        StubURLProtocol.requestCount = 0
        StubURLProtocol.responses = [
            (200, "{}"),
            (200, Self.coreDataError),
            (401, Self.tokenExchangeError),
            (200, Self.success),
        ]

        let vehicle = try await makeClient().getVehicleInformation(vin: "WAUZZZ").data.userVehicle.vehicle

        #expect(vehicle.modelName == "Audi S5 Sportback")
        #expect(vehicle.imageURL == URL(string: "https://example.com/side.png"))
        #expect(StubURLProtocol.requestCount == 4)
    }
}
