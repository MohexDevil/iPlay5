import Foundation
import ChiakiKit

struct PSNDevice: Identifiable, Sendable {
    let name: String
    let uid: String
    let ps5: Bool
    let remotePlayEnabled: Bool

    var id: String { uid }
}

enum PSNDiscovery {
    private final class DeviceBuffer {
        var devices: [PSNDevice] = []
    }

    static func discover(
        token: String,
        ps5: Bool = true
    ) async throws -> [PSNDevice] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                guard ck_psn_available() else {
                    continuation.resume(
                        throwing: PSNAuth.Failure.badResponse(
                            "PSN transport unavailable."
                        )
                    )
                    return
                }

                let buffer = DeviceBuffer()
                let ref = Unmanaged.passRetained(buffer)
                defer { ref.release() }

                let result = token.withCString { accessToken in
                    ck_psn_list_devices(
                        accessToken,
                        ps5,
                        { user, name, uid, isPS5, enabled in
                            guard let user, let name, let uid else {
                                return
                            }

                            let buffer = Unmanaged<DeviceBuffer>
                                .fromOpaque(user)
                                .takeUnretainedValue()

                            buffer.devices.append(
                                PSNDevice(
                                    name: String(cString: name),
                                    uid: String(cString: uid),
                                    ps5: isPS5,
                                    remotePlayEnabled: enabled
                                )
                            )
                        },
                        ref.toOpaque()
                    )
                }

                if result == 0 {
                    continuation.resume(returning: buffer.devices)
                } else {
                    continuation.resume(
                        throwing: PSNAuth.Failure.badResponse(
                            "PSN discovery failed (\(result))."
                        )
                    )
                }
            }
        }
    }
}
