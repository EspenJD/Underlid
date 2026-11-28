/// The result of one switch attempt.
public enum SwitchOutcome: Equatable, Sendable {
    case done
    case cancelled
    case failed(String)
}

/// Picks the way to switch: `sudo -n` with the sudo rule, the administrator prompt without it.
public enum Switching {
    public struct Result: Equatable, Sendable {
        public var outcome: SwitchOutcome
        /// The `sudo -n` error when sudo was tried and failed.
        public var sudoError: String?
    }

    /// A failed `sudo -n` always falls back to the prompt, so a wrong probe costs one prompt and
    /// never blocks the switch. `sudo -n` is skipped when the probe found no rule.
    public static func perform(
        ruleInPlace: Bool, sudo: () -> SwitchOutcome, prompt: () -> SwitchOutcome
    ) -> Result {
        guard ruleInPlace else { return Result(outcome: prompt(), sudoError: nil) }
        let outcome = sudo()
        guard case .failed(let error) = outcome else { return Result(outcome: outcome, sudoError: nil) }
        return Result(outcome: prompt(), sudoError: error)
    }
}
