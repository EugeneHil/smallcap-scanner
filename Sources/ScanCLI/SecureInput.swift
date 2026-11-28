import Foundation

#if canImport(Darwin)
import Darwin
#endif

/// Reads a line from stdin with terminal echo disabled, so a pasted cookie
/// never appears on screen (design §12).
func readHiddenLine(prompt: String) -> String? {
    print(prompt, terminator: "")
    fflush(stdout)

    guard let original = termiosPointer() else { return FileHandle.standardInput.readLine() }

    var modified = original.pointee
    modified.c_lflag &= ~tcflag_t(ECHO)
    tcsetattr(STDIN_FILENO, TCSANOW, &modified)

    let line = FileHandle.standardInput.readLine()

    tcsetattr(STDIN_FILENO, TCSANOW, original)
    print()
    return line
}

private func termiosPointer() -> UnsafeMutablePointer<termios>? {
    let pointer = UnsafeMutablePointer<termios>.allocate(capacity: 1)
    defer { pointer.deallocate() }
    guard tcgetattr(STDIN_FILENO, pointer) == 0 else { return nil }
    let copy = UnsafeMutablePointer<termios>.allocate(capacity: 1)
    copy.pointee = pointer.pointee
    return copy
}

extension FileHandle {
    /// readLine() is unavailable on FileHandle in some contexts; bridge stdin.
    func readLine() -> String? {
        var data = Data()
        while true {
            var byte: UInt8 = 0
            let read = Darwin.read(STDIN_FILENO, &byte, 1)
            if read <= 0 { break }
            if byte == 0x0A { break } // newline
            data.append(byte)
        }
        return data.isEmpty ? nil : String(data: data, encoding: .utf8)
    }
}
