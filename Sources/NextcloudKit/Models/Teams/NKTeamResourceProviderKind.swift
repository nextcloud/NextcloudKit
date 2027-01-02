// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Known team resource provider ids.
public enum NKTeamResourceProviderKind: String, Sendable, CaseIterable {
    case files
    case teamFolder = "groupfolders"
    case talk
    case deck
    case collectives
}
