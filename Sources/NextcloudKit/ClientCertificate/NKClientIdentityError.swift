// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS) || os(visionOS)

import Foundation
import Security

///
/// Why importing, storing or reading a client certificate failed.
///
public enum NKClientIdentityError: Error, Equatable, Sendable, LocalizedError {
    /// The password is wrong, or the file uses encryption this system can't read.
    case wrongPasswordOrUnsupportedFormat

    /// The file isn't a PKCS #12 file this system can read.
    case unsupportedFormat

    /// The file needs a password. Files without one aren't supported.
    case passwordRequired

    /// The keychain access group is missing from the app's entitlements.
    case accessGroupMisconfigured

    /// The file contains no certificate with its private key.
    case noIdentity

    /// The file contains more than one certificate with a private key.
    case multipleIdentities

    /// Any other keychain failure.
    case keychain(OSStatus)

    init(importStatus status: OSStatus, password: String) {
        switch status {
        case errSecPassphraseRequired:
            self = .passwordRequired

        case errSecPkcs12VerifyFailure, errSecAuthFailed:
            self = password.isEmpty ? .passwordRequired : .wrongPasswordOrUnsupportedFormat

        case errSecDecode:
            self = password.isEmpty ? .passwordRequired : .unsupportedFormat

        default:
            self.init(keychainStatus: status)
        }
    }

    init(keychainStatus status: OSStatus) {
        switch status {
        case errSecMissingEntitlement:
            self = .accessGroupMisconfigured

        default:
            self = .keychain(status)
        }
    }

    /// Whether the keychain can't be read yet, e.g. before the first unlock after a restart.
    public var isKeychainLocked: Bool {
        self == .keychain(errSecInteractionNotAllowed)
    }

    public var errorDescription: String? {
        switch self {
        case .wrongPasswordOrUnsupportedFormat:
            return Self.withLegacyHint(NSLocalizedString("The password is wrong, or the certificate file isn't supported.", bundle: .module, comment: "Error message when a client certificate file can't be opened with the entered password."))

        case .unsupportedFormat:
            return Self.withLegacyHint(NSLocalizedString("The certificate file isn't supported.", bundle: .module, comment: "Error message when a client certificate file can't be read."))

        case .passwordRequired:
            return NSLocalizedString("The certificate file needs a password. Files without a password aren't supported.", bundle: .module, comment: "Error message when a client certificate file is imported without a password.")

        case .accessGroupMisconfigured:
            return NSLocalizedString("The app can't store certificates. Its keychain access is misconfigured.", bundle: .module, comment: "Error message when the app lacks the keychain entitlement for client certificates.")

        case .noIdentity:
            return NSLocalizedString("The file contains no certificate with a private key.", bundle: .module, comment: "Error message when a client certificate file has no identity.")

        case .multipleIdentities:
            return NSLocalizedString("The file contains more than one certificate with a private key. Export only one.", bundle: .module, comment: "Error message when a client certificate file has several identities.")

        case .keychain(let status):
            if isKeychainLocked {
                return NSLocalizedString("The certificate can't be read while the device is locked.", bundle: .module, comment: "Error message when the keychain is not available yet.")
            }

            let format = NSLocalizedString("The certificate couldn't be stored (error %d).", bundle: .module, comment: "Error message for an unexpected keychain failure. %d is the error code.")

            return String(format: format, Int(status))
        }
    }

    /// iOS 17 only reads PKCS #12 files with the older encryption OpenSSL 3 no longer uses by default.
    private static func withLegacyHint(_ message: String) -> String {
        if #available(iOS 18, visionOS 2, *) {
            return message
        }

        let hint = NSLocalizedString("If the file was exported with OpenSSL 3, export it again with the -legacy option.", bundle: .module, comment: "Hint on iOS 17 for client certificate files with modern encryption. Keep -legacy untranslated.")

        return message + " " + hint
    }
}

#endif
