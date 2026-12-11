// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKit

///
/// A delegate that relies on every default implementation of ``NextcloudKitDelegate``.
///
final class TestNextcloudKitDelegate: NextcloudKitDelegate, @unchecked Sendable {}
