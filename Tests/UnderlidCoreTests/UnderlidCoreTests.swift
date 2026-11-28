import Foundation
import Testing
@testable import UnderlidCore

/// Runs a tool and returns its exit status and stdout.
func run(_ path: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

@Suite struct PowerSettingsTests {
    @Test func readsTabSeparatedValue() {
        let output = "System-wide power settings:\n SleepDisabled\t\t1\nCurrently in use:\n standby 1\n"
        #expect(PowerSettings.sleepDisabled(inPmsetOutput: output))
    }

    @Test func readsSpaceSeparatedZero() {
        #expect(!PowerSettings.sleepDisabled(inPmsetOutput: " SleepDisabled 0\n"))
    }

    @Test func missingKeyMeansSleepAllowed() {
        #expect(!PowerSettings.sleepDisabled(inPmsetOutput: "Currently in use:\n sleep 1\n"))
    }

    @Test func ignoresKeysThatOnlyStartTheSame() {
        #expect(!PowerSettings.sleepDisabled(inPmsetOutput: " SleepDisabledX 1\n"))
    }

    @Test func readsRealPmsetOutput() {
        // Based on `pmset -g` from macOS 27 with sleep disabled; a long assertion list wraps.
        let output = """
            System-wide power settings:
             SleepDisabled		1
            Currently in use:
             standby              1
             Sleep On Power Button 1
             hibernatefile        /var/vm/sleepimage
             powernap             1
             disksleep            10
             sleep                1 (sleep prevented by powerd, caffeinate, coreaudiod,
                sharingd, useractivityd)
             hibernatemode        3
             displaysleep         20 (display sleep prevented by coreaudiod)
             womp                 1

            """
        #expect(PowerSettings.sleepDisabled(inPmsetOutput: output))
        #expect(!PowerSettings.sleepDisabled(inPmsetOutput: output.replacingOccurrences(of: "\t\t1", with: "\t\t0")))
    }

    @Test func switchArguments() {
        #expect(PowerSettings.switchArguments(awake: true) == ["-a", "disablesleep", "1"])
        #expect(PowerSettings.switchArguments(awake: false) == ["-a", "disablesleep", "0"])
    }
}

@Suite struct LowBatteryGuardTests {
    @Test func tripsOnBatteryAtLimit() {
        let battery = BatteryReading(onBattery: true, percent: 10)
        #expect(LowBatteryGuard.shouldRestoreSleep(awake: true, battery: battery, limit: 10))
    }

    @Test func holdsAboveLimit() {
        let battery = BatteryReading(onBattery: true, percent: 11)
        #expect(!LowBatteryGuard.shouldRestoreSleep(awake: true, battery: battery, limit: 10))
    }

    @Test func holdsOnPower() {
        let battery = BatteryReading(onBattery: false, percent: 3)
        #expect(!LowBatteryGuard.shouldRestoreSleep(awake: true, battery: battery, limit: 10))
    }

    @Test func holdsWhenOff() {
        let battery = BatteryReading(onBattery: true, percent: 3)
        #expect(!LowBatteryGuard.shouldRestoreSleep(awake: true, battery: battery, limit: 0))
        #expect(!LowBatteryGuard.shouldRestoreSleep(awake: false, battery: battery, limit: 10))
    }

    @Test func holdsWithoutBattery() {
        #expect(!LowBatteryGuard.shouldRestoreSleep(awake: true, battery: nil, limit: 10))
    }

    @Test func percentFromCapacity() {
        #expect(LowBatteryGuard.percent(current: 50, max: 100) == 50)
        #expect(LowBatteryGuard.percent(current: 2500, max: 5000) == 50)
        #expect(LowBatteryGuard.percent(current: 120, max: 100) == 100)
        #expect(LowBatteryGuard.percent(current: 10, max: 0) == nil)
        #expect(LowBatteryGuard.percent(current: -1, max: 100) == nil)
    }

    @Test func blocksTurningOnAtOrBelowLimitOnBattery() {
        #expect(LowBatteryGuard.blocksTurningOn(battery: BatteryReading(onBattery: true, percent: 10), limit: 10))
        #expect(!LowBatteryGuard.blocksTurningOn(battery: BatteryReading(onBattery: true, percent: 11), limit: 10))
        #expect(!LowBatteryGuard.blocksTurningOn(battery: BatteryReading(onBattery: false, percent: 3), limit: 10))
        #expect(!LowBatteryGuard.blocksTurningOn(battery: BatteryReading(onBattery: true, percent: 3), limit: 0))
        #expect(!LowBatteryGuard.blocksTurningOn(battery: nil, limit: 10))
    }

    @Test func storedLimitOutsideChoicesFallsBackToDefault() {
        for limit in LowBatteryGuard.choices {
            #expect(LowBatteryGuard.limit(stored: limit) == limit)
        }
        for limit in [-5, 7, 100] {
            #expect(LowBatteryGuard.limit(stored: limit) == LowBatteryGuard.defaultLimit, "\(limit)")
        }
    }
}

@Suite struct SudoRuleTests {
    @Test func onePathPerUserWithoutDot() {
        #expect(SudoRule.path(uid: 501) == "/private/etc/sudoers.d/underlid-501")
        #expect(SudoRule.path(uid: 502) != SudoRule.path(uid: 501))
        #expect(!SudoRule.path(uid: 501).split(separator: "/").last!.contains("."))
    }

    @Test func ruleAllowsOnlyTheTwoCommandsForTheUid() {
        let rules = SudoRule.fileContent(uid: 501).split(separator: "\n").filter { !$0.hasPrefix("# ") }
        #expect(rules == ["#501 ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1"])
    }

    @Test func visudoAcceptsTheRule() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("underlid-test-\(UUID().uuidString)")
        try SudoRule.fileContent(uid: 501).write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        let result = try run("/usr/sbin/visudo", ["-cf", file.path])
        #expect(result.status == 0, "\(result.output)")
    }

    @Test func installCommandIsValidShell() throws {
        let command = SudoRule.installCommand(uid: 501)
        #expect(command.contains("/usr/sbin/visudo -cqf \"$tmp\""))
        #expect(command.contains("/usr/bin/install -S -m 0440 -o root -g wheel \"$tmp\" /private/etc/sudoers.d/underlid-501"))
        let result = try run("/bin/sh", ["-n", "-c", command])
        #expect(result.status == 0, "\(result.output)")
    }

    @Test func installCommandWritesTheFileContent() throws {
        // printf with the quoted lines, minus the root-only steps, prints the rule file.
        let command = SudoRule.installCommand(uid: 501)
        let printf = try #require(command.split(separator: "\n").first { $0.hasPrefix("/usr/bin/printf") })
        let result = try run("/bin/sh", ["-c", String(printf.prefix { $0 != ">" })])
        #expect(result.output == SudoRule.fileContent(uid: 501))
    }

    @Test func removeCommandRemovesOnlyThisUsersFile() throws {
        let command = SudoRule.removeCommand(uid: 501)
        #expect(command == "/bin/rm -f /private/etc/sudoers.d/underlid-501")
        #expect(try run("/bin/sh", ["-n", "-c", command]).status == 0)
    }

    @Test func appleScriptLiteralEscapes() {
        #expect(SudoRule.appleScriptLiteral(#"a "b" \c"#) == #""a \"b\" \\c""#)
    }

    @Test func appleScriptLiteralRoundTrips() throws {
        let text = "line 1\nline 2 with \\n, \"quotes\" and \\ backslash"
        let result = try run("/usr/bin/osascript", ["-e", "return \(SudoRule.appleScriptLiteral(text))"])
        #expect(result.status == 0)
        #expect(result.output.dropLast() == text[...])
    }
}

@Suite struct SudoListingTests {
    /// `sudo -n -l` on the author's Mac: admin user with the Underlid rule, wrapped at 80 columns.
    static let realListing = """
        Matching Defaults entries for espen on macbook-pro:
            env_reset, env_keep+=BLOCKSIZE, env_keep+="COLORFGBG COLORTERM",
            env_keep+=__CF_USER_TEXT_ENCODING, env_keep+="CHARSET LANG LANGUAGE LC_ALL
            LC_COLLATE LC_CTYPE", env_keep+="LC_MESSAGES LC_MONETARY LC_NUMERIC
            LC_TIME", env_keep+="LINES COLUMNS", env_keep+=LSCOLORS,
            env_keep+=SSH_AUTH_SOCK, env_keep+=TZ, env_keep+="DISPLAY XAUTHORIZATION
            XAUTHORITY", env_keep+="EDITOR VISUAL", env_keep+="HOME MAIL",
            lecture_file=/etc/sudo_lecture, !log_allowed

        User espen may run the following commands on macbook-pro:
            (ALL) ALL
            (root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a
                disablesleep 1

        """

    static func listing(_ entries: String...) -> String {
        "User espen may run the following commands on macbook-pro:\n"
            + entries.map { "    \($0)\n" }.joined()
    }

    @Test func realListingAllows() {
        #expect(SudoListing.allowsSwitchingWithoutPassword(Self.realListing))
    }

    @Test func joinsWrappedEntries() {
        let entries = SudoListing.commandEntries(Self.realListing)
        #expect(entries == [
            "(ALL) ALL",
            "(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1",
        ])
    }

    @Test func adminWithoutRuleDoesNotAllow() {
        #expect(!SudoListing.allowsSwitchingWithoutPassword(Self.listing("(ALL) ALL")))
    }

    @Test func unrelatedNoPasswordEntryDoesNotAllow() {
        let listing = Self.listing("(ALL) ALL", "(root) NOPASSWD: /usr/local/bin/devtool, /usr/bin/true")
        #expect(!SudoListing.allowsSwitchingWithoutPassword(listing))
    }

    @Test func oneEntryPerCommandAllows() {
        let listing = Self.listing(
            "(ALL) ALL",
            "(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0",
            "(ALL : ALL) NOPASSWD: /usr/bin/pmset -a disablesleep 1"
        )
        #expect(SudoListing.allowsSwitchingWithoutPassword(listing))
    }

    @Test func oneCommandIsNotEnough() {
        let listing = Self.listing("(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1")
        #expect(!SudoListing.allowsSwitchingWithoutPassword(listing))
    }

    @Test func passwdTagEndsNoPassword() {
        let listing = Self.listing(
            "(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, PASSWD: /usr/bin/pmset -a disablesleep 1"
        )
        #expect(!SudoListing.allowsSwitchingWithoutPassword(listing))
    }

    @Test func otherRunAsUserDoesNotAllow() {
        let listing = Self.listing("(nobody) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1")
        #expect(!SudoListing.allowsSwitchingWithoutPassword(listing))
    }

    @Test func laterEntryWins() {
        let rule = "(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1"
        #expect(!SudoListing.allowsSwitchingWithoutPassword(Self.listing(rule, "(ALL) ALL")))
        #expect(!SudoListing.allowsSwitchingWithoutPassword(Self.listing(rule, "(ALL) !/usr/bin/pmset -a disablesleep 1")))
        #expect(!SudoListing.allowsSwitchingWithoutPassword(Self.listing(rule, "(root) /usr/bin/*")))
        #expect(SudoListing.allowsSwitchingWithoutPassword(Self.listing(rule, "(root) /usr/local/bin/devtool")))
    }

    @Test func optionsBeforeTagsAreSkipped() {
        let listing = Self.listing("(root) TIMEOUT=5m NOPASSWD: SETENV: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1")
        #expect(SudoListing.allowsSwitchingWithoutPassword(listing))
    }

    @Test func errorsDoNotAllow() {
        for output in ["", "sudo: a password is required", "Sorry, user espen may not run sudo on macbook-pro."] {
            #expect(!SudoListing.allowsSwitchingWithoutPassword(output), "\(output)")
        }
    }

    @Test func defaultsSectionIsIgnored() {
        let listing = """
            Runas and Command-specific defaults for espen:
                (root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1

            User espen may run the following commands on macbook-pro:
                (ALL) ALL

            """
        #expect(!SudoListing.allowsSwitchingWithoutPassword(listing))
    }
}

@Suite struct SwitchingTests {
    @Test func ruleInPlaceUsesSudoOnly() {
        var prompted = false
        let result = Switching.perform(ruleInPlace: true, sudo: { .done }, prompt: { prompted = true; return .done })
        #expect(result == Switching.Result(outcome: .done, sudoError: nil))
        #expect(!prompted)
    }

    @Test func failedSudoFallsBackToPrompt() {
        let result = Switching.perform(
            ruleInPlace: true, sudo: { .failed("sudo: a password is required") }, prompt: { .cancelled }
        )
        #expect(result == Switching.Result(outcome: .cancelled, sudoError: "sudo: a password is required"))
    }

    @Test func noRuleSkipsSudo() {
        var triedSudo = false
        let result = Switching.perform(ruleInPlace: false, sudo: { triedSudo = true; return .done }, prompt: { .failed("x") })
        #expect(result == Switching.Result(outcome: .failed("x"), sudoError: nil))
        #expect(!triedSudo)
    }
}
