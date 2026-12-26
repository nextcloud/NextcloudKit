// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

///
/// The sign-up page of a provider. It closes by itself once the sign-up reached the login callback URL.
///
struct ProviderSignUpView: View {
    let model: WebLoginModel

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WebLoginPage(model: model, retryIdentifier: "retryProviderSignUp")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            dismiss()
                        } label: {
                            Text("Cancel", bundle: .module, comment: "Button label")
                        }
                        .accessibilityIdentifier("cancelProviderSignUp")
                    }
                }
        }
    }
}
