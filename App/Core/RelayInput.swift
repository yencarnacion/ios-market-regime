import Foundation
import KSPlayer

// Feed the decoder from the iOS networking stack, using the same cellular/VPN policy
// as quotes. The decoder reads synchronously on its own worker thread.
final class RelayInput: AbstractAVIOContext {
    private let gate = NSCondition()
    private let receiver = Receiver()
    private let session: URLSession
    private var bytes = Data()
    private var ended = false
    private var received = 0
    private var problem: String?
    private let capacity = 512 * 1024

    init(url: URL) {
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.allowsCellularAccess = true
        config.allowsExpensiveNetworkAccess = true
        config.allowsConstrainedNetworkAccess = true
        config.timeoutIntervalForRequest = 15
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config, delegate: receiver, delegateQueue: nil)
        super.init()
        receiver.owner = self
        session.dataTask(with: url).resume()
    }

    var progress: (bytes: Int, problem: String?) {
        gate.lock(); defer { gate.unlock() }
        return (received, problem)
    }

    private func receive(_ data: Data) {
        gate.lock(); defer { gate.unlock() }
        var cursor = data.startIndex
        while cursor < data.endIndex && !ended {
            while bytes.count >= capacity && !ended { gate.wait() }
            guard !ended else { return }
            let end = min(data.endIndex, cursor + capacity - bytes.count)
            bytes.append(data[cursor..<end])
            received += end - cursor
            cursor = end
            gate.broadcast()
        }
    }

    override func read(buffer: UnsafePointer<UInt8>?, size: Int32) -> Int32 {
        guard let buffer, size > 0 else { return -1 }
        gate.lock(); defer { gate.unlock() }
        while bytes.isEmpty && !ended { gate.wait() }
        guard !bytes.isEmpty else { return -541478725 } // AVERROR_EOF
        let count = min(Int(size), bytes.count)
        bytes.copyBytes(to: UnsafeMutablePointer(mutating: buffer), count: count)
        bytes.removeFirst(count)
        gate.broadcast()
        return Int32(count)
    }

    override func seek(offset: Int64, whence: Int32) -> Int64 { -1 }

    private func finish(_ message: String?) {
        gate.lock(); defer { gate.unlock() }
        if !ended { problem = message; ended = true }
        gate.broadcast()
    }

    override func close() {
        finish(nil)
        session.invalidateAndCancel()
    }

    private final class Receiver: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        weak var owner: RelayInput?
        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, response.mimeType == "video/mp2t" else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                owner?.finish("Unexpected relay response (HTTP " + String(code) + ")")
                completionHandler(.cancel)
                return
            }
            completionHandler(.allow)
        }
        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { owner?.receive(data) }
        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            owner?.finish(error?.localizedDescription ?? "Relay stream ended")
        }
    }
}

final class RelayOptions: KSOptions {
    let input: RelayInput
    init(url: URL) {
        input = RelayInput(url: url)
        super.init()
    }
    override func process(url: URL) -> AbstractAVIOContext? { input }
}
