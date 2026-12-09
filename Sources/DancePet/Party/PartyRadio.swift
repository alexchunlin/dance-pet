#if os(macOS)
// Nearby parties use AppKit and CoreBluetooth, so they are part of the Mac app only.
import CoreBluetooth
import Foundation

/// One radio lifetime per hosting or browsing attempt. The versioned service is discoverable only over BLE.
final class PartyRadio: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, CBPeripheralManagerDelegate {
    private static let serviceID = CBUUID(string: "D65C5B31-9E59-48E3-B52D-BFD6F670F501")
    private static let portID = CBUUID(string: CBUUIDL2CAPPSMCharacteristicString)
    private static let uplinkID = CBUUID(string: "D65C5B31-9E59-48E3-B52D-BFD6F670F502")
    private static let downlinkID = CBUUID(string: "D65C5B31-9E59-48E3-B52D-BFD6F670F503")
    private var uplink: CBCharacteristic?
    private var downlink: CBCharacteristic?
    private var guestLink: PartyGATTLink?
    private var hostLinks = [UUID: PartyGATTLink]()
    private var host: CBPeripheralManager?
    private var scanner: CBCentralManager?
    private var port: CBL2CAPPSM?
    private var selected: CBPeripheral?
    private var discoveries = [UUID: CBPeripheral]()
    private(set) var names = [UUID: String]()
    private(set) var connecting = false
    var connected: ((UUID, PartyConnection) -> Void)?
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
        // A static value becomes a cached, openly readable attribute. A dynamic encrypted
        // read lets the system establish trust before opening the encrypted L2CAP channel.
        service.characteristics = [
            CBMutableCharacteristic(type: Self.portID, properties: .read, value: nil, permissions: .readEncryptionRequired),
            CBMutableCharacteristic(type: Self.uplinkID, properties: .writeWithoutResponse,
                                    value: nil, permissions: .writeEncryptionRequired),
            CBMutableCharacteristic(type: Self.downlinkID, properties: [.notify, .notifyEncryptionRequired],
                                    value: nil, permissions: []),
        ]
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
        peripheral.discoverCharacteristics([Self.portID, Self.uplinkID, Self.downlinkID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, let characteristic = service.characteristics?.first(where: { $0.uuid == Self.portID })
        else { failed?("The host has no party channel."); return }
        uplink = service.characteristics?.first { $0.uuid == Self.uplinkID }
        downlink = service.characteristics?.first { $0.uuid == Self.downlinkID }
        peripheral.readValue(for: characteristic)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if characteristic.uuid == Self.downlinkID {
            if error == nil, let bytes = characteristic.value { guestLink?.receive(bytes) }
            return
        }
        guard characteristic.uuid == Self.portID else { return }
        if let error {
            failed?("Could not read the party channel. Accept pairing on both Macs and try again. (\((error as NSError).code))")
            return
        }
        guard let bytes = characteristic.value, bytes.count == 2 else { failed?("Invalid party channel."); return }
        peripheral.openL2CAPChannel(UInt16(bytes[0]) | UInt16(bytes[1]) << 8)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didOpen channel: CBL2CAPChannel?, error: Error?) {
        if let channel { connected?(channel.peer.identifier, PartyStream(channel)) }
    }

    func peripheral(_ peripheral: CBPeripheral, didOpen channel: CBL2CAPChannel?, error: Error?) {
        if let channel {
            connected?(peripheral.identifier, PartyStream(channel))
        } else if let downlink, uplink != nil {
            peripheral.setNotifyValue(true, for: downlink)
        } else {
            failed?("Found the host, but the encrypted channel did not open. Update the host’s Dance Pet and host again.")
        }
    }

    func peripheralManager(_ manager: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        guard request.characteristic.uuid == Self.portID, let port else {
            manager.respond(to: request, withResult: .attributeNotFound)
            return
        }
        let bytes = Data([UInt8(truncatingIfNeeded: port), UInt8(port >> 8)])
        guard (0...bytes.count).contains(request.offset) else {
            manager.respond(to: request, withResult: .invalidOffset)
            return
        }
        request.value = Data(bytes.dropFirst(request.offset))
        manager.respond(to: request, withResult: .success)
    }

    func peripheralManager(_ manager: CBPeripheralManager, central: CBCentral,
                           didSubscribeTo characteristic: CBCharacteristic) {
        guard characteristic.uuid == Self.downlinkID, let target = characteristic as? CBMutableCharacteristic,
              hostLinks[central.identifier] == nil else { return }
        let link = PartyGATTLink(chunkSize: central.maximumUpdateValueLength) { [weak manager] bytes in
            manager?.updateValue(bytes, for: target, onSubscribedCentrals: [central]) == true
        }
        hostLinks[central.identifier] = link
        connected?(central.identifier, link)
        if link.closed { hostLinks.removeValue(forKey: central.identifier) }
    }

    func peripheralManager(_ manager: CBPeripheralManager, central: CBCentral,
                           didUnsubscribeFrom characteristic: CBCharacteristic) {
        if characteristic.uuid == Self.downlinkID { hostLinks.removeValue(forKey: central.identifier)?.close() }
    }

    func peripheralManager(_ manager: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        guard let first = requests.first else { return }
        var writes = [(PartyGATTLink, Data)]()
        for request in requests {
            guard request.characteristic.uuid == Self.uplinkID, request.offset == 0,
                  let bytes = request.value, let link = hostLinks[request.central.identifier] else {
                manager.respond(to: request, withResult: .requestNotSupported)
                return
            }
            writes.append((link, bytes))
        }
        for (link, bytes) in writes { link.receive(bytes) }
        manager.respond(to: first, withResult: .success)
    }

    func peripheralManagerIsReady(toUpdateSubscribers manager: CBPeripheralManager) {
        for link in hostLinks.values { link.flush() }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == Self.downlinkID else { return }
        guard error == nil, characteristic.isNotifying, let uplink else {
            failed?("Could not start the backup Bluetooth connection. Check pairing on both Macs, then try again.")
            return
        }
        guard guestLink == nil else { return }
        let link = PartyGATTLink(chunkSize: peripheral.maximumWriteValueLength(for: .withoutResponse)) { [weak peripheral] data in
            guard let peripheral, peripheral.canSendWriteWithoutResponse else { return false }
            peripheral.writeValue(data, for: uplink, type: .withoutResponse)
            return true
        }
        guestLink = link
        connected?(peripheral.identifier, link)
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        guestLink?.flush()
    }
}
#endif
