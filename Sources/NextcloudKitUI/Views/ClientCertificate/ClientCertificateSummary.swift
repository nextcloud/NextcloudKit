// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKit
import SwiftUI

///
/// Rows describing a client certificate: its subject, issuer and expiry, with a warning when it has expired.
///
struct ClientCertificateSummary: View {
    let identity: NKClientIdentity

    var body: some View {
        LabeledContent {
            Text(verbatim: identity.subject ?? "–")
        } label: {
            Text("Issued to", bundle: .module, comment: "Label of the subject of a client certificate.")
        }

        LabeledContent {
            Text(verbatim: identity.issuer ?? "–")
        } label: {
            Text("Issued by", bundle: .module, comment: "Label of the issuer of a client certificate.")
        }

        if let notValidAfter = identity.notValidAfter {
            LabeledContent {
                Text(notValidAfter, format: .dateTime.year().month().day())
                    .foregroundStyle(identity.isExpired ? .red : .secondary)
            } label: {
                Text("Expires", bundle: .module, comment: "Label of the expiry date of a client certificate.")
            }
        }

        if identity.isExpired {
            Label {
                Text("This certificate has expired. Ask your administrator for a new one.", bundle: .module, comment: "Warning shown for an expired client certificate.")
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
    }
}

///
/// Explains which server receives a client certificate and that it stays on this device.
///
struct ClientCertificateScopeNote: View {
    let serverURL: URL?

    var body: some View {
        if let host = serverURL?.host {
            Text("Only \(host) receives this certificate. It stays on this device and doesn't move to a new one.", bundle: .module, comment: "Explanation that a client certificate is presented only to one server and isn't transferred to a new device. The placeholder is the server's host name.")
        }
    }
}
