// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

///
/// A step of the login that is retried once the user imported a client certificate.
///
enum LoginStep {
    /// The server check, the login flow request and its polling.
    case start(URL)

    /// Exchanging the one-time token of a scanned QR code for an app password.
    case exchangeOnetimeToken(LoginCredentials)

    /// Adding the account with these credentials.
    case complete(host: URL, name: String, password: String, restartsLoginIfUnauthorized: Bool)
}
