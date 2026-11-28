/// Reads the output of `sudo -n -l`.
///
/// The exit code of `sudo -n -l <command>` only says that sudoers allows the command, not that it
/// runs without a password, so the probe reads the listing itself.
public enum SudoListing {
    /// True when the listing lets this user run both switch commands as root without a password.
    ///
    /// Strict on purpose: a false "no" costs one password prompt, a false "yes" leaves the
    /// low-battery sleep dead.
    public static func allowsSwitchingWithoutPassword(_ listing: String) -> Bool {
        let entries = commandEntries(listing)
        return [true, false].allSatisfy { awake in
            let command = ([PowerSettings.pmsetPath] + PowerSettings.switchArguments(awake: awake)).joined(separator: " ")
            return allowsWithoutPassword(command, entries: entries)
        }
    }

    /// The entries of the command section, one string each, with wrapped lines joined.
    ///
    /// The command section is the last one; its entries look like
    /// `    (root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a`, and sudo wraps
    /// long entries onto lines with deeper indentation.
    static func commandEntries(_ listing: String) -> [String] {
        let lines = listing.split(whereSeparator: \.isNewline)
        guard let header = lines.lastIndex(where: { $0.first.map { !$0.isWhitespace } ?? false }) else { return [] }
        var entries: [String] = []
        var entryIndent = 0
        for line in lines[(header + 1)...] {
            let indent = line.prefix(while: \.isWhitespace).count
            let text = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if text.isEmpty { continue }
            if entries.isEmpty || indent <= entryIndent {
                entries.append(text)
                entryIndent = indent
            } else {
                entries[entries.count - 1] += " " + text
            }
        }
        return entries
    }

    /// sudo uses the last entry that matches a command, so a later `(ALL) ALL` takes a NOPASSWD
    /// right away again. Any later item that may match and is not the exact NOPASSWD command
    /// makes the answer no.
    private static func allowsWithoutPassword(_ command: String, entries: [String]) -> Bool {
        var allowed = false
        for entry in entries {
            guard entry.hasPrefix("("), let close = entry.firstIndex(of: ")") else { continue }
            guard runsAsRoot(entry[entry.index(after: entry.startIndex)..<close]) else { continue }
            // Tags such as NOPASSWD: carry on to the next commands of the same entry.
            var noPassword = false
            for item in items(entry[entry.index(after: close)...]) {
                var words = item.split(separator: " ")[...]
                while let word = words.first, isTagOrOption(word) {
                    if word == "NOPASSWD:" { noPassword = true }
                    if word == "PASSWD:" { noPassword = false }
                    words = words.dropFirst()
                }
                let itemCommand = words.joined(separator: " ")
                if !itemCommand.isEmpty, mayMatch(itemCommand, command) {
                    allowed = noPassword && itemCommand == command
                }
            }
        }
        return allowed
    }

    /// The comma-separated commands of an entry; `\,` is a comma inside a command.
    private static func items(_ text: Substring) -> [String] {
        var items: [String] = []
        for part in text.split(separator: ",", omittingEmptySubsequences: false) {
            if let last = items.last, last.hasSuffix("\\") {
                items[items.count - 1] = last + "," + part
            } else {
                items.append(String(part))
            }
        }
        return items.map { $0.split(separator: " ").joined(separator: " ") }
    }

    /// The run-as user list, as in `(root)`, `(ALL)` or `(ALL : ALL)`; the last match counts.
    private static func runsAsRoot(_ runAs: Substring) -> Bool {
        let users = runAs.split(separator: ":", maxSplits: 1).first ?? ""
        let names = users.split(separator: ",").map { $0.split(separator: " ").joined() }
        let last = names.last { ["root", "ALL", "#0", "!root", "!ALL", "!#0"].contains($0) }
        return last.map { !$0.hasPrefix("!") } ?? false
    }

    /// `NOPASSWD:`, `SETENV:` and other tags, and options such as `TIMEOUT=5m` or `CWD=/`.
    private static func isTagOrOption(_ word: Substring) -> Bool {
        let name = word.prefix { $0.isUppercase || $0 == "_" }
        guard !name.isEmpty, let next = word.dropFirst(name.count).first else { return false }
        return next == "=" || (next == ":" && word.count == name.count + 1)
    }

    /// False only for a plain path to another program and for pmset with other fixed arguments.
    /// ALL, bare pmset (any arguments), aliases, wildcards and directories may match.
    private static func mayMatch(_ item: String, _ command: String) -> Bool {
        let words = (item.hasPrefix("!") ? item.dropFirst() : item[...]).split(separator: " ")
        guard let program = words.first else { return false }
        let wildcard: (Substring) -> Bool = { $0.contains { "*?[".contains($0) } }
        if program == PowerSettings.pmsetPath {
            return words.count == 1 || words.dropFirst().contains(where: wildcard)
                || words.joined(separator: " ") == command
        }
        return program == "ALL" || !program.hasPrefix("/") || program.hasSuffix("/") || wildcard(program)
    }
}
