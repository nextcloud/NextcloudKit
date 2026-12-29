// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS) || os(visionOS)

///
/// What happens to the client certificate of a removed account.
///
public enum NKClientIdentityRemoval: Sendable {
    /// Deletes the certificate, unless it is still bound elsewhere, e.g. to another account.
    case delete

    /// Keeps the certificate for the account's server, so logging in again needs no import, e.g. after the server revoked the account's password.
    case keepForServer

    /// Leaves the certificate bound to the account while the server still has to hear about the removal, e.g. to confirm a remote wipe.
    /// Report the account again with ``delete`` afterwards; otherwise the next launch deletes the certificate.
    case deferred
}

#endif
