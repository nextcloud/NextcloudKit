// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS) || os(visionOS)

import Foundation
import Testing
@testable import NextcloudKit

///
/// Requests through NextcloudKit's sessions to a local TLS server that asks for client certificates.
///
@Suite("mTLS against a local TLS server", .timeLimit(.minutes(1)))
struct MTLSIntegrationTests {
    private let serverRoots: [SecCertificate]
    private let clientRoot: [SecCertificate]

    init() throws {
        serverRoots = try ClientCertificateFixtures.identityAndRoots(of: ClientCertificateFixtures.mtlsServer).roots
        clientRoot = try ClientCertificateFixtures.identityAndRoots(of: ClientCertificateFixtures.mtlsClient).roots
    }

    /// Sets up NextcloudKit like an app, with the identity of `pkcs12` bound to an account on `boundURL`.
    /// - Parameter requestsForAccount: Whether the status is requested for that account, or for a login.
    private func status(of server: MTLSTestServer,
                        pkcs12: Data? = nil,
                        boundURL: URL? = nil,
                        requestsForAccount: Bool = false,
                        clientCertificateDelegate: NKClientCertificateDelegate? = nil) async throws -> NextcloudKit.ServerInfoResult {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let delegate = MTLSTestTrustDelegate(roots: serverRoots)
        let nextcloudKit = NextcloudKit()
        let serverURL = boundURL ?? server.url
        let account = "jane \(serverURL.absoluteString)"

        nextcloudKit.setup(groupIdentifier: "test.\(UUID().uuidString)", delegate: delegate, clientIdentityStore: store, clientCertificateDelegate: clientCertificateDelegate)
        nextcloudKit.appendSession(account: account, urlBase: serverURL.absoluteString, user: "jane", userId: "jane", password: "secret", userAgent: "Test", groupIdentifier: "test")

        if let pkcs12 {
            let identity = try store.importPKCS12(pkcs12, password: ClientCertificateFixtures.password)

            try store.bind(identity.fingerprint, account: account, serverURL: serverURL)
        }

        return await nextcloudKit.getServerStatusAsync(serverUrl: server.url.absoluteString, account: requestsForAccount ? account : nil).result
    }

    @Test func requiredCertificateIsPresented() async throws {
        let server = try await MTLSTestServer(requiresClientCertificate: true, trustedRoots: clientRoot)
        let result = try await status(of: server, pkcs12: ClientCertificateFixtures.mtlsClient)

        guard case .success(let info) = result else {
            Issue.record("Expected success, got \(result)")
            return
        }

        #expect(info.productName == "Nextcloud")
        #expect(server.clientCertificateChains.count == 1)
    }

    @Test func requiredCertificateMissing() async throws {
        let server = try await MTLSTestServer(requiresClientCertificate: true, trustedRoots: clientRoot)
        let result = try await status(of: server)

        guard case .failure(let error) = result else {
            Issue.record("Expected failure, got \(result)")
            return
        }

        #expect(error.kind == .clientCertificateRequired)
        #expect(server.clientCertificateChains.isEmpty)
    }

    /// Network.framework servers can't ask for an optional certificate, so this server asks for none.
    @Test func optionalCertificateMissing() async throws {
        let server = try await MTLSTestServer(requiresClientCertificate: false, trustedRoots: clientRoot)
        let result = try await status(of: server)

        guard case .success = result else {
            Issue.record("Expected success, got \(result)")
            return
        }

        #expect(server.clientCertificateChains.isEmpty)
    }

    @Test func intermediateIsSentWithTheCertificate() async throws {
        let client = try ClientCertificateFixtures.identityAndRoots(of: ClientCertificateFixtures.intermediate)
        let server = try await MTLSTestServer(requiresClientCertificate: true, trustedRoots: client.roots)
        let result = try await status(of: server, pkcs12: ClientCertificateFixtures.intermediate)

        guard case .success = result else {
            Issue.record("Expected success, got \(result)")
            return
        }

        let chain = try #require(server.clientCertificateChains.first)

        #expect(chain.count == 2)
        #expect(leafAloneIsTrusted(identity: client.identity, roots: client.roots) == false)
    }

    @Test func identityOfAnotherHostIsNotPresented() async throws {
        let server = try await MTLSTestServer(requiresClientCertificate: true, trustedRoots: clientRoot)
        let result = try await status(of: server, pkcs12: ClientCertificateFixtures.mtlsClient, boundURL: URL(string: "https://cloud.example.com")!)

        guard case .failure(let error) = result else {
            Issue.record("Expected failure, got \(result)")
            return
        }

        #expect(error.kind == .clientCertificateRequired)
        #expect(server.clientCertificateChains.isEmpty)
    }

    @Test func nginxPageForAMissingCertificate() async throws {
        let server = try await MTLSTestServer(requiresClientCertificate: false, trustedRoots: clientRoot, response: .nginxNoCertificate)
        let result = try await status(of: server)

        guard case .failure(let error) = result else {
            Issue.record("Expected failure, got \(result)")
            return
        }

        #expect(error.kind == .clientCertificateRequired)
    }

    @Test func refusedCertificateIsReportedAtOnce() async throws {
        let otherRoot = try ClientCertificateFixtures.identityAndRoots(of: ClientCertificateFixtures.root).roots
        let server = try await MTLSTestServer(requiresClientCertificate: true, trustedRoots: otherRoot)
        let result = try await status(of: server, pkcs12: ClientCertificateFixtures.mtlsClient)

        guard case .failure(let error) = result else {
            Issue.record("Expected failure, got \(result)")
            return
        }

        #expect(error.kind == .clientCertificateRejected)
    }

    @Test func missingCertificateIsReportedToTheApp() async throws {
        let server = try await MTLSTestServer(requiresClientCertificate: true, trustedRoots: clientRoot)
        let delegate = TestClientCertificateDelegate()

        _ = try await status(of: server, requestsForAccount: true, clientCertificateDelegate: delegate)

        let problem = try #require(await firstProblem(of: delegate))

        #expect(problem.error.kind == .clientCertificateRequired)
        #expect(problem.account == "jane \(server.url.absoluteString)")
    }

    /// Nextcloud never answers `status.php` with 403, so a proxy that asked for a certificate may want another one.
    @Test func forbiddenStatusIsReportedToTheAppIfACertificateWasAskedFor() async throws {
        let server = try await MTLSTestServer(requiresClientCertificate: true, trustedRoots: clientRoot, response: .forbidden)
        let delegate = TestClientCertificateDelegate()

        _ = try await status(of: server, pkcs12: ClientCertificateFixtures.mtlsClient, requestsForAccount: true, clientCertificateDelegate: delegate)

        #expect(await firstProblem(of: delegate)?.error.kind == .forbidden)
    }

    @Test func otherForbiddenStatusIsNotReportedToTheApp() async throws {
        let server = try await MTLSTestServer(requiresClientCertificate: false, trustedRoots: clientRoot, response: .forbidden)
        let delegate = TestClientCertificateDelegate()

        guard case .failure(let error) = try await status(of: server, requestsForAccount: true, clientCertificateDelegate: delegate) else {
            Issue.record("Expected failure")
            return
        }

        #expect(error.kind == .forbidden)
        #expect(await firstProblem(of: delegate, within: .milliseconds(300)) == nil)
    }

    /// The login offers the import itself.
    @Test func missingCertificateDuringALoginIsNotReportedToTheApp() async throws {
        let server = try await MTLSTestServer(requiresClientCertificate: true, trustedRoots: clientRoot)
        let delegate = TestClientCertificateDelegate()

        _ = try await status(of: server, clientCertificateDelegate: delegate)

        #expect(await firstProblem(of: delegate, within: .milliseconds(300)) == nil)
    }

    private func firstProblem(of delegate: TestClientCertificateDelegate, within duration: Duration = .seconds(10)) async -> (error: NKError, account: String)? {
        let deadline = ContinuousClock.now + duration

        while await delegate.problems.isEmpty, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }

        return await delegate.problems.first
    }

    @Test func accountsOnOneServerPresentTheirOwnCertificates() async throws {
        let server = try await MTLSTestServer(requiresClientCertificate: true, trustedRoots: clientRoot)
        let (store, _) = ClientCertificateFixtures.makeStore()
        let delegate = MTLSTestTrustDelegate(roots: serverRoots)
        let nextcloudKit = NextcloudKit()
        let url = server.url.absoluteString

        nextcloudKit.setup(groupIdentifier: "test.\(UUID().uuidString)", delegate: delegate, clientIdentityStore: store, clientCertificateDelegate: nil)

        // The server refuses the first account's certificate.
        for (account, pkcs12) in [("a \(url)", ClientCertificateFixtures.root), ("b \(url)", ClientCertificateFixtures.mtlsClient)] {
            let identity = try store.importPKCS12(pkcs12, password: ClientCertificateFixtures.password)

            nextcloudKit.appendSession(account: account, urlBase: url, user: account, userId: account, password: "secret", userAgent: "Test", groupIdentifier: "test")
            try store.bind(identity.fingerprint, account: account, serverURL: server.url)
        }

        guard case .success = await nextcloudKit.getServerStatusAsync(serverUrl: url, account: "b \(url)").result else {
            Issue.record("The second account's certificate was not presented")
            return
        }

        guard case .failure = await nextcloudKit.getServerStatusAsync(serverUrl: url, account: "a \(url)").result else {
            Issue.record("The first account's certificate was not presented")
            return
        }
    }

    /// CFNetwork hides the 403 after a certificate was sent, which must not hide the terms of service.
    @Test func forbiddenAfterTheCertificateMarksTheTermsOfService() async throws {
        let server = try await MTLSTestServer(requiresClientCertificate: true, trustedRoots: clientRoot, response: .forbidden)
        let (store, _) = ClientCertificateFixtures.makeStore()
        let delegate = MTLSTestTrustDelegate(roots: serverRoots)
        let nextcloudKit = NextcloudKit()
        let group = "test.\(UUID().uuidString)"
        let account = "jane \(server.url.absoluteString)"
        let capabilities = NKCapabilities.Capabilities()

        capabilities.termsOfService = true
        await NKCapabilities.shared.setCapabilities(for: account, capabilities: capabilities)

        nextcloudKit.setup(groupIdentifier: group, delegate: delegate, clientIdentityStore: store, clientCertificateDelegate: nil)
        nextcloudKit.appendSession(account: account, urlBase: server.url.absoluteString, user: "jane", userId: "jane", password: "secret", userAgent: "Test", groupIdentifier: group)

        let identity = try store.importPKCS12(ClientCertificateFixtures.mtlsClient, password: ClientCertificateFixtures.password)

        try store.bind(identity.fingerprint, account: account, serverURL: server.url)

        let result = await nextcloudKit.getUserProfileAsync(account: account)

        #expect(result.error.errorCode == 403)
        #expect(result.error.kind == .forbidden)

        let defaults = try #require(UserDefaults(suiteName: group))
        let deadline = ContinuousClock.now + .seconds(10)

        while defaults.stringArray(forKey: nextcloudKit.nkCommonInstance.groupDefaultsToS) != [account], ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }

        #expect(defaults.stringArray(forKey: nextcloudKit.nkCommonInstance.groupDefaultsToS) == [account])
    }

    /// Whether the server would accept the leaf without its intermediate, which would make the intermediate test pointless.
    private func leafAloneIsTrusted(identity: SecIdentity, roots: [SecCertificate]) -> Bool {
        var certificate: SecCertificate?
        var trust: SecTrust?

        SecIdentityCopyCertificate(identity, &certificate)

        guard let certificate, SecTrustCreateWithCertificates(certificate, SecPolicyCreateBasicX509(), &trust) == errSecSuccess, let trust else { return true }

        SecTrustSetAnchorCertificates(trust, roots as CFArray)
        SecTrustSetAnchorCertificatesOnly(trust, true)
        SecTrustSetNetworkFetchAllowed(trust, false)

        return SecTrustEvaluateWithError(trust, nil)
    }
}

#endif
