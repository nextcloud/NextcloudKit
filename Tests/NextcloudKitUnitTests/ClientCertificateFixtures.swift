// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
@testable import NextcloudKit

///
/// PKCS #12 test files, all with the password `secret`, and stores that keep them in memory.
///
/// - `ClientCertificateIntermediate.p12`: "Jane Doe", issued by "Test Intermediate CA A" under "Test Root CA A", with both CA certificates.
/// - `ClientCertificateLeafOnly.p12`: the same "Jane Doe" certificate and key without the CA certificates.
/// - `ClientCertificateRoot.p12`: "John Roe", issued directly by "Test Root CA B".
/// - `ClientCertificateExpired.p12`: "Expired User", issued by "Test Root CA B", expired on 1 January 2020.
/// - `MTLSServer.p12`: "localhost" for `localhost` and `127.0.0.1`, issued by "Test mTLS Root CA", with that CA certificate.
/// - `MTLSClient.p12`: "mTLS Client", issued by "Test mTLS Root CA", with that CA certificate.
///
/// The mTLS files are valid for 100 years and were made with OpenSSL 3; the CA key was thrown away:
///
/// ```sh
/// openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 36500 -sha256 -subj "/O=Nextcloud Test/CN=Test mTLS Root CA" \
///     -addext "basicConstraints=critical,CA:true" -addext "keyUsage=critical,keyCertSign,cRLSign"
/// openssl req -newkey rsa:2048 -nodes -keyout server.key -out server.csr -subj "/O=Nextcloud Test/CN=localhost"
/// openssl x509 -req -in server.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out server.pem -days 36500 -sha256 -extfile <(printf \
///     "basicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\nsubjectAltName=DNS:localhost,IP:127.0.0.1")
/// openssl req -newkey rsa:2048 -nodes -keyout client.key -out client.csr -subj "/O=Nextcloud Test/CN=mTLS Client"
/// openssl x509 -req -in client.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out client.pem -days 36500 -sha256 -extfile <(printf \
///     "basicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=clientAuth")
/// openssl pkcs12 -export -legacy -inkey server.key -in server.pem -certfile ca.pem -passout pass:secret -name localhost -out MTLSServer.p12
/// openssl pkcs12 -export -legacy -inkey client.key -in client.pem -certfile ca.pem -passout pass:secret -name "mTLS Client" -out MTLSClient.p12
/// ```
///
enum ClientCertificateFixtures {
    static let password = "secret"

    static var intermediate: Data {
        data("ClientCertificateIntermediate")
    }

    static var leafOnly: Data {
        data("ClientCertificateLeafOnly")
    }

    static var root: Data {
        data("ClientCertificateRoot")
    }

    static var expired: Data {
        data("ClientCertificateExpired")
    }

    static var mtlsServer: Data {
        data("MTLSServer")
    }

    static var mtlsClient: Data {
        data("MTLSClient")
    }

    ///
    /// The identity of a PKCS #12 file and the self-signed CA certificates it carries.
    ///
    static func identityAndRoots(of data: Data) throws -> (identity: SecIdentity, roots: [SecCertificate]) {
        var items: CFArray?
        let status = SecPKCS12Import(data as CFData, [kSecImportExportPassphrase: password] as CFDictionary, &items)

        guard status == errSecSuccess, let item = (items as? [[CFString: Any]])?.first, let identity = item[kSecImportItemIdentity] else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }

        let chain = item[kSecImportItemCertChain] as? [SecCertificate] ?? []
        let roots = chain.filter { SecCertificateCopyNormalizedIssuerSequence($0) == SecCertificateCopyNormalizedSubjectSequence($0) }

        // swiftlint:disable:next force_cast
        return (identity as! SecIdentity, roots)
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
