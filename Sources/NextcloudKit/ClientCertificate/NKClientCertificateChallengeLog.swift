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
        /// The fingerprint of the identity presented at the host's last client certificate challenge, nil if none was.
        var presentedFingerprint: String?

        /// Whether the host answered without an identity, so it doesn't require one.
        var succeededWithoutIdentity = false

        /// Whether the host answered after the presented identity was sent, so it accepts that identity.
        var acceptedPresentedIdentity = false

        /// Handshakes that asked for a certificate since the host last answered or another identity was presented.
        var challengesSinceResponse = 0

        /// Whether an identity was presented at the host's last client certificate challenge.
        var presentedIdentity: Bool {
            presentedFingerprint != nil
        }
    }

    private let lock = NSLock()
    private var states: [NKClientCertificateHost: State] = [:]

    func recordChallenge(host: NKClientCertificateHost, presentedFingerprint: String?) {
        lock.perform {
            var state = states[host] ?? State(presentedFingerprint: presentedFingerprint)

            if state.presentedFingerprint != presentedFingerprint {
                state.presentedFingerprint = presentedFingerprint
                state.acceptedPresentedIdentity = false
                state.challengesSinceResponse = 0
            }

            state.challengesSinceResponse += 1
            states[host] = state
        }
    }

    ///
    /// Records an HTTP response, which means the TLS handshake succeeded. Statuses proxies use for missing certificates don't count.
    ///
    func recordResponse(url: URL?, statusCode: Int) {
        guard [400, 403, 495, 496].contains(statusCode) == false, let url, let host = NKClientCertificateHost(url: url) else { return }

        lock.perform {
            guard let state = states[host] else { return }

            states[host]?.challengesSinceResponse = 0

            if state.presentedIdentity {
                states[host]?.acceptedPresentedIdentity = true
            } else {
                states[host]?.succeededWithoutIdentity = true
            }
        }
    }

    func state(for url: URL?) -> State? {
        guard let url, let host = NKClientCertificateHost(url: url) else { return nil }

        return lock.perform { states[host] }
    }
}

///
/// The host and port client certificates are bound to. Subpath installs share their host's binding.
///
package struct NKClientCertificateHost: Hashable, Sendable, CustomStringConvertible {
    let host: String
    let port: Int

    init(host: String, port: Int) {
        self.host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        self.port = port > 0 ? port : 443
    }

    package init?(url: URL) {
        guard let host = url.host, host.isEmpty == false else { return nil }

        let scheme = url.scheme?.lowercased()
        let defaultPort = scheme == "http" || scheme == "ws" ? 80 : 443

        self.init(host: host, port: url.port ?? defaultPort)
    }

    package var description: String {
        "\(host):\(port)"
    }
}
