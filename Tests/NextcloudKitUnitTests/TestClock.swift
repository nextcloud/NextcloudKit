// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

///
/// A clock tests move forward by hand.
///
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date()

    func now() -> Date {
        lock.lock()
        defer { lock.unlock() }

        return date
    }

    func advance(by interval: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }

        date += interval
    }
}
