// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Alamofire
import Foundation

///
/// Keeps replaced Alamofire sessions alive until their requests finish.
///
/// Never invalidated explicitly: releasing a session cancels what's still running, and a request on an invalidated session fails.
///
final class NKRetiringSessions: @unchecked Sendable {
    static let shared = NKRetiringSessions()

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.nextcloud.nextcloudkit.retiringsessions", qos: .utility)
    private let checkInterval: TimeInterval
    private let timeout: TimeInterval
    private var sessions: [(session: Alamofire.Session, account: String?, date: Date)] = []
    private var isCheckScheduled = false

    init(checkInterval: TimeInterval = 30, timeout: TimeInterval = 30 * 60) {
        self.checkInterval = checkInterval
        self.timeout = timeout
    }

    var count: Int {
        lock.perform { sessions.count }
    }

    ///
    /// - Parameter account: The account whose data session this was, so its tasks can still be listed.
    ///
    func retire(_ session: Alamofire.Session, account: String? = nil) {
        let shouldSchedule = lock.perform {
            sessions.append((session, account, Date()))

            defer { isCheckScheduled = true }

            return isCheckScheduled == false
        }

        if shouldSchedule {
            scheduleCheck()
        }
    }

    func sessions(account: String) -> [Alamofire.Session] {
        lock.perform { sessions.filter { $0.account == account }.map(\.session) }
    }

    private func scheduleCheck() {
        queue.asyncAfter(deadline: .now() + checkInterval) { [weak self] in
            self?.releaseFinishedSessions()
        }
    }

    ///
    /// Releases the sessions without tasks, and those past the timeout.
    ///
    func releaseFinishedSessions(completion: (@Sendable () -> Void)? = nil) {
        let snapshot = lock.perform { sessions }
        let group = DispatchGroup()

        for entry in snapshot {
            let session = entry.session
            let isPastTimeout = Date().timeIntervalSince(entry.date) > timeout

            group.enter()

            session.session.getAllTasks { tasks in
                if tasks.isEmpty || isPastTimeout {
                    self.lock.perform {
                        self.sessions.removeAll { $0.session === session }
                    }
                }

                group.leave()
            }
        }

        group.notify(queue: queue) {
            let shouldSchedule = self.lock.perform {
                self.isCheckScheduled = self.sessions.isEmpty == false

                return self.isCheckScheduled
            }

            if shouldSchedule {
                self.scheduleCheck()
            }

            completion?()
        }
    }
}
