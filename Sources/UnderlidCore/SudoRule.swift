/// The sudo rule that lets one user switch lid-closed sleep without a password, and the root shell
/// command that installs it.
///
/// The rule allows exactly `/usr/bin/pmset -a disablesleep 0` and `... 1`, nothing else.
public enum SudoRule {
    /// No dot in the name: sudo skips files in sudoers.d whose names contain one.
    public static let path = "/private/etc/sudoers.d/underlid"

    /// macOS short user names that are safe to write into a sudoers line: letters, digits, `_`,
    /// `-` and `.`, not starting with `-`, at most 255 characters.
    public static func isSafeUserName(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, first != "-", name.utf8.count <= 255 else {
            return false
        }
        return name.unicodeScalars.allSatisfy { scalar in
            switch scalar {
            case "a"..."z", "A"..."Z", "0"..."9", "_", "-", ".": true
            default: false
            }
        }
    }

    /// The sudoers file content for `user`, or nil when the name is not safe.
    public static func fileContent(user: String) -> String? {
        guard isSafeUserName(user) else { return nil }
        let pmset = PowerSettings.pmsetPath
        return """
            # Underlid: lets \(user) switch lid-closed sleep without a password.
            # Delete this file to take the right away.
            \(user) ALL=(root) NOPASSWD: \(pmset) -a disablesleep 0, \(pmset) -a disablesleep 1

            """
    }

    /// A `/bin/sh` command, run as root, that checks the rule with visudo and installs it with mode
    /// 0440. Nil when the user name is not safe.
    public static func installCommand(user: String) -> String? {
        guard let content = fileContent(user: user) else { return nil }
        // The content holds no single quote (safe user name, fixed text), so single quotes are enough.
        let lines = content.split(separator: "\n").map { "'\($0)'" }.joined(separator: " ")
        return [
            "set -e",
            "tmp=$(/usr/bin/mktemp /private/tmp/underlid-sudoers.XXXXXX)",
            "trap '/bin/rm -f \"$tmp\"' EXIT",
            "/usr/bin/printf '%s\\n' \(lines) > \"$tmp\"",
            "/usr/sbin/visudo -cqf \"$tmp\"",
            "/bin/mkdir -p /private/etc/sudoers.d",
            "/usr/bin/install -m 0440 -o root -g wheel \"$tmp\" \(path)",
        ].joined(separator: "\n")
    }

    /// `text` as an AppleScript string literal.
    public static func appleScriptLiteral(_ text: String) -> String {
        var escaped = ""
        for character in text {
            switch character {
            case "\\": escaped += "\\\\"
            case "\"": escaped += "\\\""
            default: escaped.append(character)
            }
        }
        return "\"\(escaped)\""
    }
}
