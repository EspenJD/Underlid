/// `pmset` paths, arguments and output parsing.
public enum PowerSettings {
    public static let pmsetPath = "/usr/bin/pmset"

    /// Arguments that set lid-closed sleep. `awake == true` keeps the Mac running with the lid closed.
    public static func switchArguments(awake: Bool) -> [String] {
        ["-a", "disablesleep", awake ? "1" : "0"]
    }

    /// The `SleepDisabled` value in `pmset -g` output.
    ///
    /// pmset separates the key and the value with tabs or spaces, and leaves the line out while
    /// sleep is allowed, so a missing line means `false`.
    public static func sleepDisabled(inPmsetOutput output: String) -> Bool {
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            if fields.first == "SleepDisabled" {
                return fields.dropFirst().first == "1"
            }
        }
        return false
    }
}
