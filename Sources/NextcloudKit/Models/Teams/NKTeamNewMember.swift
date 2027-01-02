// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A member to add to a team.
public struct NKTeamNewMember: Sendable, Hashable {
    /// User id, group id, email address or team `singleId`, depending on `type`.
    public let id: String
    public let type: NKTeamMemberType

    public init(id: String, type: NKTeamMemberType) {
        self.id = id
        self.type = type
    }
}
