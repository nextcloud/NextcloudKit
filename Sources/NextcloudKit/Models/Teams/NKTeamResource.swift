// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// An item shared with a team, such as a folder, Talk room or Deck board.
public struct NKTeamResource: Decodable, Sendable, Hashable {
    public let id: String
    public let label: String
    public let url: String
    public let iconSvg: String?
    public let iconURL: String?
    public let iconEmoji: String?
    public let provider: NKTeamResourceProvider

    public init(id: String,
                label: String,
                url: String,
                iconSvg: String? = nil,
                iconURL: String? = nil,
                iconEmoji: String? = nil,
                provider: NKTeamResourceProvider) {
        self.id = id
        self.label = label
        self.url = url
        self.iconSvg = iconSvg
        self.iconURL = iconURL
        self.iconEmoji = iconEmoji
        self.provider = provider
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        // Providers send the id as a string or a number.
        if let intId = try? container.decode(Int.self, forKey: .id) {
            id = String(intId)
        } else {
            id = try container.decode(String.self, forKey: .id)
        }

        label = try container.decodeIfPresent(String.self, forKey: .label) ?? ""
        url = try container.decodeIfPresent(String.self, forKey: .url) ?? ""
        iconSvg = try container.decodeIfPresent(String.self, forKey: .iconSvg)
        iconURL = try container.decodeIfPresent(String.self, forKey: .iconURL)
        iconEmoji = try container.decodeIfPresent(String.self, forKey: .iconEmoji)
        provider = try container.decode(NKTeamResourceProvider.self, forKey: .provider)
    }

    private enum CodingKeys: String, CodingKey {
        case id, label, url, iconSvg, iconURL, iconEmoji, provider
    }
}
