// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

///
/// Remembers, per host and for this process, how client certificate challenges were answered, so errors can be classified.
///
final class NKClientCertificateChallengeLog: @unchecked Sendable {
    static let shared = NKClientCertificateChallengeLog()

    struct State: Equatable {
        /// Whether an identity was presented at the host's last client certificate challenge.
        var presentedIdentity: Bool

        /// Whether the host answered without an identity, so it doesn't require one.
        var succeededWithoutIdentity = false
    }

    private let lock = NSLock()
    private var states: [NKClientCertificateHost: State] = [:]

    func recordChallenge(host: NKClientCertificateHost, presentedIdentity: Bool) {
        lock.perform {
            states[host, default: State(presentedIdentity: presentedIdentity)].presentedIdentity = presentedIdentity
        }
    }

    ///
    /// Records an HTTP response, which means the TLS handshake succeeded. Statuses proxies use for missing certificates don't count.
    ///
    func recordResponse(url: URL?, statusCode: Int) {
        guard [400, 403, 495, 496].contains(statusCode) == false, let url, let host = NKClientCertificateHost(url: url) else { return }

        lock.perform {
            if states[host]?.presentedIdentity == false {
                states[host]?.succeededWithoutIdentity = true
            }
        }
    }

    func state(for url: URL?) -> State? {
        guard let url, let host = NKClientCertificateHost(url: url) else { return nil }

        return lock.perform { states[host] }
    }
}
