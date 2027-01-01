import Foundation

/// Normalisation of the session cookie the user pastes into the settings.
/// The request header is built as `sessionid=<value>`, so a value pasted with
/// its name would otherwise double the prefix and the endpoint would quietly
/// treat the request as anonymous.
public enum SessionCookie {
    public enum ValidationError: Error, Equatable, Sendable {
        /// Empty, or contains a character that cannot belong to a cookie value.
        case invalid
    }

    private static let prefix = "sessionid="

    /// Trims the input and drops a leading `sessionid=` (any case). A value
    /// that is then empty, or that contains `;`, `=` or whitespace (other
    /// cookies, another name, pasted text), is rejected: the user should paste
    /// the value alone.
    public static func normalize(_ raw: String) -> Result<String, ValidationError> {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix(prefix) {
            value = String(value.dropFirst(prefix.count))
        }
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let isValid = !value.isEmpty && !value.contains { character in
            character == ";" || character == "=" || character.isWhitespace || character.isNewline
        }
        return isValid ? .success(value) : .failure(.invalid)
    }
}
