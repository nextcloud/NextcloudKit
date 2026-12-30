// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS) || os(visionOS)

import Foundation
import Security

///
/// An identity with its certificate and the intermediate certificates sent along.
///
struct NKClientIdentityCredential {
    let identity: SecIdentity
    let certificate: SecCertificate
    let intermediates: [SecCertificate]

    /// What the app gets to see of it.
    var clientIdentity: NKClientIdentity {
        NKClientIdentity(certificate: certificate, hasIntermediates: intermediates.isEmpty == false)
    }

    ///
    /// The names a server may list as acceptable certificate authorities for this identity.
    ///
    var issuerNames: [Data] {
        var names: [Data] = []

        if let leaf = NKCertificateDERReader(der: SecCertificateCopyData(certificate) as Data) {
            names.append(leaf.issuer)
        }

        for intermediate in intermediates {
            if let reader = NKCertificateDERReader(der: SecCertificateCopyData(intermediate) as Data) {
                names += [reader.subject, reader.issuer]
            }
        }

        return names
    }
}

extension NKClientIdentityCredential {
    /// Reads a PKCS #12 file, which must hold exactly one identity.
    init(pkcs12 data: Data, password: String) throws(NKClientIdentityError) {
        var items: CFArray?
        let status = SecPKCS12Import(data as CFData, [kSecImportExportPassphrase as String: password] as CFDictionary, &items)

        guard status == errSecSuccess else { throw NKClientIdentityError(importStatus: status, password: password) }

        let entries = items as? [[String: Any]] ?? []
        let identities: [SecIdentity] = entries.compactMap { entry in
            guard let value = entry[kSecImportItemIdentity as String], CFGetTypeID(value as CFTypeRef) == SecIdentityGetTypeID() else { return nil }

            // swiftlint:disable:next force_cast
            return (value as! SecIdentity)
        }

        guard identities.count < 2 else { throw .multipleIdentities }

        guard let identity = identities.first else { throw .noIdentity }

        var certificate: SecCertificate?
        SecIdentityCopyCertificate(identity, &certificate)

        guard let certificate else { throw .noIdentity }

        let chain = entries.flatMap { $0[kSecImportItemCertChain as String] as? [SecCertificate] ?? [] }

        self.init(identity: identity, certificate: certificate, intermediates: Self.orderedIntermediates(for: certificate, from: chain))
    }

    ///
    /// The certificates from the one that issued the leaf upwards, without the leaf and without a self-signed root.
    ///
    private static func orderedIntermediates(for leaf: SecCertificate, from certificates: [SecCertificate]) -> [SecCertificate] {
        var pool: [(certificate: SecCertificate, names: NKCertificateDERReader)] = []
        var seen: Set<Data> = [SecCertificateCopyData(leaf) as Data]

        for certificate in certificates {
            let der = SecCertificateCopyData(certificate) as Data

            if seen.insert(der).inserted, let names = NKCertificateDERReader(der: der) {
                pool.append((certificate, names))
            }
        }

        var result: [SecCertificate] = []
        var current = NKCertificateDERReader(der: SecCertificateCopyData(leaf) as Data)

        while let names = current, names.issuer != names.subject,
              let index = pool.firstIndex(where: { $0.names.subject == names.issuer }) {
            let issuer = pool.remove(at: index)

            guard issuer.names.issuer != issuer.names.subject else { break }

            result.append(issuer.certificate)
            current = issuer.names
        }

        return result
    }
}

#endif
