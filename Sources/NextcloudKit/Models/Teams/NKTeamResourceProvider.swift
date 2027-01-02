// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The server app that provides a team resource.
public struct NKTeamResourceProvider: Decodable, Sendable, Hashable {
    public let id: String
    public let name: String
    public let icon: String?

    public init(id: String, name: String, icon: String? = nil) {
        self.id = id
        self.name = name
        self.icon = icon
    }

    /// `nil` for providers this library does not know.
    public var kind: NKTeamResourceProviderKind? {
        NKTeamResourceProviderKind(rawValue: id)
    }
}
