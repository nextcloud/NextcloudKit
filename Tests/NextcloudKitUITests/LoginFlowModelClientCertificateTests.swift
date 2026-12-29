// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
@testable import NextcloudKit
@testable import NextcloudKitUI
import SwiftUI
import Testing

///
/// Tests for how ``LoginFlowModel`` offers importing a client certificate and retries the step that needed one.
///
@MainActor
@Suite(.serialized)
struct LoginFlowModelClientCertificateTests {
    @MainActor
    final class Recorder {
        var contexts: [AddAccountContext] = []
        var errors: [Error] = []
    }

    private let loginCode = "nc://login/user:jane&password:secret&server:https://cloud.example.com"
    private let certificateRequired = NKError(errorCode: NSURLErrorClientCertificateRequired)
    private let forbidden = NKError(statusCode: 403, fallbackDescription: "Forbidden")

    /// A 403 from the login host after it asked for a certificate, as CFNetwork reports one after a certificate was sent.
    private func forbiddenAfterCertificateRequest() -> NKError {
        let url = URL(string: "https://cloud.example.com/status.php")!

        NKClientCertificateChallengeLog.shared.recordChallenge(host: NKClientCertificateHost(url: url)!, presentedFingerprint: "abc")

        return NKError(error: NSError(domain: NSURLErrorDomain, code: NSURLErrorClientCertificateRequired, userInfo: [NSURLErrorFailingURLErrorKey: url]))
    }

    private func makeStore() -> NKClientIdentityStore {
        NKClientIdentityStore(keychain: NKInMemoryClientIdentityKeychain(), groupIdentifier: "test.\(UUID().uuidString)")
    }

    private func makeModel(offersImport: Bool = true, store: NKClientIdentityStore?, recorder: Recorder) -> LoginFlowModel {
        var configuration = LoginFlowConfiguration()
        configuration.offersClientCertificateImport = offersImport

        return LoginFlowModel(userAgent: nil, configuration: configuration, clientIdentityStore: store) { _, _, _, context in
            recorder.contexts.append(context)

            if recorder.errors.isEmpty == false {
                throw recorder.errors.removeFirst()
            }
        }
    }

    private func identity(_ fingerprint: String) -> NKClientIdentity {
        NKClientIdentity(fingerprint: fingerprint, subject: "Jane Doe", issuer: "Test CA", notValidAfter: nil, hasIntermediates: false)
    }

    /// "John Roe" from `ClientCertificateRoot.p12`, imported into the store.
    private func importJohn(into store: NKClientIdentityStore) throws -> NKClientIdentity {
        let url = try #require(Bundle.module.url(forResource: "ClientCertificateRoot", withExtension: "p12"))

        return try store.importPKCS12(Data(contentsOf: url), password: "secret")
    }

    private func clientCertificateChallenge(host: String) -> URLAuthenticationChallenge {
        let space = URLProtectionSpace(host: host, port: 443, protocol: NSURLProtectionSpaceHTTPS, realm: nil, authenticationMethod: NSURLAuthenticationMethodClientCertificate)

        return URLAuthenticationChallenge(protectionSpace: space, proposedCredential: nil, previousFailureCount: 0, failureResponse: nil, error: nil, sender: ChallengeSender())
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)

        while condition() == false {
            guard ContinuousClock.now < deadline else {
                Issue.record("Timed out waiting for the condition.")
                return
            }

            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test func certificateErrorWhileAddingAccountRetriesAfterImport() async throws {
        let recorder = Recorder()
        recorder.errors = [certificateRequired]
        let store = makeStore()
        let model = makeModel(store: store, recorder: recorder)

        model.handleLoginCode(loginCode)

        try await waitUntil { model.clientCertificateImport != nil }

        #expect(model.clientCertificateImport?.host.absoluteString == "https://cloud.example.com")
        #expect(model.clientCertificateImport?.error.kind == .clientCertificateRequired)
        #expect(model.isActive)

        model.clientCertificateImported(identity("abc"))
        model.clientCertificateImportDidClose()

        try await waitUntil { recorder.contexts.count == 2 && model.isActive == false }

        #expect(model.isPresentingAlert == false)
        #expect(try store.loadBindings().loginAttempts.map(\.hosts) == [["cloud.example.com:443"]])
    }

    @Test func redirectedRequestImportsForTheHostThatAsked() async throws {
        let recorder = Recorder()
        let redirectHost = "\(UUID().uuidString.lowercased()).example.com"
        let failingURL = try #require(URL(string: "https://\(redirectHost):8443/ocs/v2.php/cloud/user"))
        recorder.errors = [NKError(nsError: NSError(domain: NSURLErrorDomain, code: NSURLErrorClientCertificateRequired, userInfo: [NSURLErrorFailingURLErrorKey: failingURL]))]
        let store = makeStore()
        let model = makeModel(store: store, recorder: recorder)

        model.handleLoginCode(loginCode)

        try await waitUntil { model.clientCertificateImport != nil }

        #expect(model.clientCertificateImport?.host.absoluteString == "https://\(redirectHost):8443")

        model.clientCertificateImported(identity("abc"))
        model.clientCertificateImportDidClose()

        try await waitUntil { recorder.contexts.count == 2 && model.isActive == false }

        #expect(model.isPresentingAlert == false)
        #expect(try store.loadBindings().loginAttempts.map(\.hosts) == [["cloud.example.com:443", "\(redirectHost):8443"]])
    }

    @Test func certificateErrorRightAfterImportShowsTheError() async throws {
        let recorder = Recorder()
        recorder.errors = [certificateRequired, certificateRequired]
        let model = makeModel(store: makeStore(), recorder: recorder)

        model.handleLoginCode(loginCode)

        try await waitUntil { model.clientCertificateImport != nil }

        model.clientCertificateImported(identity("abc"))
        model.clientCertificateImportDidClose()

        try await waitUntil { model.isPresentingAlert }

        #expect(recorder.contexts.count == 2)
        #expect(model.clientCertificateImport == nil)
        #expect(model.errorMessage == certificateRequired.localizedGenericMessage)
        #expect(model.isActive == false)
    }

    @Test func refusingHostIgnoresThePathAndDefaultPorts() throws {
        let entered = try #require(URL(string: "https://cloud.example.com/nextcloud"))
        let samePort = NKError(nsError: NSError(domain: NSURLErrorDomain, code: NSURLErrorClientCertificateRequired, userInfo: [NSURLErrorFailingURLErrorKey: try #require(URL(string: "https://CLOUD.example.com:443/status.php"))]))
        let otherScheme = NKError(nsError: NSError(domain: NSURLErrorDomain, code: NSURLErrorClientCertificateRequired, userInfo: [NSURLErrorFailingURLErrorKey: try #require(URL(string: "http://cloud.example.com/status.php"))]))

        #expect(LoginFlowModel.refusingHost(of: samePort, requestedFor: entered) == entered)
        #expect(LoginFlowModel.refusingHost(of: certificateRequired, requestedFor: entered) == entered)
        #expect(LoginFlowModel.refusingHost(of: otherScheme, requestedFor: entered).absoluteString == "http://cloud.example.com")
    }

    @Test func scannerClosesBeforeTheImportShows() async throws {
        let recorder = Recorder()
        recorder.errors = [certificateRequired]
        let model = makeModel(store: makeStore(), recorder: recorder)

        model.presentCodeScanner()
        model.handleLoginCode(loginCode)

        try await waitUntil { model.isPresentingCodeScanner == false }

        #expect(model.clientCertificateImport == nil)

        model.codeScannerDidClose()

        #expect(model.clientCertificateImport != nil)
        #expect(model.isPresentingAlert == false)
    }

    @Test func cancelledImportShowsTheServerError() async throws {
        let recorder = Recorder()
        recorder.errors = [certificateRequired]
        let model = makeModel(store: makeStore(), recorder: recorder)

        model.handleLoginCode(loginCode)

        try await waitUntil { model.clientCertificateImport != nil }

        model.clientCertificateImport = nil
        model.clientCertificateImportDidClose()

        #expect(model.isPresentingAlert)
        #expect(model.errorMessage == certificateRequired.localizedGenericMessage)
        #expect(model.isActive == false)
        #expect(model.isAddingAccount == false)
    }

    @Test func withoutImportTheErrorIsShown() async throws {
        let recorder = Recorder()
        recorder.errors = [certificateRequired]
        let model = makeModel(offersImport: false, store: makeStore(), recorder: recorder)

        model.handleLoginCode(loginCode)

        try await waitUntil { model.isPresentingAlert }

        #expect(model.clientCertificateImport == nil)
        #expect(model.canImportClientCertificate == false)
    }

    /// Without the context the app never learns which certificate to bind, so it would be deleted after a day.
    @Test func onlyHandlersWithAContextOfferTheImport() {
        let brandImage = Image(systemName: "cloud")
        let withoutContext = ServerAddressView(backgroundColor: .constant(.blue), brandImage: brandImage, sharedAccounts: []) { _, _, _ in }
        let withContext = ServerAddressView(backgroundColor: .constant(.blue), brandImage: brandImage, sharedAccounts: []) { _, _, _, _ in }

        #expect(withoutContext.configuration.offersClientCertificateImport == false)
        #expect(withContext.configuration.offersClientCertificateImport)
    }

    @Test func refusedAccessOffersImportAndRetries() async throws {
        let recorder = Recorder()
        let refusal = forbiddenAfterCertificateRequest()
        recorder.errors = [refusal]
        let model = makeModel(store: makeStore(), recorder: recorder)

        model.handleLoginCode(loginCode)

        try await waitUntil { model.isPresentingAlert }

        #expect(refusal.kind == .forbidden)
        #expect(model.alertClientCertificateImport?.host.absoluteString == "https://cloud.example.com")
        #expect(model.errorMessage == ClientCertificateImportRequest.refusedAccessMessage)
        #expect(model.clientCertificateImport == nil)

        model.isPresentingAlert = false
        model.presentOfferedClientCertificateImport()

        #expect(model.alertClientCertificateImport == nil)
        #expect(model.clientCertificateImport?.error.kind == .forbidden)
        #expect(model.clientCertificateImport?.reason == ClientCertificateImportRequest.refusedAccessMessage)

        model.clientCertificateImported(identity("abc"))
        model.clientCertificateImportDidClose()

        try await waitUntil { recorder.contexts.count == 2 && model.isActive == false }

        #expect(model.isPresentingAlert == false)
    }

    @Test func cancelledOfferedImportEndsQuietly() async throws {
        let recorder = Recorder()
        recorder.errors = [forbiddenAfterCertificateRequest()]
        let model = makeModel(store: makeStore(), recorder: recorder)

        model.handleLoginCode(loginCode)

        try await waitUntil { model.isPresentingAlert }

        model.isPresentingAlert = false
        model.presentOfferedClientCertificateImport()
        model.clientCertificateImport = nil
        model.clientCertificateImportDidClose()

        #expect(model.isPresentingAlert == false)
        #expect(model.isActive == false)
        #expect(model.isAddingAccount == false)
        #expect(recorder.contexts.count == 1)
    }

    @Test func otherRefusalsOfferNoImport() async throws {
        let recorder = Recorder()
        recorder.errors = [NKError(statusCode: 500, fallbackDescription: "Internal Server Error")]
        let model = makeModel(store: makeStore(), recorder: recorder)

        model.handleLoginCode(loginCode)

        try await waitUntil { model.isPresentingAlert }

        #expect(model.alertClientCertificateImport == nil)
    }

    @Test func refusedAccessFromAHostThatNeverAskedOffersNothing() async throws {
        let recorder = Recorder()
        recorder.errors = [forbidden]
        let model = makeModel(store: makeStore(), recorder: recorder)

        model.handleLoginCode(loginCode)

        try await waitUntil { model.isPresentingAlert }

        #expect(model.alertClientCertificateImport == nil)
        #expect(model.errorMessage != ClientCertificateImportRequest.refusedAccessMessage)
    }

    @Test func refusedAccessWithoutImportOffersNothing() async throws {
        let recorder = Recorder()
        recorder.errors = [forbiddenAfterCertificateRequest()]
        let model = makeModel(offersImport: false, store: makeStore(), recorder: recorder)

        model.handleLoginCode(loginCode)

        try await waitUntil { model.isPresentingAlert }

        #expect(model.alertClientCertificateImport == nil)
    }

    @Test func importedCertificateStaysWithItsLogin() async throws {
        let store = makeStore()
        let model = makeModel(store: store, recorder: Recorder())
        let firstServer = try #require(URL(string: "http://127.0.0.1:1"))

        // Nothing listens on these ports, so each login ends at its server check.
        model.enteredServerAddress = firstServer.absoluteString
        model.logIn()

        try await waitUntil { model.isPresentingAlert }

        model.isPresentingAlert = false
        model.alertClientCertificateImport = ClientCertificateImportRequest(host: firstServer, error: forbidden, retry: .start(firstServer))
        model.presentOfferedClientCertificateImport()
        model.clientCertificateImported(identity("abc"))
        model.clientCertificateImportDidClose()

        try await waitUntil { model.isPresentingAlert }

        model.isPresentingAlert = false
        model.enteredServerAddress = "http://127.0.0.1:2"
        model.logIn()

        try await waitUntil { model.isPresentingAlert }

        #expect(try store.loadBindings().loginAttempts.map(\.hosts) == [["127.0.0.1:1"]])
    }

    @Test func contextHasNoCertificateWithoutOne() async throws {
        let recorder = Recorder()
        let model = makeModel(store: makeStore(), recorder: recorder)

        model.handleLoginCode(loginCode)

        try await waitUntil { recorder.contexts.count == 1 && model.isActive == false }

        #expect(recorder.contexts.first?.clientIdentityFingerprint == nil)
    }

    @Test func contextCarriesTheImportedCertificate() async throws {
        let recorder = Recorder()
        recorder.errors = [certificateRequired]
        let store = makeStore()
        let model = makeModel(store: store, recorder: recorder)

        model.handleLoginCode(loginCode)

        try await waitUntil { model.clientCertificateImport != nil }

        let identity = try importJohn(into: store)

        model.clientCertificateImported(identity)
        model.clientCertificateImportDidClose()

        try await waitUntil { recorder.contexts.count == 2 && model.isActive == false }

        #expect(recorder.contexts.first?.clientIdentityFingerprint == nil)
        #expect(recorder.contexts.last?.clientIdentityFingerprint == identity.fingerprint)
    }

    @Test func loginPageShowsInTheAppOnlyForAHostWithACertificate() throws {
        let store = makeStore()
        let model = makeModel(store: store, recorder: Recorder())
        let identity = try importJohn(into: store)

        try store.setLoginAttempt(identity.fingerprint, hosts: [#require(URL(string: "https://cloud.example.com"))])

        model.showLoginPage(try #require(URL(string: "https://other.example.com/login/v2/flow")))

        #expect(model.loginPagePresentation == .browser)
        #expect(model.loginWebPage == nil)

        model.showLoginPage(try #require(URL(string: "https://cloud.example.com/login/v2/flow")))

        #expect(model.loginPagePresentation == .webView)
        #expect(model.loginWebPage != nil)
    }

    @Test(arguments: [LoginPagePresentation.browser, .webView])
    func importWaitsForTheLoginPageToClose(presentation: LoginPagePresentation) throws {
        let store = makeStore()
        let model = makeModel(store: store, recorder: Recorder())
        let server = try #require(URL(string: "https://cloud.example.com"))

        if presentation == .webView {
            try store.setLoginAttempt(importJohn(into: store).fingerprint, hosts: [server])
        }

        model.showLoginPage(server)

        #expect(model.loginPagePresentation == presentation)

        model.alertClientCertificateImport = ClientCertificateImportRequest(host: server, error: certificateRequired, retry: .start(server))
        model.presentOfferedClientCertificateImport()

        #expect(model.isPresentingLoginPage == false)
        #expect(model.clientCertificateImport == nil)

        if presentation == .webView {
            model.loginWebPageDidClose()
        } else {
            model.browserLoginPageDidClose()
        }

        #expect(model.clientCertificateImport?.host == server)
        #expect(model.isActive)
    }

    @Test func loginPageChallengesAreAnsweredOnlyForLoginHosts() throws {
        let store = makeStore()
        let identity = try importJohn(into: store)

        try store.setLoginAttempt(identity.fingerprint, hosts: [#require(URL(string: "https://cloud.example.com"))])

        let login = store.answer(clientCertificateChallenge(host: "cloud.example.com"), account: nil)
        let other = store.answer(clientCertificateChallenge(host: "other.example.com"), account: nil)

        #expect(login.disposition == .useCredential)
        #expect(login.credential?.identity != nil)
        #expect(other.disposition == .performDefaultHandling)
        #expect(other.credential == nil)
    }

    @Test func loginPageChallengesWithoutLoginAttemptUseDefaultHandling() {
        let challenge = clientCertificateChallenge(host: "cloud.example.com")

        #expect(makeStore().answer(challenge, account: nil).disposition == .performDefaultHandling)
    }
}
