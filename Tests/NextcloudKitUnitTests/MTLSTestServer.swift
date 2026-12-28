// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS) || os(visionOS)

import Foundation
import Network
import Security

///
/// A TLS server on a free loopback port that can require client certificates and answers every request with one fixed HTTP response.
///
final class MTLSTestServer: @unchecked Sendable {
    enum Response {
        /// A 200 with a `status.php` body.
        case status

        /// The 400 page nginx shows when `ssl_verify_client` is `optional` and no certificate was sent.
        case nginxNoCertificate

        /// A 403, e.g. of the terms of service app.
        case forbidden
    }

    private let listener: NWListener
    private let lock: NSLock
    private let receivedChains: NSMutableArray

    private(set) var port: UInt16 = 0

    var url: URL {
        URL(string: "https://localhost:\(port)")!
    }

    /// The certificate chains clients sent, leaf first, one per handshake that sent one.
    var clientCertificateChains: [[SecCertificate]] {
        lock.withLock { receivedChains.compactMap { $0 as? [SecCertificate] } }
    }

    ///
    /// Starts the server.
    ///
    /// - Parameters:
    ///   - requiresClientCertificate: Whether a client certificate is asked for and required; otherwise none is asked for,
    ///     since `sec_protocol_options_set_peer_authentication_optional` isn't available on Apple platforms.
    ///   - trustedRoots: The only certificates client chains may end at.
    ///
    init(requiresClientCertificate: Bool, trustedRoots: [SecCertificate], response: Response = .status) async throws {
        let server = try ClientCertificateFixtures.identityAndRoots(of: ClientCertificateFixtures.mtlsServer)
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions

        guard let identity = sec_identity_create(server.identity) else { throw POSIXError(.EINVAL) }

        let queue = DispatchQueue(label: "MTLSTestServer")
        let lock = NSLock()
        let receivedChains = NSMutableArray()

        sec_protocol_options_set_local_identity(options, identity)
        sec_protocol_options_set_peer_authentication_required(options, requiresClientCertificate)
        sec_protocol_options_set_verify_block(options, { metadata, trust, complete in
            var chain: [SecCertificate] = []

            sec_protocol_metadata_access_peer_certificate_chain(metadata) { certificate in
                chain.append(sec_certificate_copy_ref(certificate).takeRetainedValue())
            }

            lock.withLock { receivedChains.add(chain) }

            complete(Self.evaluate(sec_trust_copy_ref(trust).takeRetainedValue(), roots: trustedRoots))
        }, queue)

        let parameters = NWParameters(tls: tls)
        parameters.requiredInterfaceType = .loopback

        self.lock = lock
        self.receivedChains = receivedChains
        listener = try NWListener(using: parameters, on: .any)

        listener.newConnectionHandler = { [queue] connection in
            Self.serve(connection, response: response, queue: queue)
        }

        port = try await start(on: queue)
    }

    deinit {
        listener.cancel()
    }

    private func start(on queue: DispatchQueue) async throws -> UInt16 {
        let resumed = NSLock()
        var didResume = false

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<UInt16, Error>) in
            let resume: (Result<UInt16, Error>) -> Void = { result in
                let first = resumed.withLock {
                    defer { didResume = true }

                    return didResume == false
                }

                if first {
                    continuation.resume(with: result)
                }
            }

            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready:
                    if let port = listener.port?.rawValue {
                        resume(.success(port))
                    } else {
                        resume(.failure(POSIXError(.EADDRNOTAVAIL)))
                    }

                case .failed(let error):
                    resume(.failure(error))

                case .cancelled:
                    resume(.failure(CancellationError()))

                default:
                    break
                }
            }

            listener.start(queue: queue)
        }
    }

    /// Accepts any chain that ends at one of `roots`.
    private static func evaluate(_ trust: SecTrust, roots: [SecCertificate]) -> Bool {
        SecTrustSetPolicies(trust, SecPolicyCreateBasicX509())
        SecTrustSetAnchorCertificates(trust, roots as CFArray)
        SecTrustSetAnchorCertificatesOnly(trust, true)

        return SecTrustEvaluateWithError(trust, nil)
    }

    private static func serve(_ connection: NWConnection, response: Response, queue: DispatchQueue) {
        connection.start(queue: queue)
        receiveRequest(on: connection, buffer: Data(), response: response)
    }

    private static func receiveRequest(on connection: NWConnection, buffer: Data, response: Response) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
            var buffer = buffer

            if let data {
                buffer.append(data)
            }

            if buffer.range(of: Data("\r\n\r\n".utf8)) != nil {
                connection.send(content: httpResponse(response), completion: .contentProcessed { _ in
                    connection.cancel()
                })
            } else if isComplete || error != nil {
                connection.cancel()
            } else {
                receiveRequest(on: connection, buffer: buffer, response: response)
            }
        }
    }

    private static func httpResponse(_ response: Response) -> Data {
        let status: String
        let contentType: String
        let body: String

        switch response {
        case .status:
            status = "200 OK"
            contentType = "application/json"
            body = #"{"installed":true,"maintenance":false,"needsDbUpgrade":false,"version":"31.0.0.0","versionstring":"31.0.0","edition":"","productname":"Nextcloud","extendedSupport":false}"#

        case .nginxNoCertificate:
            status = "400 Bad Request"
            contentType = "text/html"
            body = """
            <html>
            <head><title>400 No required SSL certificate was sent</title></head>
            <body>
            <center><h1>400 Bad Request</h1></center>
            <center>No required SSL certificate was sent</center>
            <hr><center>nginx</center>
            </body>
            </html>

            """

        case .forbidden:
            status = "403 Forbidden"
            contentType = "application/json"
            body = "{}"
        }

        let head = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"

        return Data((head + body).utf8)
    }
}

#endif
