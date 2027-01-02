// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A member of a team.
public struct NKTeamMember: Decodable, Sendable, Hashable {
    public let singleId: String
    public let userId: String?
    public let displayName: String

    /// Raw member type, see `NKTeamMemberType`.
    public let userType: Int

    /// Raw member level, see `NKTeamRole`.
    public let level: Int

    /// Raw member status, see `NKTeamMemberStatus`.
    public let status: String

    public init(singleId: String,
                userId: String? = nil,
                displayName: String = "",
                userType: Int = NKTeamMemberType.user.rawValue,
                level: Int = NKTeamRole.member.rawValue,
                status: String = NKTeamMemberStatus.member.rawValue) {
        self.singleId = singleId
        self.userId = userId
        self.displayName = displayName
        self.userType = userType
        self.level = level
        self.status = status
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        singleId = try container.decode(String.self, forKey: .singleId)
        userId = try container.decodeIfPresent(String.self, forKey: .userId)
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName) ?? ""
        userType = try container.decodeIfPresent(Int.self, forKey: .userType) ?? 0
        level = try container.decodeIfPresent(Int.self, forKey: .level) ?? 0
        status = try container.decodeIfPresent(String.self, forKey: .status) ?? ""
    }

    public var role: NKTeamRole {
        NKTeamRole(level: level)
    }

    public var type: NKTeamMemberType? {
        NKTeamMemberType(rawValue: userType)
    }

    public var memberStatus: NKTeamMemberStatus? {
        NKTeamMemberStatus(rawValue: status)
    }

    public var isInvited: Bool {
        memberStatus == .invited
    }

    public var isPendingRequest: Bool {
        memberStatus == .requesting
    }

    /// Invited, requesting, or still at level 0 (none), so not yet a full member.
    public var isPending: Bool {
        isInvited || isPendingRequest || level < NKTeamRole.member.rawValue
    }

    private enum CodingKeys: String, CodingKey {
        case singleId, userId, displayName, userType, level, status
    }
}
