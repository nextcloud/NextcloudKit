// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

///
/// The host and port client certificates are bound to. Subpath installs share their host's binding.
///
struct NKClientCertificateHost: Hashable, Sendable, CustomStringConvertible {
    let host: String
    let port: Int

    init(host: String, port: Int) {
        self.host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        self.port = port > 0 ? port : 443
    }

    init?(url: URL) {
        guard let host = url.host, host.isEmpty == false else { return nil }

        let scheme = url.scheme?.lowercased()
        let defaultPort = scheme == "http" || scheme == "ws" ? 80 : 443

        self.init(host: host, port: url.port ?? defaultPort)
    }

    var description: String {
        "\(host):\(port)"
    }
}
