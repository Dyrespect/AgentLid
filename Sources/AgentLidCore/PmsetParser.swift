import Foundation

#if !APP_STORE
/// Parses real system sleep state from `pmset -g` and generates narrow sudoers rules.
/// Excluded from Mac App Store builds so no privileged-command strings enter the sandboxed binary.
public enum PmsetParser {
    public static func parseSleepDisabled(_ output: String) -> Bool? {
        for rawLine in output.components(separatedBy: .newlines) {
            let parts = rawLine
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .components(separatedBy: .whitespaces)
                .filter { !$0.isEmpty }
            if parts.count >= 2, parts[0] == "SleepDisabled" {
                if parts[1] == "1" { return true }
                if parts[1] == "0" { return false }
            }
        }
        return nil
    }
}

public enum SudoersRule {
    public static let filePath = "/etc/sudoers.d/agentlid"

    public static func isValidUsername(_ username: String) -> Bool {
        guard !username.isEmpty, username.count <= 64 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        guard username.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        guard let first = username.first, first.isLetter || first == "_" else { return false }
        return true
    }

    public static func make(username: String) -> String? {
        guard isValidUsername(username) else { return nil }
        return """
        # AgentLid: allow toggling pmset disablesleep without password
        \(username) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1
        
        """
    }
}
#endif
