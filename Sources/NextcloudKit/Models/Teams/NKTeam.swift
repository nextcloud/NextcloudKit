// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A team (circle) as returned by the Circles app.
public struct NKTeam: Decodable, Sendable, Hashable, Identifiable {
    /// The team's `singleId`.
    public let id: String
    public let name: String
    public let displayName: String
    public let description: String
    public let population: Int
    public let url: String

    /// The current user's membership, `nil` when they are not part of the team.
    public let initiator: NKTeamMember?

    public init(id: String,
                name: String,
                displayName: String,
                description: String = "",
                population: Int = 0,
                url: String = "",
                initiator: NKTeamMember? = nil) {
        self.id = id
        self.name = name
        self.displayName = displayName
        self.description = description
        self.population = population
        self.url = url
        self.initiator = initiator
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decode(String.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName) ?? name
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        population = try container.decodeIfPresent(Int.self, forKey: .population) ?? 0
        url = try container.decodeIfPresent(String.self, forKey: .url) ?? ""
        initiator = try container.decodeIfPresent(NKTeamMember.self, forKey: .initiator)
    }

    public var isInvitation: Bool {
        initiator?.isInvited == true
    }

    public var isPendingRequest: Bool {
        initiator?.isPendingRequest == true
    }

    public var isMember: Bool {
        initiator != nil && !isInvitation && !isPendingRequest
    }

    /// The current user's role, only when they are a member.
    public var role: NKTeamRole? {
        isMember ? initiator?.role : nil
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, displayName, description, population, url, initiator
    }
}
