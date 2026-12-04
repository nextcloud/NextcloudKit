// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

extension View {
    ///
    /// Show an alert whenever `message` is set, and clear it once dismissed.
    ///
    func errorAlert(message: Binding<String?>) -> some View {
        alert("Error", isPresented: Binding {
            message.wrappedValue != nil
        } set: { isPresented in
            if isPresented == false {
                message.wrappedValue = nil
            }
        }) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
