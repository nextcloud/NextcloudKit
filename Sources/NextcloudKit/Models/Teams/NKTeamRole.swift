// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A team member's role; raw values are the minimum Circles level for it.
public enum NKTeamRole: Int, Sendable, CaseIterable, Comparable {
    case member = 1
    case moderator = 4
    case admin = 8
    case owner = 9

    public init(level: Int) {
        if level >= NKTeamRole.owner.rawValue {
            self = .owner
        } else if level >= NKTeamRole.admin.rawValue {
            self = .admin
        } else if level >= NKTeamRole.moderator.rawValue {
            self = .moderator
        } else {
            self = .member
        }
    }

    /// Moderators and above can manage members.
    public var isManager: Bool {
        self >= .moderator
    }

    public static func < (lhs: NKTeamRole, rhs: NKTeamRole) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
