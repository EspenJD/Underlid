import AppKit
import ServiceManagement
import UnderlidCore
import os

/// The menu bar item and its menu.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let limitKey = "lowBatteryLimit"
    private static let repoURL = URL(string: "https://github.com/EspenJD/Underlid")!

    private let log = Logger(subsystem: "io.github.espenjd.underlid", category: "app")
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let toggleItem = NSMenuItem(title: "Stay awake, also with lid closed", action: #selector(AppDelegate.toggle), keyEquivalent: "")
    private let messageItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let guardItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let guardMenu = NSMenu()
    private let passwordItem = NSMenuItem(title: "Install sudo rule for switching without password…", action: #selector(AppDelegate.installSudoRule), keyEquivalent: "")
    private let removeRuleItem = NSMenuItem(title: "Remove sudo rule (ask for password again)…", action: #selector(AppDelegate.removeSudoRule), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Open at login", action: #selector(AppDelegate.toggleOpenAtLogin), keyEquivalent: "")
    private let quitItem = NSMenuItem(title: "Quit Underlid", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

    private var awake: Bool?
    private var battery: BatteryReading?
    private var passwordless = false
    /// The result of the last action or guard run; cleared by the next action.
    private var message: String?
    private var guardFailed = false
    private var timer: Timer?
    private var powerSource: CFRunLoopSource?

    private var guardLimit: Int {
        get { LowBatteryGuard.limit(stored: UserDefaults.standard.integer(forKey: Self.limitKey)) }
        set { UserDefaults.standard.set(newValue, forKey: Self.limitKey) }
    }

    /// The guard can only switch through `sudo -n`, so it needs the sudo rule.
    private var guardActive: Bool { passwordless && battery != nil && guardLimit > 0 }

    /// True when switching on now would trip the guard at once.
    private var blocked: Bool {
        awake == false && guardActive && LowBatteryGuard.blocksTurningOn(battery: battery, limit: guardLimit)
    }

    /// False when started with `swift run`: no bundle, so no login item.
    private var isBundled: Bool { Bundle.main.bundleIdentifier != nil }

    /// Gatekeeper runs a quarantined app that was not moved from a random read-only path; a login
    /// item would point to a path that is gone after the next login.
    private var isTranslocated: Bool { Bundle.main.bundlePath.contains("/AppTranslocation/") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [Self.limitKey: LowBatteryGuard.defaultLimit])
        buildMenu()

        passwordless = Power.canSwitchWithoutPassword()
        refresh()
        updateLoginItem()

        // Picks up changes made with pmset in a terminal.
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        // Battery level and power source changes drive the low-battery guard.
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            MainActor.assumeIsolated {
                Unmanaged<AppDelegate>.fromOpaque(context).takeUnretainedValue().refresh()
            }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            powerSource = source
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private func buildMenu() {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        for item in [toggleItem, passwordItem, removeRuleItem, loginItem] {
            item.target = self
        }
        messageItem.isEnabled = false

        for limit in LowBatteryGuard.choices {
            let item = NSMenuItem(title: limit == 0 ? "Off" : "\(limit) %", action: #selector(setGuardLimit(_:)), keyEquivalent: "")
            item.target = self
            item.tag = limit
            guardMenu.addItem(item)
        }
        guardItem.submenu = guardMenu

        let aboutItem = NSMenuItem(title: "About Underlid", action: #selector(about), keyEquivalent: "")
        aboutItem.target = self

        menu.addItem(toggleItem)
        menu.addItem(messageItem)
        menu.addItem(.separator())
        menu.addItem(guardItem)
        menu.addItem(passwordItem)
        menu.addItem(removeRuleItem)
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(aboutItem)
        menu.addItem(quitItem)
        statusItem.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        // Probed here and after a failed `sudo -n`, not on every refresh: each probe runs sudo.
        passwordless = Power.canSwitchWithoutPassword()
        refresh()
        updateLoginItem()
    }

    // MARK: - State

    private func refresh() {
        awake = Power.sleepDisabled()
        battery = Power.battery()
        enforceGuard()
        updateMenu()
    }

    /// Turns sleep back on when the battery reaches the limit. Works only without a password:
    /// nobody is there to type one into a closed Mac.
    private func enforceGuard() {
        guard let battery, LowBatteryGuard.shouldRestoreSleep(awake: awake == true, battery: battery, limit: guardLimit) else {
            guardFailed = false
            return
        }
        guard passwordless else { return }
        switch Power.switchWithoutPassword(awake: false) {
        case .done:
            guardFailed = false
            log.notice("Battery at \(battery.percent) %: sleep is on again")
            message = "Sleep turned back on at \(battery.percent) % battery"
            // A closed lid does not always sleep the Mac by itself once sleep is allowed again,
            // and an idle-sleep assertion (caffeinate) would keep it awake until the battery dies.
            if Power.lidClosed() {
                let result = Power.sleepNow()
                if result.status != 0 {
                    log.error("pmset sleepnow failed: \(result.output, privacy: .public)")
                }
            }
        case .failed(let reason):
            // Tried again on each refresh; logged once per low-battery episode.
            if !guardFailed {
                log.error("Battery at \(battery.percent) %: could not turn sleep back on: \(reason, privacy: .public)")
            }
            guardFailed = true
            message = "Low battery: could not turn sleep back on"
            passwordless = Power.canSwitchWithoutPassword()
        case .cancelled:
            break
        }
        awake = Power.sleepDisabled()
    }

    private func updateMenu() {
        let symbol: String
        let tooltip: String
        switch awake {
        case true?:
            symbol = "cup.and.saucer.fill"
            tooltip = "Underlid: stays awake, also with lid closed"
        case false?:
            symbol = "cup.and.saucer"
            tooltip = "Underlid: sleeps as usual"
        case nil:
            symbol = "exclamationmark.triangle"
            tooltip = "Underlid: cannot read pmset"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
        image?.isTemplate = true
        statusItem.button?.image = image
        // Without the symbol the item would be invisible.
        statusItem.button?.title = image == nil ? "Underlid" : ""
        statusItem.length = image == nil ? NSStatusItem.variableLength : NSStatusItem.squareLength
        statusItem.button?.toolTip = tooltip

        toggleItem.state = awake == true ? .on : .off
        toggleItem.isEnabled = awake != nil && !blocked

        // Live state first, so these lines never go stale.
        let notice = if awake == nil {
            "Cannot read the sleep setting (pmset -g)"
        } else if blocked, let battery {
            "Battery \(battery.percent) %: at or below the \(guardLimit) % low-battery limit"
        } else {
            message
        }
        messageItem.title = notice ?? ""
        messageItem.isHidden = notice == nil

        guardItem.isHidden = battery == nil
        guardItem.isEnabled = passwordless
        guardItem.title = if !passwordless {
            "Low-battery sleep: needs sudo rule"
        } else if guardLimit == 0 {
            "Low-battery sleep: Off"
        } else {
            "Low-battery sleep: \(guardLimit) %"
        }
        for item in guardMenu.items {
            item.state = item.tag == guardLimit ? .on : .off
        }

        passwordItem.isHidden = passwordless
        removeRuleItem.isHidden = !Power.sudoRuleInstalled()

        quitItem.title = switch (awake == true, guardActive) {
        case (true, true): "Quit Underlid (Mac stays awake, low-battery sleep stops)"
        case (true, false): "Quit Underlid (Mac stays awake)"
        default: "Quit Underlid"
        }
    }

    /// Reads the login item state; called on menu open, not on every refresh.
    private func updateLoginItem() {
        loginItem.isHidden = !isBundled
        guard isBundled else { return }
        loginItem.isEnabled = !isTranslocated
        if isTranslocated {
            loginItem.title = "Open at login: move Underlid to Applications, then open it again"
            loginItem.state = .off
            return
        }
        switch SMAppService.mainApp.status {
        case .enabled:
            loginItem.title = "Open at login"
            loginItem.state = .on
        case .requiresApproval:
            loginItem.title = "Open at login: approve in System Settings…"
            loginItem.state = .mixed
        default:
            loginItem.title = "Open at login"
            loginItem.state = .off
        }
    }

    // MARK: - Actions

    @objc private func toggle() {
        message = nil
        guard let awake else { return }
        let target = !awake
        // The menu disables the item while blocked; the battery may have changed since it opened.
        if blocked {
            updateMenu()
            return
        }

        let result = Switching.perform(
            ruleInPlace: passwordless,
            sudo: { Power.switchWithoutPassword(awake: target) },
            prompt: { Power.switchWithPrompt(awake: target) }
        )
        if let error = result.sudoError {
            log.error("sudo -n failed, asked for the password instead: \(error, privacy: .public)")
            passwordless = Power.canSwitchWithoutPassword()
        }
        switch result.outcome {
        case .done, .cancelled:
            break
        case .failed(let reason):
            log.error("Switch failed: \(reason, privacy: .public)")
            message = "Switch failed: \(reason)"
        }
        refresh()
    }

    @objc private func installSudoRule() {
        message = nil
        switch Power.installSudoRule() {
        case .done:
            passwordless = Power.canSwitchWithoutPassword()
            if !passwordless { message = "Sudo rule installed, but sudo still asks for a password" }
        case .cancelled:
            break
        case .failed(let reason):
            log.error("Sudo rule install failed: \(reason, privacy: .public)")
            message = "Sudo rule not installed: \(reason)"
        }
        refresh()
    }

    @objc private func removeSudoRule() {
        message = nil
        switch Power.removeSudoRule() {
        case .done:
            passwordless = Power.canSwitchWithoutPassword()
            if passwordless { message = "Sudo rule removed, but another sudo rule still allows switching" }
        case .cancelled:
            break
        case .failed(let reason):
            log.error("Sudo rule removal failed: \(reason, privacy: .public)")
            message = "Sudo rule not removed: \(reason)"
        }
        refresh()
    }

    @objc private func setGuardLimit(_ sender: NSMenuItem) {
        message = nil
        guardLimit = sender.tag
        refresh()
    }

    @objc private func toggleOpenAtLogin() {
        message = nil
        guard !isTranslocated else { return }
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled:
                try service.unregister()
            case .requiresApproval:
                SMAppService.openSystemSettingsLoginItems()
            default:
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            log.error("Open at login: \(error.localizedDescription, privacy: .public)")
            if service.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            } else {
                message = "Open at login: \(error.localizedDescription)"
            }
        }
        updateLoginItem()
        updateMenu()
    }

    @objc private func about() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let credits = NSAttributedString(
            string: Self.repoURL.absoluteString.replacingOccurrences(of: "https://", with: ""),
            attributes: [
                .link: Self.repoURL,
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .paragraphStyle: paragraph,
            ]
        )
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}
