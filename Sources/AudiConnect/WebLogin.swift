//
//  WebLogin.swift
//  AudiConnect
//
//  Browser-based myAudi sign-in (Auth0 + PKCE).
//
//  Audi no longer accepts username/password sign-in for European and Canadian
//  accounts. Instead the user signs in on Audi's own page, which redirects to a
//  registered localhost callback carrying an authorization code. That code is
//  exchanged for tokens that work directly with the CARIAD and Audi GraphQL APIs.
//

import Foundation

/// Tokens issued by the myAudi web sign-in. Persist these (e.g. in the Keychain)
/// instead of the user's password.
public struct AudiConnectTokens: Codable, Sendable, Equatable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: Date

    public init(accessToken: String, refreshToken: String, expiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }

    var needsRefresh: Bool {
        expiresAt.timeIntervalSinceNow < 60
    }
}

/// A single sign-in attempt. Keep it until the callback arrives, then pass it to
/// ``AudiConnectWebLogin/exchange(callbackURL:for:urlSession:)``.
public struct AudiConnectWebLoginRequest: Sendable {
    /// The page to show the user.
    public let url: URL
    let state: String
    let codeVerifier: String
}

public enum AudiConnectWebLoginError: LocalizedError {
    case stateMismatch
    case missingAuthorizationCode
    case signInFailed(String)
    case missingRefreshToken
    case tokenRequestRejected(String)

    public var errorDescription: String? {
        switch self {
        case .stateMismatch:
            "The Audi sign-in response didn't match this request. Please try again."
        case .missingAuthorizationCode:
            "Audi didn't return a sign-in code. Please try again."
        case let .signInFailed(reason):
            "Audi sign-in failed: \(reason)"
        case .missingRefreshToken:
            "Audi didn't return a refresh token. Please try again."
        case let .tokenRequestRejected(reason):
            "Audi rejected the sign-in: \(reason)"
        }
    }
}

public enum AudiConnectWebLogin {

    /// The callback Audi redirects to after sign-in. Nothing listens on it; the
    /// host app intercepts the navigation (or the user copies the URL).
    public static let redirectURI = URL(string: "http://localhost:8080/myaudi-callback")!

    static let authorizationEndpoint = URL(string: "https://group.identity.vwgroup.io/authorize")!
    static let tokenEndpoint = URL(string: "https://group.identity.vwgroup.io/oauth/token")!
    static let audience = "https://api.cariad.com"
    static let scope = "openid profile offline_access"
    static let clientID = Constants.clientIDs[.standard]!

    /// Creates the sign-in page URL for a country (ISO code, e.g. "GB").
    public static func makeRequest(country: String, language: String = "en") throws -> AudiConnectWebLoginRequest {
        let codeVerifier = PKCE.generateCodeVerifier()
        let codeChallenge = try PKCE.codeChallenge(fromVerifier: codeVerifier)
        let state = PKCE.generateCodeVerifier()

        var components = URLComponents(url: authorizationEndpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "audience", value: audience),
            URLQueryItem(name: "redirect_uri", value: redirectURI.absoluteString),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scope),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "ui_locales", value: "\(language)-\(country.uppercased())"),
        ]
        guard let url = components.url else { throw FailedToConstructURLError() }
        return AudiConnectWebLoginRequest(url: url, state: state, codeVerifier: codeVerifier)
    }

    /// Whether a URL is the sign-in callback, for intercepting navigation.
    public static func isCallback(_ url: URL) -> Bool {
        url.host == redirectURI.host
            && url.port == redirectURI.port
            && url.path == redirectURI.path
    }

    /// Exchanges the callback URL for tokens.
    public static func exchange(
        callbackURL: URL,
        for request: AudiConnectWebLoginRequest,
        urlSession: URLSession = .shared
    ) async throws -> AudiConnectTokens {
        let items = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

        if let error = value("error") {
            throw AudiConnectWebLoginError.signInFailed(value("error_description") ?? error)
        }
        guard value("state") == request.state else { throw AudiConnectWebLoginError.stateMismatch }
        guard let code = value("code") else { throw AudiConnectWebLoginError.missingAuthorizationCode }

        let response = try await requestToken([
            "client_id": clientID,
            "grant_type": "authorization_code",
            "code": code,
            "code_verifier": request.codeVerifier,
            "redirect_uri": redirectURI.absoluteString,
        ], urlSession: urlSession)
        guard let refreshToken = response.refreshToken else { throw AudiConnectWebLoginError.missingRefreshToken }
        return AudiConnectTokens(
            accessToken: response.accessToken,
            refreshToken: refreshToken,
            expiresAt: Date().addingTimeInterval(response.expiresIn)
        )
    }

    static func refresh(_ tokens: AudiConnectTokens, urlSession: URLSession) async throws -> AudiConnectTokens {
        let response = try await requestToken([
            "client_id": clientID,
            "grant_type": "refresh_token",
            "refresh_token": tokens.refreshToken,
            "audience": audience,
            "scope": scope,
        ], urlSession: urlSession)
        return AudiConnectTokens(
            accessToken: response.accessToken,
            refreshToken: response.refreshToken ?? tokens.refreshToken,
            expiresAt: Date().addingTimeInterval(response.expiresIn)
        )
    }

    private struct TokenResponse: Decodable {
        let accessToken: String
        let refreshToken: String?
        let expiresIn: TimeInterval

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
            case expiresIn = "expires_in"
        }
    }

    private struct TokenErrorResponse: Decodable {
        let error: String?
        let errorDescription: String?

        enum CodingKeys: String, CodingKey {
            case error
            case errorDescription = "error_description"
        }
    }

    private static func requestToken(_ parameters: [String: String], urlSession: URLSession) async throws -> TokenResponse {
        var request = URLRequest(url: tokenEndpoint)
        request.httpMethod = "POST"
        request.allHTTPHeaderFields = [
            "Accept": "application/json",
            "Content-Type": "application/x-www-form-urlencoded",
            "User-Agent": Constants.webUserAgent,
        ]
        var body = URLComponents()
        body.queryItems = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = body.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
            .data(using: .utf8)

        let (data, _) = try await urlSession.data(for: request)
        if let response = try? decoder.decode(TokenResponse.self, from: data) {
            return response
        }
        let errorResponse = try? decoder.decode(TokenErrorResponse.self, from: data)
        throw AudiConnectWebLoginError.tokenRequestRejected(
            errorResponse?.errorDescription ?? errorResponse?.error ?? String(decoding: data, as: UTF8.self)
        )
    }
}

/// Holds web sign-in tokens for an ``AudiConnect`` instance and refreshes them.
final class WebSession: @unchecked Sendable {

    private(set) var tokens: AudiConnectTokens
    let country: String
    private let urlSession: URLSession
    private let onTokensRefreshed: (@Sendable (AudiConnectTokens) -> Void)?
    private var language: String?
    private var refreshTask: Task<AudiConnectTokens, Error>?

    init(
        tokens: AudiConnectTokens,
        country: String,
        urlSession: URLSession,
        onTokensRefreshed: (@Sendable (AudiConnectTokens) -> Void)?
    ) {
        self.tokens = tokens
        self.country = country.uppercased()
        self.urlSession = urlSession
        self.onTokensRefreshed = onTokensRefreshed
    }

    var isNorthAmerica: Bool { country == "US" }

    /// CARIAD vehicle API (used for vehicles and status).
    var cariadURL: URL {
        URL(string: "https://\(isNorthAmerica ? "na" : "emea").bff.cariad.digital")!
    }

    /// Audi GraphQL API host.
    var audiAPIURL: URL {
        URL(string: isNorthAmerica ? "https://app-api.my.aoa.audi.com" : "https://app-api.live-my.audi.com")!
    }

    func validAccessToken() async throws -> String {
        guard tokens.needsRefresh else { return tokens.accessToken }
        if let refreshTask {
            return try await refreshTask.value.accessToken
        }
        let current = tokens
        let urlSession = urlSession
        let task = Task { try await AudiConnectWebLogin.refresh(current, urlSession: urlSession) }
        refreshTask = task
        defer { refreshTask = nil }
        let refreshed = try await task.value
        tokens = refreshed
        onTokensRefreshed?(refreshed)
        return refreshed.accessToken
    }

    func resolvedLanguage() async -> String {
        if let language { return language }
        let markets: MarketsResponse? = try? await urlSession.object(
            from: Constants.marketURL.appending(path: "/markets")
        )
        let resolved = markets?.countries.countrySpecifications[country]?.defaultLanguage ?? "en"
        language = resolved
        return resolved
    }

    func headers(accessToken: String, appending extraHeaders: [String: String] = [:]) -> [String: String] {
        var headers = [
            "Accept": "application/json",
            "Accept-Charset": "utf-8",
            "User-Agent": Constants.webUserAgent,
            "X-App-Name": "myAudi",
            "X-App-Version": Constants.webAppVersion,
            "Authorization": "Bearer \(accessToken)",
        ]
        headers.merge(extraHeaders) { _, new in new }
        return headers
    }
}
