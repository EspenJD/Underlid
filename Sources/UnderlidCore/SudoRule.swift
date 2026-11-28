/// The sudo rule that lets one user switch lid-closed sleep without a password, and the root shell
/// commands that install and remove it.
///
/// The rule allows exactly `/usr/bin/pmset -a disablesleep 0` and `... 1`, nothing else. Each user
/// gets an own file, and the rule names the user by uid, so no user name goes into sudoers.
public enum SudoRule {
    /// No dot in the name: sudo skips files in sudoers.d whose names contain one.
    public static func path(uid: UInt32) -> String {
        "/private/etc/sudoers.d/underlid-\(uid)"
    }

    /// The sudoers file content. `#501` in the user field is a uid, not a comment.
    public static func fileContent(uid: UInt32) -> String {
        let pmset = PowerSettings.pmsetPath
        return """
            # Underlid: lets user \(uid) switch lid-closed sleep without a password.
            # Delete this file to take the right away.
            #\(uid) ALL=(root) NOPASSWD: \(pmset) -a disablesleep 0, \(pmset) -a disablesleep 1

            """
    }

    /// A `/bin/sh` command, run as root, that checks the rule with visudo and installs it with mode
    /// 0440. `install -S` replaces an old file in one rename.
    public static func installCommand(uid: UInt32) -> String {
        // The content holds no single quote (fixed text and digits), so single quotes are enough.
        let lines = fileContent(uid: uid).split(separator: "\n").map { "'\($0)'" }.joined(separator: " ")
        return [
            "set -e",
            "tmp=$(/usr/bin/mktemp /private/tmp/underlid-sudoers.XXXXXX)",
            "trap '/bin/rm -f \"$tmp\"' EXIT",
            "/usr/bin/printf '%s\\n' \(lines) > \"$tmp\"",
            "/usr/sbin/visudo -cqf \"$tmp\"",
            "/bin/mkdir -p /private/etc/sudoers.d",
            "/usr/bin/install -S -m 0440 -o root -g wheel \"$tmp\" \(path(uid: uid))",
        ].joined(separator: "\n")
    }

    /// A `/bin/sh` command, run as root, that removes this user's rule file and no other.
    public static func removeCommand(uid: UInt32) -> String {
        "/bin/rm -f \(path(uid: uid))"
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
