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
    private let toggleItem = NSMenuItem(title: "Stay awake with lid closed", action: #selector(AppDelegate.toggle), keyEquivalent: "")
    private let messageItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let guardItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let guardMenu = NSMenu()
    private let passwordItem = NSMenuItem(title: "Allow switching without password…", action: #selector(AppDelegate.allowWithoutPassword), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Open at login", action: #selector(AppDelegate.toggleOpenAtLogin), keyEquivalent: "")
    private let quitItem = NSMenuItem(title: "Quit Underlid", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

    private var awake: Bool?
    private var battery: BatteryReading?
    private var passwordless = false
    private var message: String?
    private var timer: Timer?
    private var powerSource: CFRunLoopSource?

    private var guardLimit: Int {
        get { UserDefaults.standard.integer(forKey: Self.limitKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.limitKey) }
    }

    /// False when started with `swift run`: no bundle, so no login item.
    private var isBundled: Bool { Bundle.main.bundleIdentifier != nil }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [Self.limitKey: LowBatteryGuard.defaultLimit])
        buildMenu()

        passwordless = Power.canSwitchWithoutPassword()
        refresh()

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

        for item in [toggleItem, passwordItem, loginItem] {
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
        guard passwordless, let battery,
              LowBatteryGuard.shouldRestoreSleep(awake: awake == true, battery: battery, limit: guardLimit)
        else { return }
        switch Power.switchWithoutPassword(awake: false) {
        case .done:
            log.notice("Battery at \(battery.percent) %: lid-closed sleep is on again")
            message = "Sleep turned back on at \(battery.percent) % battery"
        case .failed(let reason):
            log.error("Battery at \(battery.percent) %: could not turn sleep back on: \(reason, privacy: .public)")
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
            tooltip = "Underlid: stays awake with lid closed"
        case false?:
            symbol = "cup.and.saucer"
            tooltip = "Underlid: sleeps with lid closed"
        case nil:
            symbol = "exclamationmark.triangle"
            tooltip = "Underlid: cannot read pmset"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = tooltip

        toggleItem.state = awake == true ? .on : .off
        toggleItem.isEnabled = awake != nil

        messageItem.title = message ?? ""
        messageItem.isHidden = message == nil

        guardItem.isHidden = battery == nil
        guardItem.title = guardLimit == 0 ? "Low-battery sleep: Off" : "Low-battery sleep: \(guardLimit) %"
        for item in guardMenu.items {
            item.state = item.tag == guardLimit ? .on : .off
        }

        passwordItem.isHidden = passwordless

        loginItem.isHidden = !isBundled
        if isBundled {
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

        quitItem.title = awake == true ? "Quit Underlid (Mac stays awake with lid closed)" : "Quit Underlid"
    }

    // MARK: - Actions

    @objc private func toggle() {
        guard let awake else { return }
        let target = !awake
        if target, let battery, LowBatteryGuard.blocksTurningOn(battery: battery, limit: guardLimit) {
            message = "Battery at \(battery.percent) %: at or below the \(guardLimit) % low-battery limit"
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
        case .done:
            message = nil
        case .cancelled:
            break
        case .failed(let reason):
            log.error("Switch failed: \(reason, privacy: .public)")
            message = "Switch failed: \(reason)"
        }
        refresh()
    }

    @objc private func allowWithoutPassword() {
        switch Power.installSudoRule() {
        case .done:
            passwordless = Power.canSwitchWithoutPassword()
            message = passwordless ? nil : "Sudo rule installed, but sudo still asks for a password"
        case .cancelled:
            break
        case .failed(let reason):
            log.error("Sudo rule install failed: \(reason, privacy: .public)")
            message = "Sudo rule not installed: \(reason)"
        }
        updateMenu()
    }

    @objc private func setGuardLimit(_ sender: NSMenuItem) {
        guardLimit = sender.tag
        refresh()
    }

    @objc private func toggleOpenAtLogin() {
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
            message = nil
        } catch {
            log.error("Open at login: \(error.localizedDescription, privacy: .public)")
            message = "Open at login: \(error.localizedDescription)"
        }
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
