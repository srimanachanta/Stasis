import AppKit
import Defaults
import SwiftUI

@MainActor
class MenuBuilder {
    private let viewModel: MenuViewModel
    private let settingsWindowController: SettingsWindowController

    init(
        viewModel: MenuViewModel,
        settingsWindowController: SettingsWindowController
    ) {
        self.viewModel = viewModel
        self.settingsWindowController = settingsWindowController
    }

    func buildMenu() -> NSMenu {
        let menu = NSMenu(title: "Stasis")
        populateMenu(menu)
        return menu
    }

    func populateMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        let mainInfoItem = createMenuItem(
            view: BatteryMainInfoView(viewModel: viewModel)
        )
        menu.addItem(mainInfoItem)

        let sections: [[NSMenuItem]] = [
            buildInfoSection(),
            buildPowerMetricsSection(),
            buildVisualizationSection(),
            buildHardwareSection(),
            buildEnergyModeSection(),
        ]

        for section in sections where !section.isEmpty {
            menu.addItem(NSMenuItem.separator())
            for item in section {
                menu.addItem(item)
            }
        }

        if let issue = viewModel.chargeManagementIssue {
            menu.addItem(NSMenuItem.separator())
            menu.addItem(createIssueItem(message: issue))
        }

        if viewModel.manageChargingEnabled && viewModel.adapterConnected {
            menu.addItem(NSMenuItem.separator())
            menu.addItem(createMenuItem(view: ChargeLimitOverrideToggleView(viewModel: viewModel)))
            menu.addItem(createMenuItem(view: ForceDischargeToggleView(viewModel: viewModel)))
        }

        menu.addItem(NSMenuItem.separator())

        let settingsItem = NSMenuItem(
            title: String(localized:  "Settings"),
            action: #selector(handleSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(
            title: String(localized: "Quit"),
            action: #selector(handleQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func buildInfoSection() -> [NSMenuItem] {
        var items: [NSMenuItem] = []

        if Defaults[.showPowerSource] {
            items.append(
                createInfoItem(
                    label: String(localized: "Power Source"),
                    keyPath: \.powerSourceText
                )
            )
        }
        if Defaults[.showTimeTillDischarge] {
            items.append(
                createInfoItem(
                    label: String(localized: "Time Remaining"),
                    keyPath: \.timeRemainingText
                )
            )
        }
        if Defaults[.showUptime] {
            items.append(createInfoItem(label: String(localized: "Uptime"), keyPath: \.uptimeText))
        }
        if Defaults[.showBatteryMode] {
            items.append(
                createInfoItem(
                    label: String(localized: "Battery Mode"),
                    keyPath: \.batteryModeText
                )
            )
        }
        if Defaults[.showBatteryTemperature] {
            items.append(
                createInfoItem(
                    label: String(localized: "Battery Temperature"),
                    keyPath: \.batteryTemperatureText
                )
            )
        }

        return items
    }

    private func buildPowerMetricsSection() -> [NSMenuItem] {
        var items: [NSMenuItem] = []

        if Defaults[.showInternalPower] {
            items.append(
                createInfoItem(
                    label: String(localized: "Battery"),
                    keyPath: \.internalInputText
                )
            )
        }
        if Defaults[.showExternalPower] {
            items.append(
                createInfoItem(
                    label: String(localized: "Adapter"),
                    keyPath: \.externalInputText
                )
            )
        }

        return items
    }

    private func buildVisualizationSection() -> [NSMenuItem] {
        var items: [NSMenuItem] = []

        if Defaults[.showPowerDistribution] {
            items.append(
                createMenuItem(
                    view: PowerSankeyViewWrapper(viewModel: viewModel)
                )
            )
        }

        return items
    }

    private func buildHardwareSection() -> [NSMenuItem] {
        var items: [NSMenuItem] = []

        if Defaults[.showBatteryCycleCount] {
            items.append(
                createInfoItem(label: String(localized: "Cycle Count"), keyPath: \.cycleCountText)
            )
        }
        if Defaults[.showBatteryHealth] {
            items.append(
                createInfoItem(
                    label: String(localized: "Battery Health"),
                    keyPath: \.batteryHealthText
                )
            )
        }

        return items
    }

    private func buildEnergyModeSection() -> [NSMenuItem] {
        guard Defaults[.showEnergyMode],
            ChargingHelperManager.shared.helperStatus == .installed,
            !viewModel.availableEnergyModes.isEmpty
        else { return [] }

        var items = [createMenuItem(view: EnergyModePickerView(viewModel: viewModel))]
        if let issue = viewModel.energyModeIssue {
            items.append(createIssueItem(message: issue))
        }
        return items
    }

    private func createIssueItem(message: String) -> NSMenuItem {
        // Fix the width so fittingSize measures the wrapped height of long error messages.
        createMenuItem(
            view: ChargeManagementIssue(message: message)
                .frame(width: Self.menuWidth, alignment: .leading)
        )
    }

    private func createInfoItem(
        label: String,
        keyPath: KeyPath<MenuViewModel, String>
    ) -> NSMenuItem {
        createMenuItem(
            view: BatteryAdditionalInfoObserverView(
                label: label,
                viewModel: viewModel,
                keyPath: keyPath
            )
        )
    }

    private static let menuWidth: CGFloat = 300

    private func createMenuItem<V: View>(view: V) -> NSMenuItem {
        let hostingView = NSHostingView(rootView: view)
        let height = hostingView.fittingSize.height
        hostingView.frame = NSRect(
            x: 0,
            y: 0,
            width: Self.menuWidth,
            height: height
        )

        let menuItem = NSMenuItem()
        menuItem.view = hostingView

        return menuItem
    }

    @objc private func handleSettings() {
        settingsWindowController.showSettings()
    }

    @objc private func handleQuit() {
        viewModel.quit()
    }
}

struct BatteryMainInfoView: View {
    let viewModel: MenuViewModel

    var body: some View {
        BatteryMainInfo(
            label: String(localized: "Battery"),
            value: viewModel.batteryPercentageText
        )
    }
}

struct BatteryAdditionalInfoObserverView: View {
    let label: String
    let viewModel: MenuViewModel
    let keyPath: KeyPath<MenuViewModel, String>

    var body: some View {
        BatteryAdditionalInfo(label: label, value: viewModel[keyPath: keyPath])
    }
}

struct PowerSankeyViewWrapper: View {
    let viewModel: MenuViewModel

    var body: some View {
        PowerSankeyView(
            powerSource: viewModel.powerSource,
            isCharging: viewModel.isCharging,
            batteryPower: viewModel.batteryPower,
            adapterPower: viewModel.adapterPower,
            systemPower: viewModel.systemPower
        )
    }
}

struct ChargeLimitOverrideToggleView: View {
    let viewModel: MenuViewModel

    var body: some View {
        HStack {
            Text("Charge Limit Override")
            Spacer(minLength: 20)
            Toggle(
                "Charge Limit Override",
                isOn: Binding(
                    get: { viewModel.chargeLimitOverrideActive },
                    set: { _ in viewModel.toggleChargeLimitOverride() }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            .disabled(viewModel.forceDischargeActive)
        }
        .foregroundColor(.secondary)
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }
}

struct ForceDischargeToggleView: View {
    let viewModel: MenuViewModel

    var body: some View {
        HStack {
            Text("Force Discharge")
            Spacer(minLength: 20)
            Toggle(
                "Force Discharge",
                isOn: Binding(
                    get: { viewModel.forceDischargeActive },
                    set: { _ in viewModel.toggleForceDischarge() }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            .disabled(viewModel.chargeLimitOverrideActive)
        }
        .foregroundColor(.secondary)
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }
}

struct EnergyModePickerView: View {
    let viewModel: MenuViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Energy Mode")
            // A menu-style picker can't open its pop-up while the status menu is tracking, and the
            // segmented control is too wide to share a row with the label.
            EnergyModeSegmentedControl(
                modes: viewModel.availableEnergyModes,
                selection: viewModel.energyMode,
                onSelect: { viewModel.setEnergyMode($0) }
            )
        }
        .foregroundColor(.secondary)
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }
}

/// SwiftUI's segmented picker keeps its natural width on macOS, so this wraps NSSegmentedControl to
/// stretch equally sized segments across the menu.
private struct EnergyModeSegmentedControl: NSViewRepresentable {
    let modes: [EnergyMode]
    let selection: EnergyMode?
    let onSelect: (EnergyMode) -> Void

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(
            labels: [],
            trackingMode: .selectOne,
            target: context.coordinator,
            action: #selector(Coordinator.selectionChanged(_:))
        )
        control.segmentDistribution = .fillEqually
        control.controlSize = .small
        control.font = .systemFont(ofSize: NSFont.systemFontSize(for: .small))
        control.setAccessibilityLabel(String(localized: "Energy Mode"))
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.parent = self
        control.segmentCount = modes.count
        for (index, mode) in modes.enumerated() {
            control.setLabel(mode.title, forSegment: index)
        }
        control.selectedSegment = selection.flatMap { modes.firstIndex(of: $0) } ?? -1
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize, nsView control: NSSegmentedControl, context: Context
    ) -> CGSize? {
        let intrinsicSize = control.intrinsicContentSize
        return CGSize(
            width: max(proposal.width ?? intrinsicSize.width, intrinsicSize.width),
            height: intrinsicSize.height
        )
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject {
        var parent: EnergyModeSegmentedControl

        init(parent: EnergyModeSegmentedControl) {
            self.parent = parent
        }

        @objc func selectionChanged(_ control: NSSegmentedControl) {
            guard parent.modes.indices.contains(control.selectedSegment) else { return }
            parent.onSelect(parent.modes[control.selectedSegment])
        }
    }
}

private extension EnergyMode {
    var title: String {
        switch self {
        case .automatic: String(localized: "Automatic")
        case .lowPower: String(localized: "Low Power")
        case .highPower: String(localized: "High Power")
        }
    }
}
