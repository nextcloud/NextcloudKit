// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

///
/// Tests for the stores apps use in their own tests: in memory, or in the keychain under a namespace of their own.
///
@Suite("Client identity store isolation")
struct NKClientIdentityStoreIsolationTests {
    private let cloud = URL(string: "https://cloud.example.com")!

    @Test func inMemoryStoreWorksWithoutTheKeychain() throws {
        let store = NKClientIdentityStore.inMemory(groupIdentifier: "test.\(UUID().uuidString)")
        let jane = try store.importPKCS12(ClientCertificateFixtures.intermediate, password: ClientCertificateFixtures.password)

        try store.bind(jane.fingerprint, account: "a", serverURL: cloud)

        #expect(store.identity(forAccount: "a") == jane)
        #expect(store.generation == 2)

        try store.removeAll()

        #expect(store.identity(forAccount: "a") == nil)
    }

    @Test func inMemoryStoresKeepTheirGenerationOutOfStandardDefaults() throws {
        let key = "com.nextcloud.mtls.inmemory.generation"
        let standardGeneration = UserDefaults.standard.integer(forKey: key)
        let first = NKClientIdentityStore.inMemory()
        let second = NKClientIdentityStore.inMemory()

        try first.importPKCS12(ClientCertificateFixtures.intermediate, password: ClientCertificateFixtures.password)

        #expect(first.generation == 1)
        #expect(second.generation == 0)
        #expect(UserDefaults.standard.integer(forKey: key) == standardGeneration)
    }

    @Test func namespacesKeepStoresInOneKeychainApart() throws {
        let keychain = NKInMemoryClientIdentityKeychain()
        let group = "test.\(UUID().uuidString)"
        let app = NKClientIdentityStore(keychain: keychain, groupIdentifier: group)
        let test = NKClientIdentityStore(keychain: keychain, groupIdentifier: group, namespace: "com.nextcloud.mtls.test")
        let john = try app.importPKCS12(ClientCertificateFixtures.root, password: ClientCertificateFixtures.password)
        let jane = try test.importPKCS12(ClientCertificateFixtures.intermediate, password: ClientCertificateFixtures.password)

        try app.bind(john.fingerprint, account: "a", serverURL: cloud)
        try test.bind(jane.fingerprint, account: "a", serverURL: cloud)

        let appGeneration = app.generation

        try test.removeAll()

        #expect(test.identity(forAccount: "a") == nil)
        #expect(app.identity(forAccount: "a") == john)
        #expect(app.generation == appGeneration)
        #expect(keychain.identityCount == 1)
        #expect(app.changeNotificationName != test.changeNotificationName)
    }

    @Test func systemKeychainStoreKeepsItsItemNames() {
        let app = NKClientIdentityStore(accessGroup: "group", groupIdentifier: "test.app")
        let test = NKClientIdentityStore(accessGroup: "group", groupIdentifier: "test.app", namespace: "com.example.test")

        // Changing the defaults would orphan the identities apps already stored.
        #expect(app.storage.labelPrefix == "com.nextcloud.mtls.identity.")
        #expect(app.storage.chainService == "com.nextcloud.mtls.chain")
        #expect(app.storage.bindingsService == "com.nextcloud.mtls.bindings")
        #expect(app.changeNotificationName == "com.nextcloud.mtls.changed.test.app")

        #expect(test.storage.labelPrefix == "com.example.test.identity.")
        #expect(test.storage.chainService == "com.example.test.chain")
        #expect(test.storage.bindingsService == "com.example.test.bindings")
        #expect(test.changeNotificationName == "com.example.test.changed.test.app")
    }
}
