// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Security
import Testing
@testable import NextcloudKit

///
/// Tests for ``NKClientIdentityStore`` with an in-memory keychain: importing, binding, and which identity answers which host.
///
@Suite("Client identity store")
struct NKClientIdentityStoreTests {
    private static let janeFingerprint = "dd293388f0355e5bdb4cef891e300b3dd5d8fce27dc316793c717dabe29464eb"
    private let cloud = URL(string: "https://cloud.example.com/nextcloud")!

    private func importJane(into store: NKClientIdentityStore) throws -> NKClientIdentity {
        try store.importPKCS12(ClientCertificateFixtures.intermediate, password: ClientCertificateFixtures.password)
    }

    private func importJohn(into store: NKClientIdentityStore) throws -> NKClientIdentity {
        try store.importPKCS12(ClientCertificateFixtures.root, password: ClientCertificateFixtures.password)
    }

    private func presented(_ store: NKClientIdentityStore, host: String, port: Int = 443, account: String? = nil, distinguishedNames: [Data] = []) -> String? {
        if case .identity(_, _, let fingerprint) = store.resolution(for: NKClientCertificateHost(host: host, port: port), distinguishedNames: distinguishedNames, account: account) {
            return fingerprint
        }

        return nil
    }

    // MARK: - Import

    @Test func importDescribesTheCertificate() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()

        let identity = try importJane(into: store)

        #expect(identity.fingerprint == Self.janeFingerprint)
        #expect(identity.subject == "Jane Doe")
        #expect(identity.issuer == "Test Intermediate CA A")
        #expect(identity.hasIntermediates)
        #expect(identity.isExpired == false)
        #expect(identity.isMissing == false)
        #expect(store.identity(fingerprint: identity.fingerprint) == identity)
    }

    @Test func importKeepsIntermediatesWithoutRoot() throws {
        let imported = try NKClientIdentityStore.parsePKCS12(ClientCertificateFixtures.intermediate, password: ClientCertificateFixtures.password)

        #expect(imported.intermediates.count == 1)
        #expect(imported.intermediates.first.map { SecCertificateCopySubjectSummary($0) as String? } == "Test Intermediate CA A")

        let direct = try NKClientIdentityStore.parsePKCS12(ClientCertificateFixtures.root, password: ClientCertificateFixtures.password)

        #expect(direct.intermediates.isEmpty)
    }

    @Test func importWithoutChainKeepsTheStoredChain() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)

        let copy = try store.importPKCS12(ClientCertificateFixtures.leafOnly, password: ClientCertificateFixtures.password)

        #expect(copy.fingerprint == jane.fingerprint)
        #expect(copy.hasIntermediates)

        guard case .identity(_, let intermediates, _) = store.resolution(for: NKClientCertificateHost(host: "cloud.example.com", port: 443), distinguishedNames: [], account: "a") else {
            Issue.record("No identity for the account")
            return
        }

        #expect(intermediates.count == 1)
    }

    @Test func importWithChainCompletesALeafOnlyImport() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let leafOnly = try store.importPKCS12(ClientCertificateFixtures.leafOnly, password: ClientCertificateFixtures.password)

        #expect(leafOnly.hasIntermediates == false)
        #expect(try importJane(into: store).hasIntermediates)
        #expect(store.identity(fingerprint: leafOnly.fingerprint)?.hasIntermediates == true)
    }

    @Test func importReadsTheExpiry() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()

        let identity = try store.importPKCS12(ClientCertificateFixtures.expired, password: ClientCertificateFixtures.password)

        #expect(identity.isExpired)
        #expect(identity.notValidAfter == Date(timeIntervalSince1970: 1_577_836_800))
    }

    @Test func importFailuresAreMapped() {
        let (store, _) = ClientCertificateFixtures.makeStore()

        #expect(throws: NKClientIdentityError.wrongPasswordOrUnsupportedFormat) {
            try store.importPKCS12(ClientCertificateFixtures.intermediate, password: "wrong")
        }

        #expect(throws: NKClientIdentityError.passwordRequired) {
            try store.importPKCS12(ClientCertificateFixtures.intermediate, password: "")
        }

        #expect(throws: NKClientIdentityError.unsupportedFormat) {
            try store.importPKCS12(Data("not a certificate".utf8), password: "secret")
        }
    }

    @Test func errorMessagesAreDistinct() {
        let errors: [NKClientIdentityError] = [.wrongPasswordOrUnsupportedFormat, .unsupportedFormat, .passwordRequired, .accessGroupMisconfigured, .noIdentity, .multipleIdentities, .keychain(errSecInteractionNotAllowed), .keychain(errSecIO)]
        let messages = Set(errors.compactMap(\.errorDescription))

        #expect(messages.count == errors.count)
        #expect(NKClientIdentityError(keychainStatus: errSecMissingEntitlement) == .accessGroupMisconfigured)
        #expect(NKClientIdentityError.keychain(errSecInteractionNotAllowed).isKeychainLocked)
    }

    @Test func unboundImportsAreRemovedAfterADay() throws {
        let clock = TestClock()
        let (store, keychain) = ClientCertificateFixtures.makeStore { clock.now() }

        try importJane(into: store)
        clock.advance(by: NKClientIdentityStore.loginAttemptLifetime + 1)
        try importJohn(into: store)

        #expect(keychain.identityCount == 1)
        #expect(store.identity(fingerprint: Self.janeFingerprint) == nil)
    }

    // MARK: - Host policy

    @Test func identityIsPresentedOnlyToItsHostAndPort() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)

        #expect(presented(store, host: "cloud.example.com", account: "a") == jane.fingerprint)
        #expect(presented(store, host: "CLOUD.example.com") == jane.fingerprint)
        #expect(presented(store, host: "cloud.example.com", account: "b") == jane.fingerprint)
        #expect(presented(store, host: "cloud.example.com", port: 8443, account: "a") == nil)
        #expect(presented(store, host: "evil.example.org", account: "a") == nil)
        #expect(store.identity(for: URL(string: "https://cloud.example.com")!)?.fingerprint == jane.fingerprint)
        #expect(store.identity(for: URL(string: "http://cloud.example.com")!) == nil)
    }

    @Test func allowedHostsExtendOnlyTheirAccount() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)
        store.setAllowedHosts([URL(string: "https://office.example.com")!], forAccount: "a")

        #expect(presented(store, host: "office.example.com", account: "a") == jane.fingerprint)
        #expect(presented(store, host: "office.example.com", account: "b") == nil)
        #expect(presented(store, host: "office.example.com") == nil)
    }

    @Test func editorHostsIncludeTheDocumentServers() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)
        let capabilities = NKCapabilities.Capabilities()

        capabilities.richDocumentsServers = [try #require(URL(string: "https://collabora.example.com:9980")), try #require(URL(string: "wss://[2001:db8::1]"))]

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)
        store.allowEditorHosts(of: try #require(URL(string: "https://office.example.com/edit")), capabilities: capabilities, forAccount: "a")

        let answer = store.resolve(TestAuthenticationChallengeSender.challenge(host: "collabora.example.com", port: 9980), account: "a")

        #expect(answer.disposition == .useCredential)
        #expect(presented(store, host: "office.example.com", account: "a") == jane.fingerprint)
        #expect(presented(store, host: "[2001:db8::1]", account: "a") == jane.fingerprint)
        #expect(presented(store, host: "collabora.example.com", account: "a") == nil)
        #expect(presented(store, host: "collabora.example.com", port: 9980, account: "b") == nil)

        store.allowEditorHosts(of: cloud, capabilities: nil, forAccount: "a")

        #expect(presented(store, host: "office.example.com", account: "a") == nil)
    }

    @Test func loginAttemptCoversItsHostsUntilItExpires() throws {
        let clock = TestClock()
        let (store, keychain) = ClientCertificateFixtures.makeStore { clock.now() }
        let jane = try importJane(into: store)

        try store.setLoginAttempt(jane.fingerprint, hosts: [cloud])
        try store.setLoginAttempt(jane.fingerprint, hosts: [URL(string: "https://poll.example.com:8443/login/v2/poll")!])

        #expect(presented(store, host: "cloud.example.com") == jane.fingerprint)
        #expect(presented(store, host: "poll.example.com", port: 8443) == jane.fingerprint)
        #expect(presented(store, host: "poll.example.com") == nil)

        clock.advance(by: NKClientIdentityStore.loginAttemptLifetime + 1)

        #expect(presented(store, host: "cloud.example.com") == nil)
        #expect(keychain.identityCount == 1)

        try store.removeUnusedIdentities()

        #expect(keychain.identityCount == 0)
    }

    @Test func accountIdentityComesFirstThenLoginAttempts() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)
        let john = try importJohn(into: store)

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)
        try store.setLoginAttempt(john.fingerprint, hosts: [cloud])

        #expect(presented(store, host: "cloud.example.com", account: "a") == jane.fingerprint)
        #expect(presented(store, host: "cloud.example.com") == john.fingerprint)
        #expect(presented(store, host: "cloud.example.com", account: "b") == john.fingerprint)
    }

    @Test func bindingEndsOtherLoginAttemptsOnTheHost() throws {
        let (store, keychain) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)
        let john = try importJohn(into: store)

        try store.setLoginAttempt(john.fingerprint, hosts: [cloud])
        try store.setLoginAttempt(jane.fingerprint, hosts: [cloud])
        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)

        #expect(presented(store, host: "cloud.example.com") == jane.fingerprint)
        #expect(keychain.identityCount == 1)
    }

    @Test func newestLoginAttemptReplacesOlderOnesOnItsHosts() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)
        let john = try importJohn(into: store)
        let rootB = try #require(NKCertificateDERReader(der: johnCertificate())).issuer

        try store.setLoginAttempt(john.fingerprint, hosts: [cloud, URL(string: "https://other.example.com")!])
        try store.setLoginAttempt(jane.fingerprint, hosts: [cloud])

        #expect(presented(store, host: "cloud.example.com", distinguishedNames: [rootB]) == jane.fingerprint)
        #expect(presented(store, host: "other.example.com") == john.fingerprint)

        try store.setLoginAttempt(jane.fingerprint, hosts: [URL(string: "https://other.example.com")!])

        #expect(presented(store, host: "other.example.com") == jane.fingerprint)
        #expect(store.identity(fingerprint: john.fingerprint) == nil)
    }

    @Test func loginPresentsItsImportOverAnotherAccountsCertificate() throws {
        let (store, keychain) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)
        let rootA = try #require(NKClientIdentityStore.parsePKCS12(ClientCertificateFixtures.intermediate, password: ClientCertificateFixtures.password).intermediates.first)
        let rootAName = try #require(NKCertificateDERReader(der: SecCertificateCopyData(rootA) as Data)).issuer

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)

        let john = try importJohn(into: store)

        try store.setLoginAttempt(john.fingerprint, hosts: [cloud])

        #expect(presented(store, host: "cloud.example.com", distinguishedNames: [rootAName]) == john.fingerprint)
        #expect(presented(store, host: "cloud.example.com", account: "a", distinguishedNames: [rootAName]) == jane.fingerprint)
        #expect(keychain.identityCount == 2)
    }

    @Test func loginAttemptReplacesTheIdentityKeptForTheHost() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)
        let rootA = try #require(NKClientIdentityStore.parsePKCS12(ClientCertificateFixtures.intermediate, password: ClientCertificateFixtures.password).intermediates.first)
        let rootAName = try #require(NKCertificateDERReader(der: SecCertificateCopyData(rootA) as Data)).issuer

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)
        try store.unbind(account: "a", deleteIdentity: false)

        let john = try importJohn(into: store)

        try store.setLoginAttempt(john.fingerprint, hosts: [cloud])

        #expect(presented(store, host: "cloud.example.com", distinguishedNames: [rootAName]) == john.fingerprint)
    }

    @Test func certificateAuthoritiesChooseAmongOtherAccounts() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)
        let john = try importJohn(into: store)
        let rootB = try #require(NKCertificateDERReader(der: johnCertificate())).issuer
        let unknown = Data([0x30, 0x00])

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)
        try store.bind(john.fingerprint, account: "b", serverURL: cloud)

        #expect(presented(store, host: "cloud.example.com", distinguishedNames: [rootB]) == john.fingerprint)
        #expect(store.identity(for: cloud)?.fingerprint == john.fingerprint)
        #expect(presented(store, host: "cloud.example.com", distinguishedNames: [unknown]) == jane.fingerprint)
        #expect(store.identity(for: cloud)?.fingerprint == jane.fingerprint)
        #expect(presented(store, host: "cloud.example.com", account: "a", distinguishedNames: [rootB]) == jane.fingerprint)
    }

    @Test func newAccountPresentsTheCertificateImportedForItsLogin() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let john = try importJohn(into: store)
        let rootB = try #require(NKCertificateDERReader(der: johnCertificate())).issuer

        try store.bind(john.fingerprint, account: "a", serverURL: cloud)

        let jane = try importJane(into: store)

        try store.setLoginAttempt(jane.fingerprint, hosts: [cloud])

        #expect(presented(store, host: "cloud.example.com", account: "new", distinguishedNames: [rootB]) == jane.fingerprint)
    }

    private func johnCertificate() throws -> Data {
        let imported = try NKClientIdentityStore.parsePKCS12(ClientCertificateFixtures.root, password: ClientCertificateFixtures.password)

        return SecCertificateCopyData(imported.certificate) as Data
    }

    // MARK: - Bindings

    @Test func unbindDemotesOrDeletes() throws {
        let (store, keychain) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)
        try store.unbind(account: "a", deleteIdentity: false)

        #expect(store.identity(forAccount: "a") == nil)
        #expect(presented(store, host: "cloud.example.com") == jane.fingerprint)

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)
        try store.unbind(account: "a", deleteIdentity: true)

        #expect(presented(store, host: "cloud.example.com") == nil)
        #expect(keychain.identityCount == 0)
    }

    @Test func bindingReplacesTheIdentityKeptForTheHost() throws {
        let (store, keychain) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)
        try store.unbind(account: "a", deleteIdentity: false)

        let john = try importJohn(into: store)

        try store.bind(john.fingerprint, account: "a", serverURL: cloud)

        #expect(presented(store, host: "cloud.example.com") == john.fingerprint)
        #expect(keychain.identityCount == 1)
    }

    @Test func sharedIdentitySurvivesRemovingOneAccount() throws {
        let (store, keychain) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)
        try store.bind(jane.fingerprint, account: "b", serverURL: cloud)
        try store.unbind(account: "a", deleteIdentity: true)

        #expect(keychain.identityCount == 1)
        #expect(store.identity(forAccount: "b")?.fingerprint == jane.fingerprint)
    }

    @Test func replacingDeletesThePreviousIdentity() throws {
        let (store, keychain) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)
        let john = try importJohn(into: store)

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)
        try store.bind(john.fingerprint, account: "a", serverURL: cloud)

        #expect(keychain.identityCount == 1)
        #expect(store.identity(forAccount: "a")?.fingerprint == john.fingerprint)
    }

    @Test func missingIdentityIsReported() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)
        try store.keychain.deleteIdentity(label: store.label(for: jane.fingerprint))

        #expect(store.identity(forAccount: "a")?.isMissing == true)
        #expect(presented(store, host: "cloud.example.com", account: "a") == nil)
    }

    @Test func removeAllClearsTheStore() throws {
        let (store, keychain) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)
        try store.removeAll()

        #expect(keychain.identityCount == 0)
        #expect(store.identity(forAccount: "a") == nil)
        #expect(presented(store, host: "cloud.example.com") == nil)
    }

    @Test func unreadableBindingsAreNotTreatedAsEmpty() throws {
        let (store, keychain) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)

        try keychain.setData(Data("garbage".utf8), service: store.bindingsService, account: NKClientIdentityStore.bindingsAccount)

        #expect(throws: NKClientIdentityError.self) {
            try store.bind(jane.fingerprint, account: "a", serverURL: cloud)
        }

        #expect(keychain.identityCount == 1)
    }

    @Test func everyChangeBumpsTheGeneration() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let initial = store.generation
        let jane = try importJane(into: store)

        #expect(store.generation == initial + 1)

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)
        try store.unbind(account: "a", deleteIdentity: true)

        #expect(store.generation == initial + 3)
    }

    // MARK: - Challenges

    @Test func challengeIsAnsweredWithIdentityAndIntermediates() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)
        let host = "\(UUID().uuidString.lowercased()).example.com"

        try store.bind(jane.fingerprint, account: "a", serverURL: try #require(URL(string: "https://\(host)")))

        let answer = store.resolve(TestAuthenticationChallengeSender.challenge(host: host), account: "a")

        #expect(answer.disposition == .useCredential)
        #expect(answer.credential?.identity != nil)
        #expect(answer.credential?.certificates.count == 1)
        #expect(NKClientCertificateChallengeLog.shared.state(for: URL(string: "https://\(host)"))?.presentedFingerprint == jane.fingerprint)

        let other = store.resolve(TestAuthenticationChallengeSender.challenge(host: "other-\(host)"), account: "a")

        #expect(other.disposition == .performDefaultHandling)
        #expect(other.credential == nil)
        #expect(NKClientCertificateChallengeLog.shared.state(for: URL(string: "https://other-\(host)"))?.presentedIdentity == false)

        let trust = store.resolve(TestAuthenticationChallengeSender.challenge(host: host, authenticationMethod: NSURLAuthenticationMethodServerTrust), account: "a")

        #expect(trust.disposition == .performDefaultHandling)
    }

    @Test func lockedKeychainCancelsTheChallenge() throws {
        let (store, keychain) = ClientCertificateFixtures.makeStore()
        let jane = try importJane(into: store)

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)
        keychain.fail(with: errSecInteractionNotAllowed)

        let answer = store.resolve(TestAuthenticationChallengeSender.challenge(host: "cloud.example.com"), account: "a")

        #expect(answer.disposition == .cancelAuthenticationChallenge)
    }
}
