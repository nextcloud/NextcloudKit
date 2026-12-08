// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Security
import Testing
@testable import NextcloudKit

///
/// Tests for ``NKClientIdentityStore/answer(_:account:serverTrustEvaluator:)``, which web views and sessions forward their challenges to.
///
@Suite("Client identity store challenge answers")
struct NKClientIdentityStoreAnswerTests {
    private let host = "\(UUID().uuidString.lowercased()).example.com"

    private final class EvaluatedHosts: @unchecked Sendable {
        var hosts: [String] = []
    }

    @Test func clientCertificateChallengesAreResolved() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let john = try store.importPKCS12(ClientCertificateFixtures.root, password: ClientCertificateFixtures.password)

        try store.bind(john.fingerprint, account: "a", serverURL: try #require(URL(string: "https://\(host)")))

        let bound = store.answer(TestAuthenticationChallengeSender.challenge(host: host), account: "a")
        let other = store.answer(TestAuthenticationChallengeSender.challenge(host: "other-\(host)"), account: "a")

        #expect(bound.disposition == .useCredential)
        #expect(bound.credential?.identity != nil)
        #expect(other.disposition == .performDefaultHandling)
        #expect(other.credential == nil)
    }

    @Test func untrustedServerWithoutEvaluatorGetsDefaultHandling() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()

        let answer = store.answer(try TestServerTrustProtectionSpace.untrustedChallenge(host: host), account: nil)

        #expect(answer.disposition == .performDefaultHandling)
        #expect(answer.credential == nil)
    }

    @Test func untrustedServerIsTrustedWhenTheEvaluatorApproves() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let evaluated = EvaluatedHosts()

        let answer = store.answer(try TestServerTrustProtectionSpace.untrustedChallenge(host: host), account: nil) { _, host in
            evaluated.hosts.append(host)

            return true
        }

        #expect(answer.disposition == .useCredential)
        #expect(answer.credential != nil)
        #expect(evaluated.hosts == [host])
    }

    @Test func untrustedServerIsCancelledWhenTheEvaluatorRefuses() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()

        let answer = store.answer(try TestServerTrustProtectionSpace.untrustedChallenge(host: host), account: nil) { _, _ in false }

        #expect(answer.disposition == .cancelAuthenticationChallenge)
        #expect(answer.credential == nil)
    }

    @Test func otherChallengesGetDefaultHandling() {
        let (store, _) = ClientCertificateFixtures.makeStore()

        let answer = store.answer(TestAuthenticationChallengeSender.challenge(host: host, authenticationMethod: NSURLAuthenticationMethodHTTPBasic), account: nil) { _, _ in true }

        #expect(answer.disposition == .performDefaultHandling)
    }
}
