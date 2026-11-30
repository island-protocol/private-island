import AppKit
import Foundation
import SystemExtensions

final class Activation: NSObject, OSSystemExtensionRequestDelegate {
    enum Phase: Equatable {
        case idle
        case activating
        case approval
        case ready
        case failed(String, String)
    }

    static let shared = Activation()

    private(set) var phase = Phase.idle
    private var waiting: [CheckedContinuation<Bool, Never>] = []

    var shown: [String: String] {
        switch phase {
        case .idle: return ["state": "idle"]
        case .activating: return ["state": "activating"]
        case .approval: return ["state": "approval"]
        case .ready: return ["state": "ready"]
        case .failed(let reason, let detail): return ["state": "failed", "reason": reason, "detail": detail]
        }
    }

    @MainActor
    func ready() async -> Bool {
        if phase == .ready {
            return true
        }
        return await withCheckedContinuation { continuation in
            waiting.append(continuation)
            guard phase != .activating, phase != .approval else {
                return
            }
            phase = .activating
            IslandLog.record(.tunnel, "asking macOS to activate the network extension \(IslandTunnelPlugin.extensionIdentifier)")
            let request = OSSystemExtensionRequest.activationRequest(
                forExtensionWithIdentifier: IslandTunnelPlugin.extensionIdentifier,
                queue: .main
            )
            request.delegate = self
            OSSystemExtensionManager.shared.submitRequest(request)
        }
    }

    static func openApproval() {
        let pane = ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0))
            ? "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
            : "x-apple.systempreferences:com.apple.preference.security?General"
        if let url = URL(string: pane) {
            NSWorkspace.shared.open(url)
        }
    }

    func request(
        _ request: OSSystemExtensionRequest,
        actionForReplacingExtension existing: OSSystemExtensionProperties,
        withExtension ext: OSSystemExtensionProperties
    ) -> OSSystemExtensionRequest.ReplacementAction {
        IslandLog.record(.tunnel, "replacing the network extension \(existing.bundleShortVersion) (\(existing.bundleVersion)) with \(ext.bundleShortVersion) (\(ext.bundleVersion))")
        return .replace
    }

    func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        phase = .approval
        IslandLog.record(.tunnel, "the network extension waits for the owner's approval in System Settings")
    }

    func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        switch result {
        case .completed:
            IslandLog.record(.tunnel, "the network extension is active")
            finish(.ready)
        case .willCompleteAfterReboot:
            IslandLog.record(.tunnel, "the network extension becomes active after a restart", error: true)
            finish(.failed("macOS finishes adding \(IslandTunnelPlugin.appName)'s network extension when this Mac restarts.", "OSSystemExtensionRequest.Result.willCompleteAfterReboot"))
        @unknown default:
            finish(.failed("macOS gave an answer \(IslandTunnelPlugin.appName) does not know.", "OSSystemExtensionRequest.Result \(result.rawValue)"))
        }
    }

    func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        let failure = error as NSError
        IslandLog.record(.tunnel, "activating the network extension failed: \(failure.domain) \(failure.code): \(failure.localizedDescription)", error: true)
        finish(.failed(Self.plain(failure), "\(failure.localizedDescription) (\(failure.domain) \(failure.code))"))
    }

    private func finish(_ next: Phase) {
        phase = next
        let resumed = waiting
        waiting = []
        for continuation in resumed {
            continuation.resume(returning: next == .ready)
        }
    }

    static func plain(_ error: NSError) -> String {
        guard error.domain == OSSystemExtensionErrorDomain, let code = OSSystemExtensionError.Code(rawValue: error.code) else {
            return "macOS could not add \(IslandTunnelPlugin.appName)'s network extension."
        }
        switch code {
        case .unsupportedParentBundleLocation:
            return "\(IslandTunnelPlugin.appName) must be in the Applications folder to add its network extension. Move it there and open it again."
        case .requestCanceled, .requestSuperseded:
            return "The request to add the network extension was cancelled. Try again."
        case .authorizationRequired:
            return "macOS needs your approval for the network extension in System Settings."
        case .forbiddenBySystemPolicy:
            return "This Mac's settings or its management profile do not allow \(IslandTunnelPlugin.appName)'s network extension."
        case .missingEntitlement, .codeSignatureInvalid, .validationFailed, .extensionNotFound, .extensionMissingIdentifier, .duplicateExtensionIdentifer, .unknownExtensionCategory:
            return "This copy of \(IslandTunnelPlugin.appName) is not signed to add its network extension on this Mac. Install a fresh copy."
        default:
            return "macOS could not add \(IslandTunnelPlugin.appName)'s network extension."
        }
    }
}
