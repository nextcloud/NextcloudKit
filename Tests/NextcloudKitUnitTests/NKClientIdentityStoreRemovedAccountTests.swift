// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

///
/// Tests for what happens to the client certificate of an account the app removed.
///
@Suite("Client certificates of removed accounts")
struct NKClientIdentityStoreRemovedAccountTests {
    private let server = URL(string: "https://cloud.example.com/nextcloud")!
    private let elsewhere = URL(string: "https://elsewhere.example.com")!
    private let store: NKClientIdentityStore
    private let keychain: NKInMemoryClientIdentityKeychain

    /// The fingerprint of the certificate bound to the account "removed".
    private let fingerprint: String

    init() throws {
        (store, keychain) = ClientCertificateFixtures.makeStore()
        fingerprint = try store.importPKCS12(ClientCertificateFixtures.root, password: ClientCertificateFixtures.password).fingerprint

        try store.bind(fingerprint, account: "removed", serverURL: server)
    }

    private func setAccounts(_ accounts: [(account: String, serverURL: URL)]) {
        store.delegate = TestClientCertificateDelegate(accounts: accounts)
    }

    @Test("The certificate of a removed account is deleted")
    func deletes() {
        store.accountRemoved("removed")

        #expect(keychain.identityCount == 0)
        #expect(store.pendingRemovals.all.isEmpty)
    }

    @Test("A signed-out account's certificate stays for its server")
    func keepsForServer() {
        store.accountRemoved("removed", identity: .keepForServer)

        #expect(store.identity(forAccount: "removed") == nil)
        #expect(store.identity(for: server)?.fingerprint == fingerprint)
    }

    @Test("A deferred removal keeps the certificate until the account is reported again")
    func defers() {
        store.accountRemoved("removed", identity: .deferred)

        #expect(store.identity(forAccount: "removed")?.fingerprint == fingerprint)

        store.accountRemoved("removed")

        #expect(keychain.identityCount == 0)
        #expect(store.pendingRemovals.all.isEmpty)
    }

    @Test("A removal the app ended before finishing deletes the certificate at the next launch")
    func finishesDeferredRemoval() {
        setAccounts([])
        store.accountRemoved("removed", identity: .deferred)
        store.finishAccountRemovals()

        #expect(keychain.identityCount == 0)
        #expect(store.pendingRemovals.all.isEmpty)
    }

    @Test("A removal the keychain refused is finished at the next launch, the way it was asked for")
    func finishesFailedRemoval() {
        setAccounts([])
        keychain.fail(with: errSecInteractionNotAllowed)
        store.accountRemoved("removed", identity: .keepForServer)
        keychain.fail(with: nil)

        #expect(store.identity(forAccount: "removed")?.fingerprint == fingerprint)

        store.finishAccountRemovals()

        #expect(store.identity(forAccount: "removed") == nil)
        #expect(store.identity(for: server)?.fingerprint == fingerprint)
        #expect(store.pendingRemovals.all.isEmpty)
    }

    @Test("An account added again since keeps its certificate")
    func keepsReaddedAccount() {
        setAccounts([("removed", server)])
        store.accountRemoved("removed", identity: .deferred)
        store.finishAccountRemovals()

        #expect(store.identity(forAccount: "removed")?.fingerprint == fingerprint)
        #expect(store.pendingRemovals.all.isEmpty)
    }

    @Test("Removals are finished once per launch, as another window may be in the middle of a remote wipe")
    func finishesOnce() {
        setAccounts([])
        store.finishAccountRemovals()
        store.accountRemoved("removed", identity: .deferred)
        store.finishAccountRemovals()

        #expect(store.identity(forAccount: "removed")?.fingerprint == fingerprint)
    }

    @Test("Without the app's accounts nothing is finished")
    func finishesNothingWithoutDelegate() {
        store.accountRemoved("removed", identity: .deferred)
        store.finishAccountRemovals()

        #expect(store.identity(forAccount: "removed")?.fingerprint == fingerprint)
        #expect(store.pendingRemovals.all == ["removed": true])
    }

    @Test("A certificate whose account the app doesn't list is kept, as its database may have failed to open")
    func keepsUnlistedAccounts() {
        setAccounts([])
        store.finishAccountRemovals()

        #expect(store.identity(forAccount: "removed")?.fingerprint == fingerprint)
    }

    @Test("The certificate of a login that was never finished is deleted at a later launch")
    func deletesUnfinishedLogin() throws {
        let clock = TestClock()
        let (store, keychain) = ClientCertificateFixtures.makeStore { clock.now() }

        try store.importPKCS12(ClientCertificateFixtures.root, password: ClientCertificateFixtures.password)
        clock.advance(by: NKClientIdentityStore.loginAttemptLifetime + 1)

        store.delegate = TestClientCertificateDelegate()
        store.finishAccountRemovals()

        #expect(keychain.identityCount == 0)
    }

    @Test("Another account on the server that used the certificate without a binding keeps it", arguments: [true, false])
    func handsOver(isStillListed: Bool) {
        setAccounts([("other", server), ("elsewhere", elsewhere)] + (isStillListed ? [("removed", server)] : []))
        store.accountRemoved("removed")

        #expect(store.identity(forAccount: "removed") == nil)
        #expect(store.identity(forAccount: "other")?.fingerprint == fingerprint)
        #expect(store.identity(forAccount: "elsewhere") == nil)
    }

    @Test("A removed account's certificate isn't handed over when the server has another account with its own")
    func handsOverNothingNextToAnotherCertificate() throws {
        let other = try store.importPKCS12(ClientCertificateFixtures.intermediate, password: ClientCertificateFixtures.password)

        // Sorts after "removed", whose certificate the store would choose first for "unbound".
        try store.bind(other.fingerprint, account: "with own", serverURL: server)
        setAccounts([("with own", server), ("unbound", server)])
        store.accountRemoved("removed")

        #expect(store.identity(forAccount: "unbound") == nil)
        #expect(store.identity(for: server, account: "unbound")?.fingerprint == other.fingerprint)
    }
}
