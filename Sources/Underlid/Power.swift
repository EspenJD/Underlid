import AppKit
import IOKit
import IOKit.ps
import UnderlidCore

/// Reads and switches lid-closed sleep, and reads the battery.
@MainActor
enum Power {
    private static let sudoPath = "/usr/bin/sudo"

    struct CommandResult {
        let status: Int32
        let output: String
    }

    private static func run(_ path: String, _ arguments: [String]) -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return CommandResult(status: -1, output: error.localizedDescription)
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return CommandResult(status: process.terminationStatus, output: output)
    }

    /// True when the Mac stays awake with the lid closed, nil when pmset cannot be read.
    static func sleepDisabled() -> Bool? {
        let result = run(PowerSettings.pmsetPath, ["-g"])
        guard result.status == 0 else { return nil }
        return PowerSettings.sleepDisabled(inPmsetOutput: result.output)
    }

    /// True when sudo lets this user run both switch commands without a password.
    static func canSwitchWithoutPassword() -> Bool {
        let result = run(sudoPath, ["-n", "-l"])
        return result.status == 0 && SudoListing.allowsSwitchingWithoutPassword(result.output)
    }

    /// Switches with `sudo -n`; never asks for a password.
    static func switchWithoutPassword(awake: Bool) -> SwitchOutcome {
        let command = [PowerSettings.pmsetPath] + PowerSettings.switchArguments(awake: awake)
        let result = run(sudoPath, ["-n"] + command)
        return result.status == 0 ? .done : .failed(result.output.isEmpty ? "sudo exit \(result.status)" : result.output)
    }

    /// Switches through the macOS administrator prompt.
    static func switchWithPrompt(awake: Bool) -> SwitchOutcome {
        let command = ([PowerSettings.pmsetPath] + PowerSettings.switchArguments(awake: awake)).joined(separator: " ")
        let prompt = awake
            ? "Underlid wants to keep this Mac awake with the lid closed."
            : "Underlid wants to let this Mac sleep with the lid closed again."
        return runAsAdministrator(command, prompt: prompt)
    }

    /// Installs the sudo rule through the macOS administrator prompt.
    static func installSudoRule() -> SwitchOutcome {
        runAsAdministrator(
            SudoRule.installCommand(uid: getuid()),
            prompt: "Underlid wants to switch lid-closed sleep without asking for a password again."
        )
    }

    /// True when this user's Underlid rule file exists. sudoers.d can be listed by every user.
    static func sudoRuleInstalled() -> Bool {
        FileManager.default.fileExists(atPath: SudoRule.path(uid: getuid()))
    }

    /// Removes this user's sudo rule through the macOS administrator prompt.
    static func removeSudoRule() -> SwitchOutcome {
        runAsAdministrator(
            SudoRule.removeCommand(uid: getuid()),
            prompt: "Underlid wants to remove its sudo rule, so each switch asks for a password again."
        )
    }

    private static func runAsAdministrator(_ command: String, prompt: String) -> SwitchOutcome {
        let source = "do shell script \(SudoRule.appleScriptLiteral(command)) "
            + "with prompt \(SudoRule.appleScriptLiteral(prompt)) with administrator privileges"
        guard let script = NSAppleScript(source: source) else { return .failed("AppleScript did not compile") }
        var error: NSDictionary?
        script.executeAndReturnError(&error)
        guard let error else { return .done }
        if error[NSAppleScript.errorNumber] as? Int == -128 { return .cancelled }
        return .failed(error[NSAppleScript.errorMessage] as? String ?? "AppleScript error")
    }

    /// True when the lid is closed: `AppleClamshellState` of IOPMrootDomain. False when it cannot
    /// be read, as on a Mac without a lid.
    static func lidClosed() -> Bool {
        let rootDomain = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard rootDomain != IO_OBJECT_NULL else { return false }
        defer { IOObjectRelease(rootDomain) }
        let value = IORegistryEntryCreateCFProperty(rootDomain, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)
        return value?.takeRetainedValue() as? Bool ?? false
    }

    /// Puts the Mac to sleep now. Needs no root, and works only while sleep is allowed.
    static func sleepNow() -> CommandResult {
        run(PowerSettings.pmsetPath, ["sleepnow"])
    }

    /// The internal battery, or nil on a Mac without one.
    static func battery() -> BatteryReading? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        let providing = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let max = description[kIOPSMaxCapacityKey] as? Int,
                  let percent = LowBatteryGuard.percent(current: current, max: max)
            else { continue }
            return BatteryReading(onBattery: providing == kIOPSBatteryPowerValue, percent: percent)
        }
        return nil
    }
}
