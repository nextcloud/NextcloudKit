// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Security
@testable import NextcloudKit

///
/// A server trust protection space carrying a trust built in tests, which the public initializer can't set.
///
final class TestServerTrustProtectionSpace: URLProtectionSpace, @unchecked Sendable {
    private let trust: SecTrust

    init(host: String, trust: SecTrust) {
        self.trust = trust
        super.init(host: host, port: 443, protocol: NSURLProtectionSpaceHTTPS, realm: nil, authenticationMethod: NSURLAuthenticationMethodServerTrust)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var serverTrust: SecTrust? {
        trust
    }

    ///
    /// A server trust challenge for the leaf certificate of `ClientCertificateRoot.p12`, which the system doesn't trust.
    ///
    static func untrustedChallenge(host: String) throws -> URLAuthenticationChallenge {
        let certificate = try NKClientIdentityCredential(pkcs12: ClientCertificateFixtures.root, password: ClientCertificateFixtures.password).certificate
        var trust: SecTrust?

        guard SecTrustCreateWithCertificates(certificate, SecPolicyCreateSSL(true, host as CFString), &trust) == errSecSuccess, let trust else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(errSecParam))
        }

        return URLAuthenticationChallenge(protectionSpace: TestServerTrustProtectionSpace(host: host, trust: trust), proposedCredential: nil, previousFailureCount: 0, failureResponse: nil, error: nil, sender: TestAuthenticationChallengeSender())
    }
}
