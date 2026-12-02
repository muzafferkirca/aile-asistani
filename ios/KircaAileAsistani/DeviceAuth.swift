import CryptoKit
import Foundation
import LocalAuthentication

enum DeviceAuth {
    static func confirm(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return true
        }
        return await withCheckedContinuation { continuation in
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, _ in
                continuation.resume(returning: success)
            }
        }
    }
}

enum ChildPin {
    static func isSet(for childId: UUID) -> Bool {
        KeychainStore.read(key: storageKey(childId)) != nil
    }

    static func save(_ pin: String, for childId: UUID) {
        KeychainStore.write(key: storageKey(childId), value: digest(pin, childId: childId))
    }

    static func matches(_ pin: String, childId: UUID) -> Bool {
        KeychainStore.read(key: storageKey(childId)) == digest(pin, childId: childId)
    }

    private static func storageKey(_ childId: UUID) -> String {
        "pin.\(childId.uuidString)"
    }

    private static func digest(_ pin: String, childId: UUID) -> String {
        let data = Data("\(childId.uuidString):\(pin)".utf8)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
