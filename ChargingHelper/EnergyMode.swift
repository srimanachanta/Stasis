import Foundation
import IOKit.ps
import notify

nonisolated enum EnergyMode: Int, CaseIterable, Identifiable, Sendable {
    case automatic = 0
    case lowPower = 1
    case highPower = 2

    var id: Int { rawValue }
}

nonisolated enum EnergyModeError: LocalizedError {
    case unavailable
    case unsupported(EnergyMode)
    case writeFailed(IOReturn)
    case verificationFailed

    var errorDescription: String? {
        switch self {
        case .unavailable:
            "Energy mode preferences are unavailable"
        case .unsupported(let mode):
            "Energy mode \(mode.rawValue) is not supported on this power source"
        case .writeFailed(let result):
            "Failed to write energy mode preferences (0x\(String(UInt32(bitPattern: result), radix: 16)))"
        case .verificationFailed:
            "macOS did not apply the energy mode"
        }
    }
}

/// Reads and writes the Energy Mode from System Settings > Battery through the private IOKit power
/// management preferences that `pmset` uses. Writing requires root: the IOPMSetEnergyModePreference call
/// used by System Settings is rejected by powerd without a private entitlement.
nonisolated enum EnergyModePreferences {
    private static let iokitPath = "/System/Library/Frameworks/IOKit.framework/IOKit"
    // `pmset powermode` stores the mode under this key, which also holds High Power on Macs that support it.
    private static let modeKey = "LowPowerMode"
    private static let highPowerFeature = "HighPowerMode"
    private static let preferencesChangedNotification = "com.apple.system.powermanagement.prefschange"

    private typealias CopyPreferences = @convention(c) () -> Unmanaged<CFDictionary>?
    private typealias SetPreferences = @convention(c) (CFDictionary) -> IOReturn
    private typealias FeatureIsAvailable = @convention(c) (CFString, CFString) -> Bool

    static var currentPowerSource: String {
        let snapshot = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        return IOPSGetProvidingPowerSourceType(snapshot).takeUnretainedValue() as String
    }

    static func availableModes(for powerSource: String) -> [EnergyMode] {
        guard let featureIsAvailable = function("IOPMFeatureIsAvailable", as: FeatureIsAvailable.self),
            featureIsAvailable(modeKey as CFString, powerSource as CFString)
        else { return [] }
        let highPowerAvailable = featureIsAvailable(highPowerFeature as CFString, powerSource as CFString)
        return EnergyMode.allCases.filter { $0 != .highPower || highPowerAvailable }
    }

    static func currentMode(for powerSource: String) -> EnergyMode? {
        guard let sourcePreferences = copyPreferences()?[powerSource] as? [String: Any] else { return nil }
        return EnergyMode(rawValue: sourcePreferences[modeKey] as? Int ?? EnergyMode.automatic.rawValue)
    }

    static func setMode(_ mode: EnergyMode, for powerSource: String) throws {
        guard availableModes(for: powerSource).contains(mode) else {
            throw EnergyModeError.unsupported(mode)
        }
        guard let setPreferences = function("IOPMSetPMPreferences", as: SetPreferences.self),
            var preferences = copyPreferences(),
            var sourcePreferences = preferences[powerSource] as? [String: Any]
        else { throw EnergyModeError.unavailable }

        sourcePreferences[modeKey] = mode.rawValue
        preferences[powerSource] = sourcePreferences
        let result = setPreferences(preferences as CFDictionary)
        guard result == kIOReturnSuccess else { throw EnergyModeError.writeFailed(result) }
        guard currentMode(for: powerSource) == mode else { throw EnergyModeError.verificationFailed }
    }

    /// Yields when the energy mode preferences or the providing power source change.
    static func changes() -> AsyncStream<Void> {
        AsyncStream { continuation in
            var tokens: [Int32] = []
            for name in [preferencesChangedNotification, kIOPSNotifyPowerSource] {
                var token: Int32 = 0
                let status = notify_register_dispatch(name, &token, DispatchQueue.global()) { _ in
                    continuation.yield()
                }
                if status == NOTIFY_STATUS_OK {
                    tokens.append(token)
                }
            }
            continuation.onTermination = { [tokens] _ in
                tokens.forEach { notify_cancel($0) }
            }
        }
    }

    private static func copyPreferences() -> [String: Any]? {
        guard let copyPreferences = function("IOPMCopyPMPreferences", as: CopyPreferences.self) else {
            return nil
        }
        return copyPreferences()?.takeRetainedValue() as? [String: Any]
    }

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        guard let handle = dlopen(iokitPath, RTLD_NOW), let symbol = dlsym(handle, name) else {
            return nil
        }
        return unsafeBitCast(symbol, to: type)
    }
}
