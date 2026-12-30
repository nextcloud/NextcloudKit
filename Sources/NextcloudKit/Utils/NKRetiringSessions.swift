// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Alamofire
import Foundation

///
/// Keeps replaced Alamofire sessions for 30 minutes, so their running requests can finish.
///
/// Never invalidated explicitly: releasing a session cancels what's still running, and a request on an invalidated session fails.
///
final class NKRetiringSessions: @unchecked Sendable {
    static let shared = NKRetiringSessions()

    private let lock = NSLock()
    private var sessions: [(session: Alamofire.Session, account: String?)] = []

    ///
    /// - Parameter account: The account whose data session this was, so its tasks can still be listed.
    ///
    func retire(_ session: Alamofire.Session, account: String? = nil) {
        lock.perform { sessions.append((session, account)) }

        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 30 * 60) {
            self.lock.perform { self.sessions.removeAll { $0.session === session } }
        }
    }

    func sessions(account: String) -> [Alamofire.Session] {
        lock.perform { sessions.filter { $0.account == account }.map(\.session) }
    }
}
