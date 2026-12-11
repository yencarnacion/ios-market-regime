import Combine
import Foundation
import Network

struct MarketPath: Equatable {
    var reachable = true
    var mobile = false
    var constrained = false
    var interfaces: [String] = []

    init() {}
    init(_ path: NWPath) {
        reachable = path.status != .unsatisfied
        mobile = path.isExpensive || path.usesInterfaceType(.cellular)
        constrained = path.isConstrained
        interfaces = path.availableInterfaces.filter { path.usesInterfaceType($0.type) }.map(\.name).sorted()
    }

    func endpoints(lan: String, netBird: String) -> [ServerEndpoint] {
        let candidates = mobile ? [netBird, lan] : [lan, netBird]
        return candidates.compactMap { try? ServerEndpoint($0) }.reduce(into: []) { result, endpoint in
            if !result.contains(endpoint) { result.append(endpoint) }
        }
    }
}

@MainActor
final class NetworkObserver: ObservableObject {
    @Published private(set) var path: MarketPath?
    private let monitor = NWPathMonitor()
    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let route = MarketPath(path)
            Task { @MainActor in
                if self?.path != route { self?.path = route }
            }
        }
        monitor.start(queue: DispatchQueue(label: "MarketRegime.network-path"))
    }
    deinit { monitor.cancel() }
}

enum VideoMode: String, CaseIterable {
    case automatic = "Automatic", low = "720p", main = "Main"

    func lowBandwidth(on path: MarketPath, viaNetBird: Bool) -> Bool {
        self == .low || (self == .automatic && (path.mobile || path.constrained || viaNetBird))
    }
}

