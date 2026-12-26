// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS) || os(visionOS)

import Foundation
import Security

///
/// The keychain operations ``NKClientIdentityStore`` relies on, so its logic can be tested without keychain entitlements.
///
protocol NKClientIdentityKeychain: Sendable {
    ///
    /// Stores the identity under the label. Succeeds when its certificate or key is stored already, e.g. for a renewed certificate.
    ///
    func addIdentity(_ identity: SecIdentity, label: String) throws(NKClientIdentityError)

    func identity(label: String) throws(NKClientIdentityError) -> SecIdentity?

    ///
    /// Deletes the certificate, and its private key unless another stored certificate shares it.
    ///
    func deleteIdentity(label: String) throws(NKClientIdentityError)

    /// The labels of all stored identities that start with the prefix.
    func identityLabels(prefix: String) throws(NKClientIdentityError) -> [String]

    func data(service: String, account: String) throws(NKClientIdentityError) -> Data?

    func setData(_ data: Data, service: String, account: String) throws(NKClientIdentityError)

    /// Deletes the item, or all of the service's items when `account` is `nil`.
    func deleteData(service: String, account: String?) throws(NKClientIdentityError)
}

#endif
