import Network
import UIKit

@MainActor
final class WebClipServer {
    private let listener: NWListener
    private var download: WebClipDownload
    private var connections: [NWConnection] = []
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid
    private var timeout: Task<Void, Never>?
    private var result: CheckedContinuation<Bool, Never>?

    init(profile: Data) throws {
        download = WebClipDownload(profile: profile)
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: parameters)
    }

    func install() async -> Bool {
        await withCheckedContinuation { continuation in
            result = continuation
            backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Home Screen icon") { [weak self] in
                MainActor.assumeIsolated { self?.finish(false) }
            }
            timeout = Task {
                try? await Task.sleep(for: .seconds(25))
                if !Task.isCancelled { finish(false) }
            }
            listener.stateUpdateHandler = { [weak self] state in
                MainActor.assumeIsolated {
                    switch state {
                    case .ready: self?.openURL()
                    case .failed: self?.finish(false)
                    default: break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated {
                    guard let self, self.result != nil else { return connection.cancel() }
                    self.connections.append(connection)
                    connection.start(queue: .main)
                    self.receive(connection, buffer: Data())
                }
            }
            listener.start(queue: .main)
        }
    }

    private func openURL() {
        guard let port = listener.port else { return finish(false) }
        Task {
            let opened = await download.open(port: port.rawValue) { url in
                guard result != nil else { return false }
                return await UIApplication.shared.open(url)
            }
            if !opened { finish(false) }
        }
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        let limit = 16 * 1024
        connection.receive(minimumIncompleteLength: 1, maximumLength: limit - buffer.count) { [weak self] data, _, done, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                let request = buffer + (data ?? Data())
                if request.range(of: Data("\r\n\r\n".utf8)) == nil {
                    if !done, error == nil, request.count < limit {
                        return self.receive(connection, buffer: request)
                    }
                } else if let response = self.download.response(to: request) {
                    self.listener.cancel()
                    connection.send(content: response, contentContext: .finalMessage, isComplete: true,
                                    completion: .contentProcessed { [weak self] error in
                        MainActor.assumeIsolated { self?.finish(error == nil) }
                    })
                    return
                }
                self.connections.removeAll { $0 === connection }
                connection.cancel()
            }
        }
    }

    private func finish(_ success: Bool) {
        guard let result else { return }
        self.result = nil
        timeout?.cancel()
        timeout = nil
        listener.cancel()
        connections.forEach { $0.cancel() }
        connections.removeAll()
        if backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
        result.resume(returning: success)
    }
}
