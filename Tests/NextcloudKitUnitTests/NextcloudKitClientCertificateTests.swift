// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Alamofire
import Foundation
import Testing
@testable import NextcloudKit

///
/// Tests for how sessions use the client identity store and start over when it changes.
///
@Suite("Client certificates in sessions")
struct NextcloudKitClientCertificateTests {
    private let account = "jane \(UUID().uuidString) https://cloud.example.com"
    private let serverURL = URL(string: "https://cloud.example.com")!

    private func makeNextcloudKit(store: NKClientIdentityStore? = nil) -> NextcloudKit {
        let nextcloudKit = NextcloudKit()

        nextcloudKit.setup(groupIdentifier: "test.\(UUID().uuidString)", clientIdentityStore: store, clientCertificateDelegate: nil)
        nextcloudKit.appendSession(account: account, urlBase: serverURL.absoluteString, user: "jane", userId: "jane", password: "secret", userAgent: "Test", groupIdentifier: "test")

        return nextcloudKit
    }

    @Test func resetReplacesDataSessionsAndKeepsBackgroundSessions() throws {
        let nextcloudKit = makeNextcloudKit()
        let before = try #require(nextcloudKit.nkCommonInstance.nksessions.session(forAccount: account))

        nextcloudKit.updateSession(account: account, password: "changed")
        nextcloudKit.resetSessions(account: account)

        let after = try #require(nextcloudKit.nkCommonInstance.nksessions.session(forAccount: account))

        #expect(after.sessionData !== before.sessionData)
        #expect(after.sessionDataNoCache !== before.sessionDataNoCache)
        #expect(after.sessionDownloadBackground === before.sessionDownloadBackground)
        #expect(after.sessionUploadBackground === before.sessionUploadBackground)
        #expect(after.password == "changed")
        #expect(after.sharedCookieStorage == before.sharedCookieStorage)
    }

    @Test func replacedDataSessionsStayListedForTheirAccount() throws {
        let nextcloudKit = makeNextcloudKit()
        let before = try #require(nextcloudKit.nkCommonInstance.nksessions.session(forAccount: account))

        nextcloudKit.resetSessions(account: account)

        let retired = NKRetiringSessions.shared.sessions(account: account)

        #expect(retired.contains { $0 === before.sessionData })
        #expect(retired.contains { $0 === before.sessionDataNoCache } == false)
    }

    @Test func unauthorizedSessionStartsOverAfterReset() {
        let nextcloudKit = makeNextcloudKit()
        let before = nextcloudKit.unauthorizedSession

        #expect(nextcloudKit.unauthorizedSession === before)

        nextcloudKit.resetUnauthorizedSession()

        #expect(nextcloudKit.unauthorizedSession !== before)
    }

    @Test func storeChangesResetSessions() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let nextcloudKit = makeNextcloudKit(store: store)
        let before = try #require(nextcloudKit.nkCommonInstance.nksessions.session(forAccount: account))
        let unauthorized = nextcloudKit.unauthorizedSession

        #expect(nextcloudKit.nkCommonInstance.nksessions.session(forAccount: account)?.sessionData === before.sessionData)

        try store.importPKCS12(ClientCertificateFixtures.root, password: ClientCertificateFixtures.password)

        #expect(nextcloudKit.nkCommonInstance.nksessions.session(forAccount: account)?.sessionData !== before.sessionData)
        #expect(nextcloudKit.unauthorizedSession !== unauthorized)
    }

    @Test func bindingAnIdentityResetsSessions() throws {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let identity = try store.importPKCS12(ClientCertificateFixtures.root, password: ClientCertificateFixtures.password)
        let nextcloudKit = makeNextcloudKit(store: store)
        let before = try #require(nextcloudKit.nkCommonInstance.nksessions.session(forAccount: account))
        let unauthorized = nextcloudKit.unauthorizedSession

        try store.bind(identity.fingerprint, account: account, serverURL: serverURL)

        #expect(store.identity(forAccount: account)?.fingerprint == identity.fingerprint)
        #expect(nextcloudKit.nkCommonInstance.nksessions.session(forAccount: account)?.sessionData !== before.sessionData)
        #expect(nextcloudKit.unauthorizedSession !== unauthorized)
    }

    @Test func laterSetupKeepsTheStoreAndItsDelegate() {
        let (store, _) = ClientCertificateFixtures.makeStore()
        let delegate = TestClientCertificateDelegate()
        let nextcloudKit = makeNextcloudKit(store: store)
        let earlierCopy = nextcloudKit.nkCommonInstance

        nextcloudKit.setup(groupIdentifier: "test", clientIdentityStore: store, clientCertificateDelegate: delegate)
        nextcloudKit.setup(groupIdentifier: "test", clientIdentityStore: nil, clientCertificateDelegate: nil)
        nextcloudKit.setup(groupIdentifier: "test")

        #expect(nextcloudKit.nkCommonInstance.clientIdentityStore === store)
        #expect(earlierCopy.clientIdentityStore === store)
        #expect(store.delegate === delegate)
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

    @Test func retiredSessionsAreReleasedOnceIdle() async {
        let retiring = NKRetiringSessions(checkInterval: 60, timeout: 60)

        retiring.retire(Alamofire.Session())

        #expect(retiring.count == 1)

        await withCheckedContinuation { continuation in
            retiring.releaseFinishedSessions {
                continuation.resume()
            }
        }

        #expect(retiring.count == 0)
    }
}
