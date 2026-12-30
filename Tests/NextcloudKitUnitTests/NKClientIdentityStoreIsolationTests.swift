// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

///
/// Tests for the stores apps use in their own tests, in the keychain under a namespace of their own.
///
@Suite("Client identity store isolation")
struct NKClientIdentityStoreIsolationTests {
    private let cloud = URL(string: "https://cloud.example.com")!

    @Test func namespacesKeepStoresInOneKeychainApart() throws {
        let keychain = NKInMemoryClientIdentityKeychain()
        let group = "test.\(UUID().uuidString)"
        let app = NKClientIdentityStore(keychain: keychain, groupIdentifier: group)
        let test = NKClientIdentityStore(keychain: keychain, groupIdentifier: group, namespace: "com.nextcloud.mtls.test")
        let jane = try app.importPKCS12(ClientCertificateFixtures.intermediate, password: ClientCertificateFixtures.password)
        let john = try test.importPKCS12(ClientCertificateFixtures.root, password: ClientCertificateFixtures.password)

        try app.bind(jane.fingerprint, account: "a", serverURL: cloud)
        try test.bind(john.fingerprint, account: "a", serverURL: cloud)

        let appGeneration = app.generation

        try test.removeAll()

        #expect(test.identity(forAccount: "a") == nil)
        #expect(app.identity(forAccount: "a") == jane)
        #expect(app.generation == appGeneration)
        #expect(keychain.identityCount == 1)
    }

    @Test func systemKeychainStoreKeepsItsItemNames() {
        let app = NKClientIdentityStore(accessGroup: "group", groupIdentifier: "test.app")

        // Changing the defaults would orphan the identities apps already stored.
        #expect(app.storage.labelPrefix == "com.nextcloud.mtls.identity.")
        #expect(app.storage.chainService == "com.nextcloud.mtls.chain")
        #expect(app.storage.bindingsService == "com.nextcloud.mtls.bindings")
    }
}
