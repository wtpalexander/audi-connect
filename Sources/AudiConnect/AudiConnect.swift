
import Foundation

public final class AudiConnect: @unchecked Sendable {
    
    private let auth: Auth?
    private let webSession: WebSession?
    private let urlSession: URLSession
    private let isDebugLoggingEnabled: Bool

    private var vehicleURLs: [VIN: FillRegion] = [:]

    /// Creates a client from tokens obtained with ``AudiConnectWebLogin``.
    ///
    /// This is the only sign-in Audi accepts for European and Canadian accounts.
    /// `onTokensRefreshed` is called whenever the tokens are refreshed, so they can be persisted.
    public init(
        tokens: AudiConnectTokens,
        country: String,
        urlSession: URLSession = .shared,
        isDebugLoggingEnabled: Bool = false,
        onTokensRefreshed: (@Sendable (AudiConnectTokens) -> Void)? = nil
    ) {
        self.auth = nil
        self.webSession = WebSession(
            tokens: tokens,
            country: country,
            urlSession: urlSession,
            onTokensRefreshed: onTokensRefreshed
        )
        self.urlSession = urlSession
        self.isDebugLoggingEnabled = isDebugLoggingEnabled
    }

    /// The current web sign-in tokens, if this client was created from tokens.
    public var tokens: AudiConnectTokens? { webSession?.tokens }

    /// Creates a client that signs in with a username and password.
    ///
    /// Audi no longer accepts this for European and Canadian accounts; use
    /// ``init(tokens:country:urlSession:isDebugLoggingEnabled:onTokensRefreshed:)`` there.
    public init(
        username: String,
        password: String,
        country: String,
        model: Model,
        urlSession: URLSession = .shared,
        isDebugLoggingEnabled: Bool = false
    ) {
        self.auth = Auth(
            username: username,
            password: password,
            country: country,
            model: model,
            urlSession: urlSession,
            isDebugLoggingEnabled: isDebugLoggingEnabled
        )
        self.webSession = nil
        self.urlSession = urlSession
        self.isDebugLoggingEnabled = isDebugLoggingEnabled
    }
    
    public func getVehicles() async throws -> [VehiclesResponse.Vehicle] {
        let context = try await requestContext(tokenType: .idk)
        var request = URLRequest(url: context.cariadURL.appending(path: "vehicle/v2/vehicles"))
        request.allHTTPHeaderFields = context.headers
        let vehicles: VehiclesResponse = try await urlSession.object(for: request, isDebugLoggingEnabled: isDebugLoggingEnabled)
        return vehicles.data
    }
    
    public func getVehicleInformation(vin: String) async throws -> VehicleInformationResponse {
        let context = try await requestContext(tokenType: .audi) { language, country in
            [
                "Accept-Language": "\(language)-\(country)",
                "Content-Type": "application/json",
                "X-User-Country": country,
            ]
        }
        
        struct Body: Encodable {
            let query: String
            let variables: [String: String]
        }
        let data = Body(
            query: "query ($vin: String!) {userVehicle(vehicleCoreId: $vin) {vehicle {core {modelYear} classification {modelRange} media {shortName longName} renderPictures(mediaTypes: \"MYAPN1NB\") { mediaType url}}}}",
            variables: ["vin": vin]
        )
        
        var request = URLRequest(url: context.audiAPIURL.appending(path: "vgql/v1/graphql"))
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(data)
        request.allHTTPHeaderFields = context.headers
        return try await urlSession.object(for: request, isDebugLoggingEnabled: isDebugLoggingEnabled)
    }
    
    public func getVehicleStatus(vin: String) async throws -> VehicleStatusResponse {
        let context = try await requestContext(tokenType: .idk)
        let headers = context.headers
        guard var capabilitiesURLComponents = URLComponents(url: context.cariadURL, resolvingAgainstBaseURL: false) else {
            throw FailedToConstructURLError()
        }
        capabilitiesURLComponents.path = "/vehicle/v1/vehicles/\(vin)/selectivestatus"
        capabilitiesURLComponents.queryItems = [
            URLQueryItem(name: "jobs", value: "userCapabilities")
        ]
        guard let capabilitiesURL = capabilitiesURLComponents.url else {
            throw FailedToConstructURLError()
        }
        var capabilitiesRequest = URLRequest(url: capabilitiesURL)
        capabilitiesRequest.allHTTPHeaderFields = headers
        let capabilitiesResponse: CapabilitiesResponse = try await urlSession.object(for: capabilitiesRequest, isDebugLoggingEnabled: isDebugLoggingEnabled)
        
        let statusJobs = capabilitiesResponse.userCapabilities.capabilitiesStatus.value
            .map(\.id)
            .joined(separator: ",")
        
        guard var statusURLComponents = URLComponents(url: context.cariadURL, resolvingAgainstBaseURL: false) else {
            throw FailedToConstructURLError()
        }
        statusURLComponents.path = "/vehicle/v1/vehicles/\(vin)/selectivestatus"
        statusURLComponents.queryItems = [
            URLQueryItem(name: "jobs", value: statusJobs)
        ]
        guard let capabilitiesURL = statusURLComponents.url else {
            throw FailedToConstructURLError()
        }
        var statusRequest = URLRequest(url: capabilitiesURL)
        statusRequest.allHTTPHeaderFields = headers
        return try await urlSession.object(for: statusRequest, isDebugLoggingEnabled: isDebugLoggingEnabled)
    }
}

private extension AudiConnect {

    struct RequestContext {
        let cariadURL: URL
        let audiAPIURL: URL
        let headers: [String: String]
    }

    /// Signs in if needed and returns the base URLs and headers for a request,
    /// for whichever sign-in this client uses.
    func requestContext(
        tokenType: TokenType,
        extraHeaders: (_ language: String, _ country: String) -> [String: String] = { _, _ in [:] }
    ) async throws -> RequestContext {
        if let webSession {
            let accessToken = try await webSession.validAccessToken()
            let language = await webSession.resolvedLanguage()
            return RequestContext(
                cariadURL: webSession.cariadURL,
                audiAPIURL: webSession.audiAPIURL,
                headers: webSession.headers(
                    accessToken: accessToken,
                    appending: extraHeaders(language, webSession.country)
                )
            )
        }
        guard let auth else { throw ConfigurationMissingError() }
        try await auth.loginIfRequired()
        let configuration = try auth.getConfiguration()
        return RequestContext(
            cariadURL: configuration.mdkURL,
            audiAPIURL: configuration.baseURL,
            headers: auth.headers(
                tokenType: tokenType,
                appending: extraHeaders(configuration.language, configuration.country)
            )
        )
    }
    
    func createVehicleURL(vin: String) async throws -> FillRegion {
        if let urls = vehicleURLs[vin] {
            return urls
        }
        
        var urlRaw = "https://msg.volkswagen.de/fs-car"
        var urlSetterRaw = "https://mal-1a.prd.ece.vwg-connect.com/api"
        guard let urlSetter = URL(string: urlSetterRaw) else {
            throw FailedToConstructURLError()
        }
        var request = URLRequest(url: urlSetter.appending(path: "cs/vds/v1/vehicles/\(vin)/homeRegion"))
        request.allHTTPHeaderFields = auth?.headers(tokenType: .mbb)
        let homeRegion: HomeRegionResponse = try await urlSession.object(for: request)
        let vehicleURL = homeRegion.homeRegion.baseURL
        
        if vehicleURL != urlSetterRaw {
            urlRaw = vehicleURL
                .replacingOccurrences(of: "mal-", with: "fal-")
                .replacingOccurrences(of: "/api", with: "/fs-car")
            urlSetterRaw = vehicleURL
        }
        guard let url = URL(string: urlRaw), let urlSetter = URL(string: urlSetterRaw) else {
            throw FailedToConstructURLError()
        }
        vehicleURLs[vin] = (url, urlSetter)
        return (url, urlSetter)
    }
}

private extension Auth {
    func getConfiguration() throws -> Configuration {
        guard let configuration else {
            throw ConfigurationMissingError()
        }
        return configuration
    }
}

public struct VehicleData: Codable {
    
}

typealias VIN = String

typealias FillRegion = (url: URL, urlSetter: URL)
