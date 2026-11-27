// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

///
/// Tests for how sessions use the client identity store.
///
@Suite("Client certificates in sessions")
struct NextcloudKitClientCertificateTests {
    private let account = "jane \(UUID().uuidString) https://cloud.example.com"
    private let serverURL = URL(string: "https://cloud.example.com")!

    private func makeNextcloudKit(store: NKClientIdentityStore? = nil) -> NextcloudKit {
        let nextcloudKit = NextcloudKit()

        nextcloudKit.setup(groupIdentifier: "test.\(UUID().uuidString)", clientIdentityStore: store)
        nextcloudKit.appendSession(account: account, urlBase: serverURL.absoluteString, user: "jane", userId: "jane", password: "secret", userAgent: "Test", groupIdentifier: "test")

        return nextcloudKit
    }

    @Test func laterSetupKeepsTheStore() {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let nextcloudKit = makeNextcloudKit(store: store)
        let earlierCopy = nextcloudKit.nkCommonInstance

        nextcloudKit.setup(groupIdentifier: "test", clientIdentityStore: nil)
        nextcloudKit.setup(groupIdentifier: "test")

        #expect(nextcloudKit.nkCommonInstance.clientIdentityStore === store)
        #expect(earlierCopy.clientIdentityStore === store)
    }

    @Test func sessionDelegatesAnswerClientCertificateChallenges() async throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let identity = try store.importPKCS12(ClientCertificateFixtures.root, password: ClientCertificateFixtures.password)
        let nextcloudKit = makeNextcloudKit(store: store)

        try store.bind(identity.fingerprint, account: account, serverURL: serverURL)

        let challenge = TestAuthenticationChallengeSender.challenge(host: "cloud.example.com")
        let sessionDelegate = NextcloudKitSessionDelegate(nkCommonInstance: nextcloudKit.nkCommonInstance, account: account)
        let backgroundDelegate = NKBackground(nkCommonInstance: nextcloudKit.nkCommonInstance, account: account)

        let foreground = await withCheckedContinuation { continuation in
            sessionDelegate.urlSession(URLSession.shared, didReceive: challenge) { disposition, credential in
                continuation.resume(returning: (disposition, credential))
            }
        }

        let background = await withCheckedContinuation { continuation in
            backgroundDelegate.urlSession(URLSession.shared, didReceive: challenge) { disposition, credential in
                continuation.resume(returning: (disposition, credential))
            }
        }

        #expect(foreground.0 == .useCredential)
        #expect(foreground.1?.identity != nil)
        #expect(background.0 == .useCredential)
    }
}
