import Foundation
import IOBluetooth

/// Paired Bluetooth devices: connect or disconnect with one click, and a heads-up in the notch
/// when one connects. Off until you turn it on (macOS asks for Bluetooth access the first time).
final class BluetoothService: NSObject, ObservableObject {
    struct Device: Identifiable, Equatable {
        let id: String
        let name: String
        var isConnected: Bool
        let symbol: String
    }

    @Published private(set) var devices: [Device] = []
    @Published private(set) var busyID: String?

    /// Called with the device and whether it just connected (true) or disconnected (false).
    var onConnectionChange: ((Device, Bool) -> Void)?

    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotifications: [String: IOBluetoothUserNotification] = [:]
    private var started = false
    private var startedAt = Date()

    func start() {
        guard Prefs.bluetoothEnabled, !SnapshotMode.isActive else { return }
        if !started {
            started = true
            startedAt = Date()
            connectNotification = IOBluetoothDevice.register(
                forConnectNotifications: self,
                selector: #selector(deviceConnected(_:device:))
            )
        }
        refresh()
    }

    func stop() {
        guard started else { return }
        connectNotification?.unregister()
        connectNotification = nil
        disconnectNotifications.values.forEach { $0.unregister() }
        disconnectNotifications.removeAll()
        started = false
        devices = []
    }

    func refresh() {
        guard Prefs.bluetoothEnabled else { return }
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        devices = paired.map(Self.describe).sorted { lhs, rhs in
            if lhs.isConnected != rhs.isConnected { return lhs.isConnected }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        for device in paired where device.isConnected() {
            watchDisconnect(device)
        }
    }

    func toggle(_ device: Device) {
        guard busyID == nil,
              let target = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice])?.first(where: { $0.addressString == device.id }) else {
            return
        }
        busyID = device.id
        let wasConnected = target.isConnected()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            if wasConnected {
                target.closeConnection()
            } else {
                target.openConnection()
            }
            DispatchQueue.main.async {
                self?.busyID = nil
                self?.refresh()
            }
        }
    }

    // MARK: Notifications

    // IOBluetooth calls these on its own queue. Everything here ends up touching published state and
    // the notch window, so hop to the main thread first (off-main window work crashes AppKit).
    @objc private func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.started else { return }
            self.watchDisconnect(device)
            self.refresh()
            // macOS reports every already connected device when we first register; skip those.
            guard Date().timeIntervalSince(self.startedAt) > 3 else { return }
            self.onConnectionChange?(Self.describe(device), true)
        }
    }

    @objc private func deviceDisconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.started else { return }
            if let address = device.addressString {
                self.disconnectNotifications.removeValue(forKey: address)?.unregister()
            }
            self.refresh()
            var described = Self.describe(device)
            described.isConnected = false
            self.onConnectionChange?(described, false)
        }
    }

    private func watchDisconnect(_ device: IOBluetoothDevice) {
        guard let address = device.addressString, disconnectNotifications[address] == nil else { return }
        if let note = device.register(forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:))) {
            disconnectNotifications[address] = note
        }
    }

    private static func describe(_ device: IOBluetoothDevice) -> Device {
        let major = device.deviceClassMajor
        let minor = device.deviceClassMinor
        let symbol: String
        switch major {
        case 0x04: symbol = "headphones"          // Audio and video
        case 0x05:                                // Peripheral
            if minor & 0x10 != 0 { symbol = "keyboard" }
            else if minor & 0x20 != 0 { symbol = "computermouse" }
            else { symbol = "gamecontroller" }
        case 0x02: symbol = "iphone"              // Phone
        case 0x01: symbol = "laptopcomputer"      // Computer
        default: symbol = "dot.radiowaves.left.and.right"
        }
        return Device(
            id: device.addressString ?? UUID().uuidString,
            name: device.name ?? "Bluetooth device",
            isConnected: device.isConnected(),
            symbol: symbol
        )
    }
}

// MARK: Sample data for rendered screenshots

extension BluetoothService {
    func preview(_ sample: [Device]) { devices = sample }
}
