// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Membership status of a team member.
public enum NKTeamMemberStatus: String, Sendable, CaseIterable {
    case invited = "Invited"
    case requesting = "Requesting"
    case member = "Member"
    case blocked = "Blocked"
}
