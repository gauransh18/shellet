import Foundation
import LocalAuthentication
import Security

/// Machine passwords in the Keychain, one item per machine, readable only on this
/// device while it is unlocked. Reading asks for Face ID / Touch ID / passcode first
/// when the device has one set up.
enum CredentialVault {
    private static let service = "app.racklight.machine-password"

    static func save(_ password: String, for id: UUID) {
        delete(for: id)
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: Data(password.utf8)
        ]
        SecItemAdd(item as CFDictionary, nil)
    }

    static func hasPassword(for id: UUID) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
            kSecReturnAttributes as String: true
        ]
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    /// Asks the device owner to authenticate, then reads the password.
    /// Returns nil if there is no saved password or authentication was cancelled.
    @MainActor
    static func password(for id: UUID, machineName: String) async -> String? {
        guard hasPassword(for: id) else { return nil }
        guard await authenticateOwner(reason: "Sign in to \(machineName)") else { return nil }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
            kSecReturnData as String: true
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func delete(for id: UUID) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// Face ID / Touch ID with passcode fallback. A device with no passcode at all
    /// (such as a fresh simulator) cannot authenticate its owner, so it is allowed through.
    @MainActor
    static func authenticateOwner(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return error?.code == LAError.passcodeNotSet.rawValue
        }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}
