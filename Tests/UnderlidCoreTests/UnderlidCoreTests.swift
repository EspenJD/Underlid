import Testing
@testable import UnderlidCore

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
    }
}

@Suite struct SudoRuleTests {
    @Test func acceptsNormalNames() {
        for name in ["espen", "john.doe", "a_b-c", "user1"] {
            #expect(SudoRule.isSafeUserName(name), "\(name)")
        }
    }

    @Test func rejectsUnsafeNames() {
        for name in ["", "-x", "a b", "root,ALL", "x\nALL ALL=(ALL) ALL", "%admin", "a'b", "a\"b", "æøå"] {
            #expect(!SudoRule.isSafeUserName(name), "\(name)")
        }
    }

    @Test func ruleAllowsOnlyTheTwoCommands() throws {
        let content = try #require(SudoRule.fileContent(user: "espen"))
        let rules = content.split(separator: "\n").filter { !$0.hasPrefix("#") }
        #expect(rules == ["espen ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1"])
    }

    @Test func installCommandWritesTheRuleWithVisudoCheck() throws {
        let command = try #require(SudoRule.installCommand(user: "espen"))
        #expect(command.contains("/usr/sbin/visudo -cqf"))
        #expect(command.contains("install -m 0440 -o root -g wheel \"$tmp\" /private/etc/sudoers.d/underlid"))
        #expect(SudoRule.installCommand(user: "x y") == nil)
    }

    @Test func appleScriptLiteralEscapes() {
        #expect(SudoRule.appleScriptLiteral(#"a "b" \c"#) == #""a \"b\" \\c""#)
    }
}
