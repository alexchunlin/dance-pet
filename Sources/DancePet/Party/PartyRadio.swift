import CoreBluetooth
import Foundation

/// One radio lifetime per hosting or browsing attempt. The versioned service is discoverable only over BLE.
final class PartyRadio: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, CBPeripheralManagerDelegate {
    private static let serviceID = CBUUID(string: "D65C5B31-9E59-48E3-B52D-BFD6F670F501")
    private static let portID = CBUUID(string: CBUUIDL2CAPPSMCharacteristicString)
    private var host: CBPeripheralManager?
    private var scanner: CBCentralManager?
    private var port: CBL2CAPPSM?
    private var selected: CBPeripheral?
    private var discoveries = [UUID: CBPeripheral]()
    private(set) var names = [UUID: String]()
    private(set) var connecting = false
    var connected: ((UUID, PartyStream) -> Void)?
    var failed: ((String) -> Void)?
    var updated: (() -> Void)?
    var advertised: (() -> Void)?

    func start(hosting: Bool) {
        if hosting { host = CBPeripheralManager(delegate: self, queue: .main) }
        else { scanner = CBCentralManager(delegate: self, queue: .main) }
    }

    func stop() {
        if let host, host.state == .poweredOn {
            host.stopAdvertising()
            host.removeAllServices()
            if let port { host.unpublishL2CAPChannel(port) }
        }
        if let scanner, scanner.state == .poweredOn {
            scanner.stopScan()
            if let selected { scanner.cancelPeripheralConnection(selected) }
        }
        selected?.delegate = nil
        host?.delegate = nil
        scanner?.delegate = nil
        host = nil
        scanner = nil
        selected = nil
    }

    func join(_ id: UUID) {
        guard let peripheral = discoveries[id], let scanner, !connecting else { return }
        selected = peripheral
        connecting = true
        scanner.stopScan()
        peripheral.delegate = self
        scanner.connect(peripheral)
    }

    private func ready(_ state: CBManagerState) -> Bool {
        switch state {
        case .poweredOn: return true
        case .poweredOff: failed?("Turn on Bluetooth, then try again.")
        case .unauthorized: failed?("Allow Dance Pet in System Settings → Privacy & Security → Bluetooth.")
        case .unsupported: failed?("This Mac does not support Bluetooth LE parties.")
        case .resetting: failed?("Bluetooth restarted. Please try again.")
        default: break
        }
        return false
    }

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        guard ready(peripheral.state) else { return }
        peripheral.publishL2CAPChannel(withEncryption: true)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didPublishL2CAPChannel PSM: CBL2CAPPSM, error: Error?) {
        guard error == nil, PSM != 0 else { failed?(error?.localizedDescription ?? "Could not open the party channel."); return }
        port = PSM
        let service = CBMutableService(type: Self.serviceID, primary: true)
        let bytes = Data([UInt8(truncatingIfNeeded: PSM), UInt8(PSM >> 8)])
        service.characteristics = [CBMutableCharacteristic(type: Self.portID, properties: .read, value: bytes,
                                                           permissions: .readable)]
        peripheral.add(service)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error { failed?(error.localizedDescription); return }
        peripheral.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [Self.serviceID],
                                     CBAdvertisementDataLocalNameKey: Host.current().localizedName ?? "Dance Pet"])
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if let error { failed?(error.localizedDescription) } else { advertised?() }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard ready(central.state) else { return }
        central.scanForPeripherals(withServices: [Self.serviceID])
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        discoveries[peripheral.identifier] = peripheral
        names[peripheral.identifier] = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? "Nearby Mac"
        updated?()
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([Self.serviceID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        failed?(error?.localizedDescription ?? "Could not reach the party.")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        failed?("Disconnected from the party.")
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == Self.serviceID })
        else { failed?("The party is no longer available."); return }
        peripheral.discoverCharacteristics([Self.portID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, let characteristic = service.characteristics?.first(where: { $0.uuid == Self.portID })
        else { failed?("The host has no party channel."); return }
        peripheral.readValue(for: characteristic)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let bytes = characteristic.value, bytes.count == 2 else { failed?("Invalid party channel."); return }
        peripheral.openL2CAPChannel(UInt16(bytes[0]) | UInt16(bytes[1]) << 8)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didOpen channel: CBL2CAPChannel?, error: Error?) {
        if let channel { connected?(channel.peer.identifier, PartyStream(channel)) }
    }

    func peripheral(_ peripheral: CBPeripheral, didOpen channel: CBL2CAPChannel?, error: Error?) {
        guard let channel else { failed?(error?.localizedDescription ?? "Could not open the Bluetooth link."); return }
        connected?(peripheral.identifier, PartyStream(channel))
    }
}
