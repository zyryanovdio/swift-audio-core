import Foundation

@MainActor protocol OutputRouteBackend {
    var running: Bool { get }
    var currentOutputID: UInt32? { get }
    func stopOutput()
    func setOutput(_ id: UInt32) throws
    func startOutput() throws
}

struct OutputRouteFailure: LocalizedError {
    let primary: Error
    let recovery: Error?
    let actualOutputID: UInt32?
    let running: Bool

    var errorDescription: String? {
        var message = primary.localizedDescription
        if let recovery { message += " Recovery failed. \(recovery.localizedDescription)" }
        let output = actualOutputID.map(String.init) ?? "unknown"
        return "\(message) Output \(output), engine \(running ? "running" : "stopped")."
    }
}

private enum RouteVerificationError: LocalizedError {
    case unknownPreviousOutput
    case unexpectedOutput(UInt32)
    case stillRunning

    var errorDescription: String? {
        switch self {
        case .unknownPreviousOutput: "The previous output could not be identified."
        case let .unexpectedOutput(id): "Could not verify output \(id)."
        case .stillRunning: "The audio engine did not stop."
        }
    }
}

@MainActor enum OutputRouteTransaction {
    static func select(_ id: UInt32, decksPlaying: Bool, using backend: any OutputRouteBackend) throws {
        guard !decksPlaying else { throw AudioFailure.deviceBusy }
        guard id != 0 else { throw AudioFailure.unsupported }
        let previous = backend.currentOutputID
        let wasRunning = backend.running
        if wasRunning && previous == id { return }

        do {
            // Explicit selection also reconnects an initially stopped engine.
            try configure(id, running: true, using: backend)
        } catch {
            let primary = error
            var recovery: Error?
            do {
                guard let previous else { throw RouteVerificationError.unknownPreviousOutput }
                try configure(previous, running: wasRunning, using: backend)
            } catch {
                recovery = error
                if backend.running { backend.stopOutput() }
            }
            throw OutputRouteFailure(primary: primary, recovery: recovery,
                                     actualOutputID: backend.currentOutputID, running: backend.running)
        }
    }

    private static func configure(_ id: UInt32, running: Bool, using backend: any OutputRouteBackend) throws {
        if backend.currentOutputID != id {
            if backend.running { backend.stopOutput() }
            guard !backend.running else { throw RouteVerificationError.stillRunning }
            try backend.setOutput(id)
            guard backend.currentOutputID == id else { throw RouteVerificationError.unexpectedOutput(id) }
        }
        if running && !backend.running { try backend.startOutput() }
        if !running && backend.running { backend.stopOutput() }
        guard backend.running == running else {
            if running { throw AudioFailure.engineStartFailed }
            throw RouteVerificationError.stillRunning
        }
        guard backend.currentOutputID == id else { throw RouteVerificationError.unexpectedOutput(id) }
    }
}
