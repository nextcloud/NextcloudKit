// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
@testable import NextcloudKit

///
/// PKCS #12 test files, all with the password `secret`, and stores that keep them in memory.
///
/// - `ClientCertificateIntermediate.p12`: "Jane Doe", issued by "Test Intermediate CA A" under "Test Root CA A", with both CA certificates.
/// - `ClientCertificateRoot.p12`: "John Roe", issued directly by "Test Root CA B".
/// - `ClientCertificateExpired.p12`: "Expired User", issued by "Test Root CA B", expired on 1 January 2020.
///
enum ClientCertificateFixtures {
    static let password = "secret"

    static var intermediate: Data {
        data("ClientCertificateIntermediate")
    }

    static var root: Data {
        data("ClientCertificateRoot")
    }

    static var expired: Data {
        data("ClientCertificateExpired")
    }

    private static func data(_ name: String) -> Data {
        // swiftlint:disable:next force_try force_unwrapping
        try! Data(contentsOf: Bundle.module.url(forResource: name, withExtension: "p12")!)
    }

    ///
    /// A store with an in-memory keychain and its own app group defaults.
    ///
    static func makeStore(now: @escaping @Sendable () -> Date = { Date() }) -> (store: NKClientIdentityStore, keychain: NKInMemoryClientIdentityKeychain) {
        let keychain = NKInMemoryClientIdentityKeychain()
        let store = NKClientIdentityStore(keychain: keychain, groupIdentifier: "test.\(UUID().uuidString)", now: now)

        return (store, keychain)
    }
}
