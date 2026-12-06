import Citadel
import Foundation
import NIOCore
import NIOSSH

/// Runs shell commands on a Mac. The real one is SSH over Remote Login; DEBUG
/// builds can swap in canned output (`-rlMockMac YES`).
protocol MacLink: AnyObject {
    func run(_ command: String) async throws -> String
    /// Writes a file on the Mac. A relative path is from the account's home folder.
    func upload(_ data: Data, to path: String) async throws
    func close() async
}

enum MacLinkError: LocalizedError {
    case hostKeyChanged
    case badLogin
    case unreachable
    case commandFailed
    case blockedByPermissions

    var errorDescription: String? {
        switch self {
        case .hostKeyChanged:
            "This Mac's identity changed since you last connected. Shellet stopped in case someone is pretending to be it. If you reinstalled macOS, remove the computer and add it again."
        case .badLogin:
            "The Mac didn't accept that account name or password for Remote Login."
        case .unreachable:
            "Couldn't reach the Mac for controls. Turn on Remote Login in System Settings › General › Sharing, and make sure this account is allowed."
        case .commandFailed:
            "The Mac couldn't do that."
        case .blockedByPermissions:
            "macOS blocked that. The first time, the Mac may show a prompt asking to let Remote Login control System Events; allow it there and try again."
        }
    }
}

/// SSH to a Mac with Citadel. Password authentication with the Mac account the user
/// already signs in with for Screen Sharing.
final class SSHMacLink: MacLink {
    private let client: SSHClient

    private init(client: SSHClient) {
        self.client = client
    }

    static func connect(host: String, username: String, password: String, machineID: UUID) async throws -> SSHMacLink {
        do {
            let client = try await SSHClient.connect(
                host: host,
                port: 22,
                authenticationMethod: .passwordBased(username: username, password: password),
                hostKeyValidator: .custom(TrustOnFirstUse(machineID: machineID)),
                reconnect: .never,
                connectTimeout: .seconds(8)
            )
            return SSHMacLink(client: client)
        } catch let error as SSHClientError where error == .allAuthenticationOptionsFailed {
            throw MacLinkError.badLogin
        } catch is HostKeyChanged {
            throw MacLinkError.hostKeyChanged
        } catch {
            // NIO wraps the validator's failure; look for ours before giving up.
            if String(describing: error).contains("HostKeyChanged") { throw MacLinkError.hostKeyChanged }
            throw MacLinkError.unreachable
        }
    }

    func run(_ command: String) async throws -> String {
        do {
            var buffer = try await client.executeCommand(command, maxResponseSize: 4 * 1024 * 1024)
            return buffer.readString(length: buffer.readableBytes) ?? ""
        } catch {
            throw MacLinkError.commandFailed
        }
    }

    func upload(_ data: Data, to path: String) async throws {
        do {
            let sftp = try await client.openSFTP()
            do {
                try await sftp.withFile(filePath: path, flags: [.write, .create, .truncate]) { file in
                    try await file.write(ByteBuffer(bytes: data))
                }
                try await sftp.close()
            } catch {
                try? await sftp.close()
                throw error
            }
        } catch {
            throw MacLinkError.commandFailed
        }
    }

    func close() async {
        try? await client.close()
    }

    /// An interactive shell on this connection: a pseudo-terminal of `cols` by `rows`
    /// characters. `perform` gets the shell's output and a writer for its input, and
    /// the shell closes when `perform` returns.
    func shell(cols: Int, rows: Int,
               perform: (_ output: TTYOutput, _ input: TTYStdinWriter) async throws -> Void) async throws {
        let request = SSHChannelRequestEvent.PseudoTerminalRequest(
            wantReply: true,
            term: "xterm-256color",
            terminalCharacterWidth: cols,
            terminalRowHeight: rows,
            terminalPixelWidth: 0,
            terminalPixelHeight: 0,
            terminalModes: SSHTerminalModes([:])
        )
        try await client.withPTY(request, perform: perform)
    }

    // MARK: Host keys

    /// Trust on first use: the first key a Mac presents is saved for that machine;
    /// a different key later stops the connection.
    private final class TrustOnFirstUse: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
        let machineID: UUID

        init(machineID: UUID) {
            self.machineID = machineID
        }

        func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
            let presented = String(openSSHPublicKey: hostKey)
            let key = SSHMacLink.hostKeyDefaultsKey(machineID)
            if let saved = UserDefaults.standard.string(forKey: key) {
                if saved == presented {
                    validationCompletePromise.succeed(())
                } else {
                    validationCompletePromise.fail(HostKeyChanged())
                }
            } else {
                UserDefaults.standard.set(presented, forKey: key)
                validationCompletePromise.succeed(())
            }
        }
    }

    private struct HostKeyChanged: Error {}

    static func hostKeyDefaultsKey(_ machineID: UUID) -> String {
        "ssh.hostkey.\(machineID.uuidString)"
    }

    /// Called when a machine is removed, so re-adding it starts fresh.
    static func forgetHostKey(for machineID: UUID) {
        UserDefaults.standard.removeObject(forKey: hostKeyDefaultsKey(machineID))
    }
}
