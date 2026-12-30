// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

///
/// A sender for authentication challenges built in tests, which are answered through completion handlers instead.
///
final class TestAuthenticationChallengeSender: NSObject, URLAuthenticationChallengeSender {
    func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
    func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
    func cancel(_ challenge: URLAuthenticationChallenge) {}

    ///
    /// A challenge of the host, e.g. for `NSURLAuthenticationMethodClientCertificate`.
    ///
    static func challenge(host: String, port: Int = 443, authenticationMethod: String = NSURLAuthenticationMethodClientCertificate) -> URLAuthenticationChallenge {
        let space = URLProtectionSpace(host: host, port: port, protocol: NSURLProtectionSpaceHTTPS, realm: nil, authenticationMethod: authenticationMethod)

        return URLAuthenticationChallenge(protectionSpace: space, proposedCredential: nil, previousFailureCount: 0, failureResponse: nil, error: nil, sender: TestAuthenticationChallengeSender())
    }
}
