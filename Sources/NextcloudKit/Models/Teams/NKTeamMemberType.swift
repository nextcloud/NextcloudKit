// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Kind of a team member, as the Circles app numbers it.
public enum NKTeamMemberType: Int, Sendable, CaseIterable {
    case user = 1
    case group = 2
    case mail = 4
    case contact = 8
    case circle = 16

    /// Maps a sharee's share type; `nil` for types a team cannot hold, such as federated users.
    public init?(shareType: NKShare.ShareType) {
        switch shareType {
        case .user:
            self = .user
        case .group:
            self = .group
        case .email:
            self = .mail
        case .team:
            self = .circle
        default:
            return nil
        }
    }

    public init?(shareType: Int) {
        guard let type = NKShare.ShareType(rawValue: shareType) else { return nil }

        self.init(shareType: type)
    }
}
