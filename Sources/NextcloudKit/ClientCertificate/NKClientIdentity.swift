// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS) || os(visionOS)

import CryptoKit
import Foundation
import Security

///
/// A client certificate with its private key, as stored by ``NKClientIdentityStore``.
///
public struct NKClientIdentity: Sendable, Hashable, Identifiable {
    /// The SHA-256 fingerprint of the certificate, as lowercase hex. Identifies the identity in the store.
    public let fingerprint: String

    /// The certificate's subject summary, usually its common name.
    public let subject: String?

    /// The common name or organization of the certificate's issuer.
    public let issuer: String?

    public let notValidAfter: Date?

    /// Whether intermediate certificates are stored and sent along with the certificate.
    public let hasIntermediates: Bool

    /// Bound to an account but gone from the keychain, e.g. after restoring a backup onto another device. Needs a re-import.
    public let isMissing: Bool

    public var id: String {
        fingerprint
    }

    public var isExpired: Bool {
        guard let notValidAfter else { return false }

        return notValidAfter < Date()
    }

    init(fingerprint: String, subject: String?, issuer: String?, notValidAfter: Date?, hasIntermediates: Bool, isMissing: Bool) {
        self.fingerprint = fingerprint
        self.subject = subject
        self.issuer = issuer
        self.notValidAfter = notValidAfter
        self.hasIntermediates = hasIntermediates
        self.isMissing = isMissing
    }

    init(certificate: SecCertificate, hasIntermediates: Bool) {
        let der = SecCertificateCopyData(certificate) as Data
        let reader = NKCertificateDERReader(der: der)
        var notValidAfter = reader?.notValidAfter

        if #available(iOS 18, visionOS 2, *), let date = SecCertificateCopyNotValidAfterDate(certificate) as Date? {
            notValidAfter = date
        }

        self.init(fingerprint: Self.fingerprint(ofDER: der),
                  subject: SecCertificateCopySubjectSummary(certificate) as String?,
                  issuer: reader.flatMap { NKCertificateDERReader.summary(ofName: $0.issuer) },
                  notValidAfter: notValidAfter,
                  hasIntermediates: hasIntermediates,
                  isMissing: false)
    }

    static func missing(fingerprint: String) -> NKClientIdentity {
        NKClientIdentity(fingerprint: fingerprint, subject: nil, issuer: nil, notValidAfter: nil, hasIntermediates: false, isMissing: true)
    }

    static func fingerprint(of certificate: SecCertificate) -> String {
        fingerprint(ofDER: SecCertificateCopyData(certificate) as Data)
    }

    static func fingerprint(ofDER der: Data) -> String {
        SHA256.hash(data: der).map { String(format: "%02x", $0) }.joined()
    }
}

#endif
