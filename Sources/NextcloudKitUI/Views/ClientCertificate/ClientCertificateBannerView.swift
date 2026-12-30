// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import LucidBanner
import SwiftUI

///
/// The card of the ``ClientCertificateBanner``.
///
struct ClientCertificateBannerView: View {
    struct Account: Identifiable {
        let id: String
        let name: String
        let host: String
    }

    @ObservedObject var state: LucidBannerState

    let hasCertificate: Bool
    let otherAccounts: [Account]
    let canAddAccount: Bool
    let onRepair: () -> Void
    let onSwitch: (_ account: String) -> Void
    let onAdd: () -> Void
    let onRemove: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 15) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "person.badge.key.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.red)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 7) {
                    Text(verbatim: state.payload.title ?? "")
                        .font(.headline)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)

                    Text(verbatim: state.payload.subtitle ?? "")
                        .font(.subheadline)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)

                    Text(verbatim: state.payload.footnote ?? "")
                        .font(.footnote)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            buttons
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .padding(12)
        .modifier(CardBackground())
    }

    private var buttons: some View {
        VStack(spacing: 8) {
            Button(action: onRepair) {
                Group {
                    if hasCertificate {
                        Text("Replace Certificate…", bundle: .module, comment: "Button label which imports a client certificate in place of the current one.")
                    } else {
                        Text("Import Certificate…", bundle: .module, comment: "Button label which imports a client certificate.")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            // Side by side at equal width while the longer title fits on one line, stacked otherwise.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    accountButtons(isSideBySide: true)
                }

                VStack(spacing: 8) {
                    accountButtons(isSideBySide: false)
                }
            }
            .buttonStyle(.bordered)

            if !state.payload.blocksTouches {
                Button(action: onClose) {
                    Text("Close", bundle: .module, comment: "Button label which closes a banner.")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    ///
    /// Switch Account, or Add Account when there is no other one, and Remove Account.
    ///
    @ViewBuilder
    private func accountButtons(isSideBySide: Bool) -> some View {
        if !otherAccounts.isEmpty {
            Menu {
                ForEach(otherAccounts) { account in
                    Button {
                        onSwitch(account.id)
                    } label: {
                        Text(verbatim: account.name)
                        Text(verbatim: account.host)
                    }
                }
            } label: {
                buttonLabel(switchTitle, isSideBySide: isSideBySide)
            }
        } else if canAddAccount {
            Button(action: onAdd) {
                buttonLabel(addTitle, isSideBySide: isSideBySide)
            }
        }

        Button(role: .destructive, action: onRemove) {
            buttonLabel(removeTitle, isSideBySide: isSideBySide)
        }
    }

    ///
    /// Side by side, both labels take the width of the longer title, so the buttons stay equal and `ViewThatFits` stacks them when it doesn't fit.
    ///
    private func buttonLabel(_ title: String, isSideBySide: Bool) -> some View {
        ZStack {
            if isSideBySide {
                Text(verbatim: otherAccounts.isEmpty ? addTitle : switchTitle).hidden()
                Text(verbatim: removeTitle).hidden()
            }

            Text(verbatim: title)
        }
        .lineLimit(isSideBySide ? 1 : nil)
        .frame(maxWidth: .infinity)
    }

    private var switchTitle: String {
        String(localized: "Switch Account", bundle: .module, comment: "Button label which opens the list of the other accounts.")
    }

    private var addTitle: String {
        String(localized: "Add Account", bundle: .module, comment: "Button label which opens the login for another account.")
    }

    private var removeTitle: String {
        String(localized: "Remove Account", bundle: .module, comment: "Button label which removes an account from the app.")
    }
}

private struct CardBackground: ViewModifier {
    private let shape = RoundedRectangle(cornerRadius: 25)

    func body(content: Content) -> some View {
        let card = content.background(Color(.systemBackground).opacity(0.36), in: shape)

        Group {
            if #available(iOS 26, *) {
                card.glassEffect(.regular, in: shape)
            } else {
                card.background(.ultraThinMaterial, in: shape)
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 10, x: 0, y: 4)
    }
}

#Preview {
    ClientCertificateBannerView(
        state: LucidBannerState(payload: LucidBannerPayload(
            title: "Access Refused",
            subtitle: "This server may need a client certificate. If your administrator gave you one, import it.",
            footnote: "Jane Doe · cloud.example.com"
        )),
        hasCertificate: false,
        otherAccounts: [],
        canAddAccount: true
    ) {} onSwitch: { _ in } onAdd: {} onRemove: {} onClose: {}
    .padding()
}
