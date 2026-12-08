// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import AuthenticationServices
import AVFoundation
import CodeScanner
import NextcloudKit
import SwiftUI

///
/// Drives the Login Flow v2 for ``ServerAddressView``.
///
/// The flow is identical across all consuming apps, so it lives in the package: check the server
/// status, request the login flow, present its web page, and poll until the server grants an app
/// password. The consumer only provides ``AddAccountContextHandler`` to persist the resulting credentials.
///
/// When the server asks for a client certificate, the model offers importing one and retries the step that failed.
///
@MainActor
@Observable
final class LoginFlowModel: QRCodeParsing, URLSanitizing {
    private let userAgent: String?
    private let configuration: LoginFlowConfiguration
    private let addAccount: AddAccountContextHandler

    /// Presents client certificates during the login, and stores imported ones.
    let clientIdentityStore: NKClientIdentityStore?

    convenience init(userAgent: String?,
                     configuration: LoginFlowConfiguration = LoginFlowConfiguration(),
                     clientIdentityStore: NKClientIdentityStore? = NextcloudKit.shared.nkCommonInstance.clientIdentityStore,
                     addAccount: @escaping AddAccountHandler) {
        self.init(userAgent: userAgent, configuration: configuration, clientIdentityStore: clientIdentityStore) { host, name, password, _ in
            try await addAccount(host, name, password)
        }
    }

    init(userAgent: String?,
         configuration: LoginFlowConfiguration = LoginFlowConfiguration(),
         clientIdentityStore: NKClientIdentityStore? = NextcloudKit.shared.nkCommonInstance.clientIdentityStore,
         addAccount: @escaping AddAccountContextHandler) {
        self.userAgent = userAgent
        self.configuration = configuration
        self.clientIdentityStore = clientIdentityStore
        self.addAccount = addAccount
        self.enteredServerAddress = configuration.initialServerAddress ?? ""
    }

    // MARK: - State observed by the view

    /// The unsanitized user input.
    var enteredServerAddress: String

    /// Message to display in case of error.
    var errorMessage: String?

    /// Whether the error alert offers to open the system settings.
    var alertOffersSettings = false

    /// The certificate import the error alert offers after the server refused access.
    var alertClientCertificateImport: ClientCertificateImportRequest?

    /// Whether an activity currently requires disabling the user interface.
    var isActive = false

    /// Whether the account is being added, after which the login can no longer be cancelled.
    var isAddingAccount = false

    /// State toggle for presenting the error alert.
    var isPresentingAlert = false

    /// State toggle for presenting the login page, where ``loginPagePresentation`` says.
    var isPresentingLoginPage = false

    /// Where the login page is shown: in the browser, or in the app when a client certificate is bound to its host.
    var loginPagePresentation: LoginPagePresentation = .browser

    /// The login page shown in the app.
    var loginWebPage: WebLoginModel?

    /// Asks the user to import a client certificate.
    var clientCertificateImport: ClientCertificateImportRequest?

    /// Whether the user can import a client certificate during the login.
    var canImportClientCertificate: Bool {
        configuration.offersClientCertificateImport && clientIdentityStore != nil
    }

    /// An import request waiting for the scanner or the login page to close.
    private var pendingClientCertificateImport: ClientCertificateImportRequest?

    /// The import request whose sheet is open, handled once it has closed.
    private var openClientCertificateImport: ClientCertificateImportRequest?

    private var importedClientIdentity: NKClientIdentity?

    /// The client certificate imported during this login, presented to ``loginHosts``.
    private var importedClientIdentityFingerprint: String?

    /// The hosts this login went through: the entered address, the login page, the poll endpoint and the account's server.
    private var loginHosts: [URL] = []

    /// The host a certificate was just imported for; another certificate error there ends the login instead of asking again.
    private var hostRetriedWithImport: URL?

    /// What follows once the login page in the app has closed.

    /// State toggle for presenting the QR code scanner, which stays open while a scanned code logs in.
    var isPresentingCodeScanner = false

    /// An error of the QR code scanner, shown by the login view once the scanner has closed.
    private var codeScannerError: (message: String?, offersSettings: Bool, clientCertificateImport: ClientCertificateImportRequest?)?

    /// The login address acquired from the server through the login flow API.
    var loginAddress: URL?

    private var loginTask: Task<Void, Never>?

    /// Matches the lifetime of a login flow token on the server.
    private static let pollingTimeout: Duration = .seconds(20 * 60)

    // MARK: - Login flow

    ///
    /// Sanitize the entered server address and start the login flow.
    ///
    func logIn() {
        guard enteredServerAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            return
        }

        guard let sanitizedServerAddress = sanitize(enteredServerAddress, upgradingInsecureHTTP: configuration.upgradesInsecureHTTP) else {
            present(error: String(localized: "The entered server address is invalid.", bundle: .module, comment: "This is an error message."))
            return
        }

        enteredServerAddress = sanitizedServerAddress.absoluteString
        startNewLoginAttempt()
        start(serverURL: sanitizedServerAddress)
    }

    ///
    /// Check the server, request the login flow, present its web page and begin polling.
    ///
    func start(serverURL: URL) {
        loginTask?.cancel()
        isActive = true
        addLoginHosts([serverURL])

        loginTask = Task {
            let options = NKRequestOptions(customUserAgent: userAgent)

            let (_, statusResult) = await NextcloudKit.shared.getServerStatusAsync(serverUrl: serverURL.absoluteString, options: options)

            guard Task.isCancelled == false else { return }

            if case .failure(let error) = statusResult {
                if requestClientCertificate(for: error, host: serverURL, retry: .start(serverURL)) {
                    return
                }

                await recover(from: error, serverURL: serverURL)
                return
            }

            do {
                let (endpoint, login, token) = try await NextcloudKit.shared.getLoginFlowV2(serverUrl: serverURL.absoluteString, options: options)

                guard Task.isCancelled == false else { return }

                addLoginHosts([login, endpoint])
                showLoginPage(login)

                await poll(token: token, endpoint: endpoint, serverURL: serverURL, options: options)
            } catch {
                guard Task.isCancelled == false else { return }

                if let error = error as? NKError, requestClientCertificate(for: error, host: serverURL, retry: .start(serverURL)) {
                    return
                }

                endLogin(error, host: serverURL, retry: .start(serverURL))
            }
        }
    }

    private func recover(from error: NKError, serverURL: URL) async {
        nkLog(error: "Login server check failed: \(error.logDescription)")

        let recovery = await configuration.onServerError?(error, serverURL) ?? .presentError

        // The user may have cancelled while the host was asking how to recover.
        guard Task.isCancelled == false else { return }

        switch recovery {
        case .retry(let url):
            enteredServerAddress = url.absoluteString
            start(serverURL: url)
        case .cancel:
            cancel()
        case .presentError:
            endLogin(error, host: serverURL, retry: .start(serverURL))
        }
    }

    private func poll(token: String, endpoint: URL, serverURL: URL, options: NKRequestOptions) async {
        let deadline = ContinuousClock.now + Self.pollingTimeout

        while Task.isCancelled == false {
            guard ContinuousClock.now < deadline else {
                cancel()
                present(error: String(localized: "The login timed out. Please try again.", bundle: .module, comment: "Error message when the user did not finish the login in the browser in time."))
                return
            }

            let result = await NextcloudKit.shared.getLoginFlowV2PollAsync(token: token, endpoint: endpoint.absoluteString, options: options)

            guard Task.isCancelled == false else { return }

            if result.error == .success,
               let server = result.server, let host = URL(string: server),
               let loginName = result.loginName,
               let appPassword = result.appPassword {
                addLoginHosts([host])
                complete(host: host, name: loginName, password: appPassword)
                return
            }

            // HTTP 404 means the flow is still pending, as do network blips while the user is in the browser.
            let isPending = result.error == .success || result.responseData?.response?.statusCode == 404 || LoginPollingPolicy.isTransient(result.error)

            if isPending == false {
                if requestClientCertificate(for: result.error, host: serverURL, retry: .start(serverURL)) {
                    return
                }

                endLogin(result.error, host: serverURL, retry: .start(serverURL))
                return
            }

            try? await Task.sleep(for: .seconds(1))
        }
    }

    ///
    /// Show the login page in the app when a client certificate is bound to its host, which the browser couldn't present. Otherwise in the browser.
    ///
    private func showLoginPage(_ url: URL) {
        loginAddress = url

        if clientIdentityStore?.identity(for: url) != nil {
            loginPagePresentation = .webView
            loginWebPage = makeLoginWebPage(url)
        } else {
            loginPagePresentation = .browser
        }

        isPresentingLoginPage = true
    }

    private func makeLoginWebPage(_ url: URL) -> WebLoginModel {
        let store = clientIdentityStore
        let serverTrustEvaluator = configuration.serverTrustEvaluator

        // Safari's user agent, since identity providers may refuse web views.
        return WebLoginModel(url: url, callbackScheme: configuration.loginURLScheme, userAgent: nil, sendsAPIHeader: false) { challenge in
            Self.answer(challenge, store: store, serverTrustEvaluator: serverTrustEvaluator)
        } onCallback: { [weak self] callbackURL in
            self?.loginWebPageDidReachCallback(callbackURL)
        }
    }

    ///
    /// Answers a challenge of the login page: client certificates by their host, untrusted server certificates by the host app.
    ///
    nonisolated static func answer(_ challenge: URLAuthenticationChallenge,
                                   store: NKClientIdentityStore?,
                                   serverTrustEvaluator: (@Sendable (SecTrust, String) -> Bool)?) -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        let space = challenge.protectionSpace

        switch space.authenticationMethod {
        case NSURLAuthenticationMethodClientCertificate:
            guard let store else { return (.performDefaultHandling, nil) }

            let resolution = store.resolve(challenge, account: nil)

            return (resolution.disposition, resolution.credential)

        case NSURLAuthenticationMethodServerTrust:
            guard let trust = space.serverTrust, let serverTrustEvaluator, SecTrustEvaluateWithError(trust, nil) == false, serverTrustEvaluator(trust, space.host) else {
                return (.performDefaultHandling, nil)
            }

            return (.useCredential, URLCredential(trust: trust))

        default:
            return (.performDefaultHandling, nil)
        }
    }

    private func loginWebPageDidReachCallback(_ callbackURL: URL) {
        guard isPresentingLoginPage, let credentials = try? parseLoginCallback(callbackURL, scheme: configuration.loginURLScheme) else { return }

        loginTask?.cancel()
        complete(host: credentials.host, name: credentials.user, password: credentials.password)
    }

    ///
    /// Continue once the login page in the app has closed: with an import, or by ending the login the user closed.
    ///
    func loginWebPageDidClose() {
        if presentPendingClientCertificateImport() {
            return
        }

        if isPresentingLoginPage {
            cancel()
        }
    }

    ///
    /// Continue once the browser has closed, with an import that was waiting for it.
    ///
    func browserLoginPageDidClose() {
        _ = presentPendingClientCertificateImport()
    }

    func presentLoginPage(_ url: URL, using session: WebAuthenticationSession) async {
        do {
            let callbackURL = try await session.authenticate(using: url, callbackURLScheme: configuration.loginURLScheme, preferredBrowserSession: .ephemeral)

            // A login page that redirects to the callback URL hands over the credentials directly. Otherwise polling continues.
            guard isPresentingLoginPage,
                  let credentials = try? parseLoginCallback(callbackURL, scheme: configuration.loginURLScheme) else {
                return
            }

            loginTask?.cancel()
            complete(host: credentials.host, name: credentials.user, password: credentials.password)
        } catch {
            // Already handled when the login completed or was cancelled.
            guard isPresentingLoginPage else { return }

            if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                cancel()
            } else {
                endLogin(error)
            }
        }
    }

    ///
    /// Hand the credentials to the host. The view stays busy until the host has added the account.
    ///
    /// - Parameter restartsLoginIfUnauthorized: Start the login for the server when it refuses the credentials.
    ///
    private func complete(host: URL, name: String, password: String, restartsLoginIfUnauthorized: Bool = false) {
        loginTask = nil
        isPresentingLoginPage = false
        loginWebPage = nil
        isActive = true
        isAddingAccount = true

        // The certificate presented to the account's server, which the host binds to the account.
        let context = AddAccountContext(clientIdentityFingerprint: clientIdentityStore?.identity(for: host)?.fingerprint)

        let retry = LoginStep.complete(host: host, name: name, password: password, restartsLoginIfUnauthorized: restartsLoginIfUnauthorized)

        // Not a child of the login or presentation task, which end when the login page closes.
        Task {
            do {
                try await addAccount(host, name, password, context)
                isPresentingCodeScanner = false
            } catch let error as NKError where restartsLoginIfUnauthorized && error.kind == .unauthorized {
                nkLog(error: "The server refused the credentials, starting the login: \(error.logDescription)")

                isAddingAccount = false
                isActive = false
                enteredServerAddress = host.absoluteString
                logIn()
                return
            } catch {
                if let error = error as? NKError, requestClientCertificate(for: error, host: host, retry: retry) {
                    isAddingAccount = false
                    return
                }

                nkLog(error: "Adding the account failed: \(error)")

                if let error = error as? NKError {
                    present(error: message(for: error, whileAddingAccount: true), clientCertificateImport: clientCertificateOffer(for: error, host: host, retry: retry))
                } else {
                    present(error: error.localizedDescription)
                }
            }

            isAddingAccount = false
            isActive = false
        }
    }

    ///
    /// Stop the login. Called when the login page is closed, regardless of the reason.
    ///
    func cancel() {
        loginTask?.cancel()
        loginTask = nil
        isActive = false
        isPresentingLoginPage = false
        loginWebPage = nil
        pendingClientCertificateImport = nil
    }

    ///
    /// - Parameter retry: The step to retry with a client certificate, offered when the server refused access.
    ///
    private func endLogin(_ error: Error?, host: URL? = nil, retry: LoginStep? = nil) {
        cancel()

        if let error {
            let nkError = error as? NKError ?? NKError(error: error)

            nkLog(error: "Login failed: \(nkError.logDescription)")
            present(error: message(for: nkError), clientCertificateImport: clientCertificateOffer(for: nkError, host: host, retry: retry))
        }
    }

    ///
    /// A proxy in front of the server may refuse access with a plain 403 when the client certificate is missing.
    ///
    private func clientCertificateOffer(for error: NKError, host: URL?, retry: LoginStep?) -> ClientCertificateImportRequest? {
        guard canImportClientCertificate, error.kind == .forbidden, let host, let retry else { return nil }

        return ClientCertificateImportRequest(host: Self.refusingHost(of: error, requestedFor: host), error: error, retry: retry)
    }

    ///
    /// A 404 or an unreadable response during login means there is no Nextcloud instance at the entered address.
    /// While adding the account an unreadable response can come from a proxy in front of the server, so only a 404 counts.
    ///
    private func message(for error: NKError, whileAddingAccount: Bool = false) -> String {
        let isInstanceNotFound = error.kind == .notFound || (error.kind == .invalidResponse && !whileAddingAccount)

        if isInstanceNotFound {
            return String(localized: "No server was found at this address.", bundle: .module, comment: "Login error message when the entered address does not point to a Nextcloud server.")
        }

        return error.localizedGenericMessage
    }

    private func present(error: String?, offersSettings: Bool = false, clientCertificateImport: ClientCertificateImportRequest? = nil) {
        // The scanner closes first; the user opens it again to scan another code.
        if isPresentingCodeScanner {
            codeScannerError = (error, offersSettings, clientCertificateImport)
            isPresentingCodeScanner = false
            return
        }

        errorMessage = clientCertificateImport != nil ? ClientCertificateImportRequest.refusedAccessMessage : error

        alertOffersSettings = offersSettings
        alertClientCertificateImport = clientCertificateImport
        isPresentingAlert = true
    }

    // MARK: - QR code

    func presentCodeScanner() {
        codeScannerError = nil

        #if !targetEnvironment(simulator)
        // The scanner reports neither of these, and a denial only while it is still sliding in.
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted:
            present(error: Self.cameraAccessMessage, offersSettings: true)
            return
        default:
            break
        }

        guard AVCaptureDevice.default(for: .video) != nil else {
            present(error: Self.cameraUnavailableMessage)
            return
        }
        #endif

        isPresentingCodeScanner = true
    }

    ///
    /// Show the error the scanner closed with.
    ///
    func codeScannerDidClose() {
        if presentPendingClientCertificateImport() {
            return
        }

        guard let codeScannerError else { return }

        self.codeScannerError = nil
        present(error: codeScannerError.message, offersSettings: codeScannerError.offersSettings, clientCertificateImport: codeScannerError.clientCertificateImport)
    }

    func handleQRCodeScan(_ result: Result<ScanResult, ScanError>) {
        switch result {
        case .success(let result):
            handleLoginCode(result.string)
        case .failure(.permissionDenied):
            present(error: Self.cameraAccessMessage, offersSettings: true)
        case .failure:
            present(error: Self.cameraUnavailableMessage)
        }
    }

    private static var cameraAccessMessage: String {
        String(localized: "Camera access is required to scan QR codes. Allow it in Settings.", bundle: .module, comment: "Error message when the app may not use the camera to scan a login QR code.")
    }

    private static var cameraUnavailableMessage: String {
        String(localized: "The camera is not available.", bundle: .module, comment: "Error message when the camera cannot be used to scan a login QR code.")
    }

    func handleLoginCode(_ code: String) {
        do {
            let credentials = try parseLogin(code, scheme: configuration.loginURLScheme)

            guard isAllowed(credentials.host) else {
                present(error: Self.serverNotAllowedMessage)
                return
            }

            startNewLoginAttempt()
            addLoginHosts([credentials.host])

            switch credentials.kind {
            case .login:
                complete(host: credentials.host, name: credentials.user, password: credentials.password)
            case .onetimeLogin:
                exchangeOnetimeToken(credentials)
            }
        } catch {
            present(error: error.localizedDescription)
        }
    }

    private func exchangeOnetimeToken(_ credentials: LoginCredentials) {
        isActive = true
        isAddingAccount = true

        Task {
            let result = await NextcloudKit.shared.getAppPasswordOnetimeAsync(url: credentials.host.absoluteString, user: credentials.user, onetimeToken: credentials.password, userAgent: userAgent)

            if result.error == .success, let token = result.token {
                complete(host: credentials.host, name: credentials.user, password: token)
            } else if requestClientCertificate(for: result.error, host: credentials.host, retry: .exchangeOnetimeToken(credentials)) {
                isAddingAccount = false
            } else {
                isAddingAccount = false
                isActive = false
                nkLog(error: "One-time login failed: \(result.error.logDescription)")
                present(error: message(for: result.error), clientCertificateImport: clientCertificateOffer(for: result.error, host: credentials.host, retry: .exchangeOnetimeToken(credentials)))
            }
        }
    }

    // MARK: - Client certificate

    ///
    /// Import the certificate the error alert offered, then retry the refused step.
    ///
    func presentOfferedClientCertificateImport() {
        guard let request = alertClientCertificateImport else { return }

        alertClientCertificateImport = nil
        requestClientCertificate(request)
    }

    ///
    /// Offer importing a client certificate when the server asks for one, then retry the step.
    ///
    /// - Returns: Whether the import is offered.
    ///
    private func requestClientCertificate(for error: NKError, host: URL, retry: LoginStep) -> Bool {
        guard canImportClientCertificate, error.isClientCertificateError else { return false }

        let refusingHost = Self.refusingHost(of: error, requestedFor: host)

        if let hostRetriedWithImport, Self.isSameHost(hostRetriedWithImport, refusingHost) {
            nkLog(error: "The server still asks for a client certificate after the import: \(error.logDescription)")
            self.hostRetriedWithImport = nil

            return false
        }

        nkLog(info: "The server asks for a client certificate: \(error.logDescription)")
        requestClientCertificate(ClientCertificateImportRequest(host: refusingHost, error: error, retry: retry))

        return true
    }

    ///
    /// The server that refused the request, which is another host or port than `url` when the request was redirected.
    ///
    nonisolated static func refusingHost(of error: NKError, requestedFor url: URL) -> URL {
        guard let failingURL = error.failingURL, failingURL.host != nil, isSameHost(failingURL, url) == false,
              var components = URLComponents(url: failingURL, resolvingAgainstBaseURL: false) else {
            return url
        }

        components.user = nil
        components.password = nil
        components.path = ""
        components.query = nil
        components.fragment = nil

        return components.url ?? url
    }

    ///
    /// Whether both URLs reach the same host and port, which the store presents a certificate to.
    ///
    nonisolated static func isSameHost(_ lhs: URL, _ rhs: URL) -> Bool {
        lhs.host?.lowercased() == rhs.host?.lowercased() && effectivePort(of: lhs) == effectivePort(of: rhs)
    }

    private nonisolated static func effectivePort(of url: URL) -> Int? {
        if let port = url.port {
            return port
        }

        switch url.scheme?.lowercased() {
        case "http", "ws":
            return 80
        case "https", "wss":
            return 443
        default:
            return nil
        }
    }

    ///
    /// Show the import sheet once nothing else is presented. The login stays busy meanwhile.
    ///
    private func requestClientCertificate(_ request: ClientCertificateImportRequest) {
        let isPresentingBrowser = isPresentingLoginPage && loginPagePresentation == .browser

        loginTask = nil
        isActive = true

        guard isPresentingCodeScanner || loginWebPage != nil || isPresentingBrowser else {
            openClientCertificateImport = request
            clientCertificateImport = request
            return
        }

        pendingClientCertificateImport = request
        isPresentingCodeScanner = false
        isPresentingLoginPage = false
        loginWebPage = nil
    }

    private func presentPendingClientCertificateImport() -> Bool {
        guard let request = pendingClientCertificateImport else { return false }

        pendingClientCertificateImport = nil
        requestClientCertificate(request)

        return true
    }

    func clientCertificateImported(_ identity: NKClientIdentity) {
        importedClientIdentity = identity
        clientCertificateImport = nil
    }

    ///
    /// Retry the step once a certificate was imported, otherwise end the login.
    ///
    func clientCertificateImportDidClose() {
        guard let request = openClientCertificateImport else { return }

        openClientCertificateImport = nil

        guard let identity = importedClientIdentity, let clientIdentityStore else {
            isAddingAccount = false

            // Cancelling an import offered for a 403 ends quietly; the user already saw that error.
            if request.error.isClientCertificateError {
                endLogin(request.error)
            } else {
                cancel()
            }

            return
        }

        importedClientIdentity = nil
        importedClientIdentityFingerprint = identity.fingerprint
        hostRetriedWithImport = request.host

        if loginHosts.contains(request.host) == false {
            loginHosts.append(request.host)
        }

        do {
            try clientIdentityStore.setLoginAttempt(identity.fingerprint, hosts: loginHosts)
        } catch {
            cancel()
            present(error: error.localizedDescription)
            return
        }

        NextcloudKit.shared.resetUnauthorizedSession()

        switch request.retry {
        case .start(let serverURL):
            start(serverURL: serverURL)
        case .exchangeOnetimeToken(let credentials):
            exchangeOnetimeToken(credentials)
        case .complete(let host, let name, let password, let restartsLoginIfUnauthorized):
            complete(host: host, name: name, password: password, restartsLoginIfUnauthorized: restartsLoginIfUnauthorized)
        }
    }

    ///
    /// Forget the hosts and certificate of the previous login, so its certificate isn't presented to another server the user turns to.
    /// The store still presents it to the previous hosts.
    ///
    private func startNewLoginAttempt() {
        loginHosts = []
        importedClientIdentityFingerprint = nil
        hostRetriedWithImport = nil
    }

    ///
    /// Remember the hosts, and present the certificate imported during this login to them too.
    ///
    private func addLoginHosts(_ urls: [URL]) {
        let newHosts = urls.filter { loginHosts.contains($0) == false }

        loginHosts += newHosts

        guard newHosts.isEmpty == false, let importedClientIdentityFingerprint, let clientIdentityStore else { return }

        do {
            try clientIdentityStore.setLoginAttempt(importedClientIdentityFingerprint, hosts: newHosts)
        } catch {
            nkLog(error: "Adding hosts to the client certificate login attempt failed: \(error)")
        }
    }

    // MARK: - Provider sign-up

    /// The provider sign-up page while it is open.
    var providerSignUp: WebLoginModel?

    /// The login callback URL the sign-up ended on, handled once its page has closed.
    private var providerSignUpCallbackURL: URL?

    func presentProviderSignUp(_ url: URL) {
        providerSignUpCallbackURL = nil
        providerSignUp = WebLoginModel(url: url, callbackScheme: configuration.loginURLScheme, userAgent: userAgent) { [weak self] callbackURL in
            self?.finishProviderSignUp(callbackURL: callbackURL)
        }
    }

    func finishProviderSignUp(callbackURL: URL) {
        providerSignUpCallbackURL = callbackURL
        providerSignUp = nil
    }

    ///
    /// Add the account the sign-up ended on, once its page has closed.
    ///
    func providerSignUpDidClose() {
        guard let callbackURL = providerSignUpCallbackURL else { return }

        providerSignUpCallbackURL = nil

        do {
            let credentials = try parseLoginCallback(callbackURL, scheme: configuration.loginURLScheme)

            guard isAllowed(credentials.host) else {
                present(error: Self.serverNotAllowedMessage)
                return
            }

            startNewLoginAttempt()
            addLoginHosts([credentials.host])

            // Providers may hand over a session token, which servers refuse, so the user logs in to the new account instead.
            complete(host: credentials.host, name: credentials.user, password: credentials.password, restartsLoginIfUnauthorized: true)
        } catch {
            present(error: error.localizedDescription)
        }
    }

    // MARK: - Enforced servers

    private static var serverNotAllowedMessage: String {
        String(localized: "Logging in to this server is not allowed.", bundle: .module, comment: "Login error message when a QR code or sign-up points to a server other than the ones the app is limited to.")
    }

    ///
    /// Whether the app may log in to this server: any server, unless ``LoginFlowConfiguration/enforcedServers`` limits it to their hosts.
    ///
    func isAllowed(_ server: URL) -> Bool {
        guard configuration.enforcedServers.isEmpty == false else { return true }

        return configuration.enforcedServers.contains { $0.url.host?.lowercased() == server.host?.lowercased() }
    }

    // MARK: - Shared accounts

    func selectSharedAccount(_ account: SharedAccount) {
        enteredServerAddress = account.host.absoluteString
        // Username prefill on the login URL is disabled until https://github.com/nextcloud/server/issues/59874 is resolved.
        logIn()
    }
}
