// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

public extension NKError {
    /// Whether the server asks for a client certificate or refused the one sent, so importing one may help.
    var isClientCertificateError: Bool {
        kind == .clientCertificateRequired || kind == .clientCertificateRejected
    }

    /// Whether the failing host asked this process for a client certificate during a TLS handshake, so a 403 may be about one.
    var hostRequestedClientCertificate: Bool {
        NKClientCertificateChallengeLog.shared.state(for: failingURL) != nil
    }
}

///
/// Tells client certificate failures apart, using how this process answered the host's client certificate challenges.
///
/// Provisional until verified on devices against Apache, nginx and HAProxy: TLS 1.3 servers reject a certificate after the handshake,
/// which surfaces as a lost connection, and CFNetwork reports a 403 after a certificate was sent as a missing certificate.
///
extension NKError.Kind {
    init?(clientCertificateErrorCode code: Int, url: URL?) {
        let state = NKClientCertificateChallengeLog.shared.state(for: url)

        switch code {
        case NSURLErrorClientCertificateRejected:
            self = state?.presentedIdentity == false ? .clientCertificateRequired : .clientCertificateRejected

        case NSURLErrorClientCertificateRequired:
            self = state?.presentedIdentity == true ? .forbidden : .clientCertificateRequired

        case NSURLErrorSecureConnectionFailed, NSURLErrorNetworkConnectionLost:
            guard let state else { return nil }

            if state.presentedIdentity {
                // Apache with TLS 1.3 drops the connection when it refuses a certificate; a host that once accepted it just lost the connection.
                guard state.acceptedPresentedIdentity == false else { return nil }

                self = .clientCertificateRejected
            } else {
                // One drop can be the network; a server refusing the missing certificate drops CFNetwork's retries too.
                guard state.succeededWithoutIdentity == false, state.challengesSinceResponse > 1 else { return nil }

                self = .clientCertificateRequired
            }

        default:
            return nil
        }
    }

    ///
    /// nginx answers a missing or invalid certificate with a 400 and a fixed page.
    ///
    init?(clientCertificateResponseBody body: Data?) {
        guard let body, let text = String(data: body.prefix(4096), encoding: .utf8) else { return nil }

        if text.contains("No required SSL certificate was sent") {
            self = .clientCertificateRequired
        } else if text.contains("The SSL certificate error") {
            self = .clientCertificateRejected
        } else {
            return nil
        }
    }

    static func failingURL(of error: NSError) -> URL? {
        if let url = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL {
            return url
        }

        return (error.userInfo[NSURLErrorFailingURLStringErrorKey] as? String).flatMap(URL.init(string:))
    }
}
