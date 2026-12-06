import Citadel
import Foundation
import NIOCore
import Observation

/// One interactive shell on a computer, over SSH (Remote Login on a Mac, the SSH server
/// on Linux). The terminal view feeds it keystrokes and sizes, and draws what comes back.
///
/// DEBUG builds: `-rlMockTerminal YES` swaps SSH for a small pretend shell, for trying the
/// terminal in the simulator.
@MainActor
@Observable
final class ShellSession {
    enum Phase: Equatable {
        case idle
        case connecting
        case open
        /// The shell ended: nil when it closed normally (`exit`), else what went wrong.
        case ended(String?)
    }

    private(set) var phase: Phase = .idle

    /// Where the shell's output goes: the terminal view.
    @ObservationIgnored var output: ((ArraySlice<UInt8>) -> Void)?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var link: SSHMacLink?
    @ObservationIgnored private var writer: TTYStdinWriter?
    @ObservationIgnored private var input: AsyncStream<[UInt8]>.Continuation?
    @ObservationIgnored private var size = (cols: 80, rows: 24)

    // MARK: Connecting

    func start(host: String, username: String, password: String, machineID: UUID) {
        stop()
        phase = .connecting
        let (stream, continuation) = AsyncStream<[UInt8]>.makeStream()
        input = continuation
        task = Task { [weak self] in
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "rlMockTerminal") {
                await self?.runPretendShell(stream)
                return
            }
            #endif
            do {
                let link = try await SSHMacLink.connect(host: host, username: username,
                                                        password: password, machineID: machineID)
                guard let self, !Task.isCancelled else { await link.close(); return }
                self.link = link
                try await link.shell(cols: size.cols, rows: size.rows) { output, writer in
                    self.writer = writer
                    self.phase = .open
                    try await withThrowingTaskGroup(of: Void.self) { group in
                        // Keystrokes go out in the order they were typed, one write at a time.
                        group.addTask {
                            for await bytes in stream {
                                try await writer.write(ByteBuffer(bytes: bytes))
                            }
                        }
                        for try await chunk in output {
                            switch chunk {
                            case .stdout(let buffer), .stderr(let buffer):
                                self.output?(ArraySlice(buffer.readableBytesView))
                            }
                        }
                        group.cancelAll()
                    }
                }
                await link.close()
                finish(nil)
            } catch {
                self?.finish(Self.message(for: error))
            }
        }
    }

    /// Ends the shell and its connection.
    func stop() {
        task?.cancel()
        task = nil
        input?.finish()
        input = nil
        writer = nil
        if let link {
            self.link = nil
            Task { await link.close() }
        }
    }

    private func finish(_ message: String?) {
        guard task != nil else { return }
        writer = nil
        input?.finish()
        input = nil
        link = nil
        task = nil
        phase = .ended(message)
    }

    // MARK: Terminal

    /// Keystrokes and pastes from the terminal view.
    func send(_ bytes: ArraySlice<UInt8>) {
        input?.yield(Array(bytes))
    }

    /// The terminal view's size in characters. Sent on to the computer, so programs
    /// like `top` and editors lay themselves out to fit.
    func resize(cols: Int, rows: Int) {
        guard cols > 0, rows > 0, (cols, rows) != size else { return }
        size = (cols, rows)
        guard let writer else { return }
        Task { try? await writer.changeSize(cols: cols, rows: rows, pixelWidth: 0, pixelHeight: 0) }
    }

    private static func message(for error: Error) -> String {
        switch error as? MacLinkError {
        case .badLogin?:
            return "The computer didn't accept that account name or password."
        case .hostKeyChanged?:
            return MacLinkError.hostKeyChanged.errorDescription ?? "This computer's identity changed."
        case .unreachable?:
            return "Couldn't reach it over SSH. On a Mac, turn on Remote Login in System Settings › General › Sharing. On Linux, make sure the SSH server is running."
        default:
            return "The connection closed."
        }
    }

    // MARK: Pretend shell (DEBUG)

    #if DEBUG
    /// Enough of a shell to try the terminal without a computer: a prompt, echo, a few
    /// commands, and `exit`.
    private func runPretendShell(_ keys: AsyncStream<[UInt8]>) async {
        try? await Task.sleep(for: .milliseconds(500))
        phase = .open
        let prompt = "\u{1B}[1;32mstudio\u{1B}[0m:\u{1B}[1;34m~\u{1B}[0m$ "
        emit("Last login: Mon Dec  7 09:41:02 on ttys001\r\n" + prompt)
        var line = ""
        for await bytes in keys {
            for byte in bytes {
                switch byte {
                case 13:
                    emit("\r\n")
                    let command = line.trimmingCharacters(in: .whitespaces)
                    line = ""
                    if command == "exit" {
                        emit("logout\r\n")
                        try? await Task.sleep(for: .milliseconds(200))
                        finish(nil)
                        return
                    }
                    emit(Self.pretendReply(to: command) + prompt)
                case 127, 8:
                    if !line.isEmpty {
                        line.removeLast()
                        emit("\u{8} \u{8}")
                    }
                case 3:
                    line = ""
                    emit("^C\r\n" + prompt)
                default:
                    let text = String(decoding: [byte], as: UTF8.self)
                    line += text
                    emit(text)
                }
            }
        }
    }

    private func emit(_ text: String) {
        output?(ArraySlice(Array(text.utf8)))
    }

    private static func pretendReply(to command: String) -> String {
        switch command.split(separator: " ").first.map(String.init) ?? "" {
        case "": return ""
        case "ls": return "\u{1B}[1;34mApplications\u{1B}[0m  \u{1B}[1;34mDesktop\u{1B}[0m  \u{1B}[1;34mDocuments\u{1B}[0m  \u{1B}[1;34mDownloads\u{1B}[0m  render.sh\r\n"
        case "uname": return "Darwin studio.local 25.1.0 Darwin Kernel Version 25.1.0 arm64\r\n"
        case "uptime": return "9:41  up 3 days,  4:12, 2 users, load averages: 1.21 1.34 1.40\r\n"
        case "whoami": return "studio\r\n"
        case "echo": return String(command.dropFirst(5)) + "\r\n"
        default: return "zsh: command not found: \(command)\r\n"
        }
    }
    #endif
}
