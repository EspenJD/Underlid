/// Battery state as the guard needs it.
public struct BatteryReading: Equatable, Sendable {
    public var onBattery: Bool
    public var percent: Int

    public init(onBattery: Bool, percent: Int) {
        self.onBattery = onBattery
        self.percent = percent
    }
}

/// Turns normal sleep back on when the Mac runs on battery and the charge falls to a limit, so a
/// closed Mac in a bag does not run flat.
public enum LowBatteryGuard {
    /// Limits offered in the menu, in percent. 0 means off.
    public static let choices = [0, 5, 10, 20]
    public static let defaultLimit = 10

    /// True when sleep must be turned back on now.
    public static func shouldRestoreSleep(awake: Bool, battery: BatteryReading?, limit: Int) -> Bool {
        guard awake, limit > 0, let battery, battery.onBattery else { return false }
        return battery.percent <= limit
    }

    /// A stored limit, or the default when it is not one of `choices`.
    public static func limit(stored: Int) -> Int {
        choices.contains(stored) ? stored : defaultLimit
    }

    /// True when turning lid-closed sleep off now would trip the guard at once.
    public static func blocksTurningOn(battery: BatteryReading?, limit: Int) -> Bool {
        shouldRestoreSleep(awake: true, battery: battery, limit: limit)
    }

    /// Charge in whole percent from IOKit capacity values, or nil when they make no sense.
    public static func percent(current: Int, max: Int) -> Int? {
        guard max > 0, current >= 0 else { return nil }
        return min(100, current * 100 / max)
    }
}
