import Testing
import Foundation
import CastDomain

@Suite
struct TVDeviceFromTXTTests {
    // Test 1: Returns nil when version is not "1"
    @Test("fromTXT returns nil for invalid version")
    func returnsNilForInvalidVersion() {
        let txt: [String: String] = ["v": "2", "id": "test"]
        let result = TVDevice.fromTXT(serviceName: "Test", txt: txt)
        #expect(result == nil)
    }

    // Test 2: Returns nil when id is missing
    @Test("fromTXT returns nil when id is missing")
    func returnsNilWhenIdMissing() {
        let txt: [String: String] = ["v": "1", "nm": "Test Device"]
        let result = TVDevice.fromTXT(serviceName: "Test", txt: txt)
        #expect(result == nil)
    }

    // Test 3: Returns nil when id is empty
    @Test("fromTXT returns nil when id is empty")
    func returnsNilWhenIdEmpty() {
        let txt: [String: String] = ["v": "1", "id": ""]
        let result = TVDevice.fromTXT(serviceName: "Test", txt: txt)
        #expect(result == nil)
    }

    // Test 4: Name falls back to serviceName when nm is missing
    @Test("fromTXT uses serviceName when nm is missing")
    func namesFallsbackToServiceName() {
        let txt: [String: String] = ["v": "1", "id": "device1"]
        let result = TVDevice.fromTXT(serviceName: "MyTV", txt: txt)
        #expect(result?.name == "MyTV")
    }

    // Test 5: Name falls back to serviceName when nm is empty
    @Test("fromTXT uses serviceName when nm is empty")
    func namesFallsbackToServiceNameWhenEmpty() {
        let txt: [String: String] = ["v": "1", "id": "device1", "nm": ""]
        let result = TVDevice.fromTXT(serviceName: "MyTV", txt: txt)
        #expect(result?.name == "MyTV")
    }

    // Test 6: Valid device with all fields
    @Test("fromTXT parses valid complete device")
    func parsesValidCompleteDevice() {
        let txt: [String: String] = [
            "v": "1",
            "id": "device1",
            "nm": "Living Room TV",
            "md": "Samsung",
            "res": "1920x1080",
            "vc": "h264,vp8"
        ]
        let result = TVDevice.fromTXT(serviceName: "TV", txt: txt)
        #expect(result != nil)
        #expect(result?.id == "device1")
        #expect(result?.name == "Living Room TV")
        #expect(result?.model == "Samsung")
        #expect(result?.maxResolution == Resolution(width: 1920, height: 1080))
        #expect(result?.videoCodecs == ["h264", "vp8"])
        #expect(result?.source == .discovered)
    }

    // Test 7: Malformed resolution returns nil resolution
    @Test("fromTXT returns nil resolution for malformed res")
    func malformedResolutionReturnsNil() {
        let txt: [String: String] = [
            "v": "1",
            "id": "device1",
            "res": "invalid"
        ]
        let result = TVDevice.fromTXT(serviceName: "TV", txt: txt)
        #expect(result != nil)
        #expect(result?.maxResolution == nil)
    }

    // Test 8: Missing resolution is handled
    @Test("fromTXT handles missing resolution")
    func missingResolutionIsNil() {
        let txt: [String: String] = [
            "v": "1",
            "id": "device1"
        ]
        let result = TVDevice.fromTXT(serviceName: "TV", txt: txt)
        #expect(result != nil)
        #expect(result?.maxResolution == nil)
    }

    // Test 9: Empty videoCodecs
    @Test("fromTXT returns empty videoCodecs when vc is missing")
    func emptyVideoCodecsWhenMissing() {
        let txt: [String: String] = [
            "v": "1",
            "id": "device1"
        ]
        let result = TVDevice.fromTXT(serviceName: "TV", txt: txt)
        #expect(result?.videoCodecs == [])
    }

    // Test 10: Empty videoCodecs string
    @Test("fromTXT returns empty videoCodecs when vc is empty")
    func emptyVideoCodecsWhenEmpty() {
        let txt: [String: String] = [
            "v": "1",
            "id": "device1",
            "vc": ""
        ]
        let result = TVDevice.fromTXT(serviceName: "TV", txt: txt)
        #expect(result?.videoCodecs == [])
    }

    // Test 11: Endpoint is service type for discovered device
    @Test("fromTXT creates service endpoint")
    func createsServiceEndpoint() {
        let txt: [String: String] = ["v": "1", "id": "device1"]
        let result = TVDevice.fromTXT(serviceName: "TestService._http._tcp.local.", txt: txt)
        #expect(result?.endpoint == .service(name: "TestService._http._tcp.local."))
    }
}

@Suite
struct ManualEntryParseTests {
    // Test 1: Simple host:port format
    @Test("parse handles host:port format")
    func parsesHostPort() {
        let result = ManualEntry.parse("192.168.1.20:47800")
        guard case .success(let device) = result else {
            #expect(Bool(false), "Should succeed")
            return
        }
        #expect(device.id == "manual:192.168.1.20:47800")
        #expect(device.name == "192.168.1.20")
        #expect(device.source == .manual)
    }

    // Test 2: Host only, port defaults to 47800
    @Test("parse defaults port to 47800")
    func defaultsPortTo47800() {
        let result = ManualEntry.parse("192.168.1.20")
        guard case .success(let device) = result else {
            #expect(Bool(false), "Should succeed")
            return
        }
        #expect(device.id == "manual:192.168.1.20:47800")
        #expect(device.name == "192.168.1.20")
    }

    // Test 3: Whitespace trimming
    @Test("parse trims whitespace")
    func trimsWhitespace() {
        let result = ManualEntry.parse("  192.168.1.20:8080  ")
        guard case .success(let device) = result else {
            #expect(Bool(false), "Should succeed")
            return
        }
        #expect(device.name == "192.168.1.20")
    }

    // Test 4: Empty input error
    @Test("parse rejects empty input")
    func rejectsEmpty() {
        let result = ManualEntry.parse("")
        if case .success = result {
            #expect(Bool(false), "Should have failed")
        }
    }

    // Test 5: Empty after trim error
    @Test("parse rejects whitespace-only input")
    func rejectsWhitespaceOnly() {
        let result = ManualEntry.parse("   ")
        if case .success = result {
            #expect(Bool(false), "Should have failed")
        }
    }

    // Test 6: Non-numeric port error
    @Test("parse rejects non-numeric port")
    func rejectsNonNumericPort() {
        let result = ManualEntry.parse("192.168.1.20:abc")
        if case .success = result {
            #expect(Bool(false), "Should have failed")
        }
    }

    // Test 7: Port 0 error
    @Test(arguments: [0])
    func rejectsPortZero(port: UInt16) {
        let result = ManualEntry.parse("192.168.1.20:0")
        if case .success = result {
            #expect(Bool(false), "Should have failed")
        }
    }

    // Test 8: Port > 65535 error
    @Test("parse rejects port > 65535")
    func rejectsPortTooLarge() {
        let result = ManualEntry.parse("192.168.1.20:65536")
        if case .success = result {
            #expect(Bool(false), "Should have failed")
        }
    }

    // Test 9: Valid port boundaries
    @Test(arguments: [(1, UInt16(1)), (65535, UInt16(65535))])
    func acceptsValidPortBoundaries(input: Int, expected: UInt16) {
        let result = ManualEntry.parse("192.168.1.20:\(input)")
        guard case .success(let device) = result else {
            #expect(Bool(false), "Should succeed")
            return
        }
        #expect(device.endpoint == .hostPort(host: "192.168.1.20", port: expected))
    }

    // Test 10: Endpoint type is hostPort
    @Test("parse creates hostPort endpoint")
    func createsHostPortEndpoint() {
        let result = ManualEntry.parse("example.com:8080")
        guard case .success(let device) = result else {
            #expect(Bool(false), "Should succeed")
            return
        }
        #expect(device.endpoint == .hostPort(host: "example.com", port: 8080))
    }
}

@Suite
struct DeviceDirectoryTests {
    // Test 1: Empty directory
    @Test("empty directory has no devices")
    func emptyDirectory() {
        let dir = DeviceDirectory()
        #expect(dir.devices.isEmpty)
    }

    // Test 2: Found event adds discovered device
    @Test("found event adds device")
    func foundAddsDevice() {
        var dir = DeviceDirectory()
        let device = TVDevice(
            id: "device1",
            name: "TV1",
            model: nil,
            endpoint: .service(name: "service1"),
            maxResolution: nil,
            videoCodecs: [],
            source: .discovered
        )
        dir.apply(.found(device))
        #expect(dir.devices.count == 1)
        #expect(dir.devices[0].id == "device1")
    }

    // Test 3: Found with same id updates device
    @Test("found with same id updates device")
    func foundUpdatesDevice() {
        var dir = DeviceDirectory()
        let device1 = TVDevice(
            id: "device1",
            name: "TV1",
            model: nil,
            endpoint: .service(name: "service1"),
            maxResolution: nil,
            videoCodecs: [],
            source: .discovered
        )
        let device2 = TVDevice(
            id: "device1",
            name: "TV1 Updated",
            model: "Samsung",
            endpoint: .service(name: "service1"),
            maxResolution: nil,
            videoCodecs: [],
            source: .discovered
        )
        dir.apply(.found(device1))
        dir.apply(.found(device2))
        #expect(dir.devices.count == 1)
        #expect(dir.devices[0].name == "TV1 Updated")
    }

    // Test 4: Lost removes discovered device
    @Test("lost removes discovered device")
    func lostRemovesDevice() {
        var dir = DeviceDirectory()
        let device = TVDevice(
            id: "device1",
            name: "TV1",
            model: nil,
            endpoint: .service(name: "service1"),
            maxResolution: nil,
            videoCodecs: [],
            source: .discovered
        )
        dir.apply(.found(device))
        dir.apply(.lost(id: "device1"))
        #expect(dir.devices.isEmpty)
    }

    // Test 5: Lost does not remove manual device
    @Test("lost does not remove manual device")
    func lostDoesNotRemoveManual() {
        var dir = DeviceDirectory()
        let device = TVDevice(
            id: "manual:host:port",
            name: "host",
            model: nil,
            endpoint: .hostPort(host: "host", port: 47800),
            maxResolution: nil,
            videoCodecs: [],
            source: .manual
        )
        dir.addManual(device)
        dir.apply(.lost(id: "manual:host:port"))
        #expect(dir.devices.count == 1)
    }

    // Test 6: Reset removes all discovered, keeps manual
    @Test("reset removes discovered, keeps manual")
    func resetRemovesDiscoveredKeepsManual() {
        var dir = DeviceDirectory()
        let discovered = TVDevice(
            id: "device1",
            name: "TV1",
            model: nil,
            endpoint: .service(name: "service1"),
            maxResolution: nil,
            videoCodecs: [],
            source: .discovered
        )
        let manual = TVDevice(
            id: "manual:host:port",
            name: "host",
            model: nil,
            endpoint: .hostPort(host: "host", port: 47800),
            maxResolution: nil,
            videoCodecs: [],
            source: .manual
        )
        dir.apply(.found(discovered))
        dir.addManual(manual)
        dir.apply(.reset)
        #expect(dir.devices.count == 1)
        #expect(dir.devices[0].id == "manual:host:port")
    }

    // Test 7: addManual adds device with manual source
    @Test("addManual adds manual device")
    func addManualAddsDevice() {
        var dir = DeviceDirectory()
        let device = TVDevice(
            id: "manual:host:port",
            name: "host",
            model: nil,
            endpoint: .hostPort(host: "host", port: 47800),
            maxResolution: nil,
            videoCodecs: [],
            source: .manual
        )
        dir.addManual(device)
        #expect(dir.devices.count == 1)
        #expect(dir.devices[0].source == .manual)
    }

    // Test 8: removeManual removes by id
    @Test("removeManual removes by id")
    func removeManualRemovesById() {
        var dir = DeviceDirectory()
        let device = TVDevice(
            id: "manual:host:port",
            name: "host",
            model: nil,
            endpoint: .hostPort(host: "host", port: 47800),
            maxResolution: nil,
            videoCodecs: [],
            source: .manual
        )
        dir.addManual(device)
        dir.removeManual(id: "manual:host:port")
        #expect(dir.devices.isEmpty)
    }

    // Test 9: Devices sorted - discovered before manual
    @Test("devices sorted: discovered first")
    func discoveredBeforeManual() {
        var dir = DeviceDirectory()
        let manual = TVDevice(
            id: "manual:host:port",
            name: "Ahost",
            model: nil,
            endpoint: .hostPort(host: "host", port: 47800),
            maxResolution: nil,
            videoCodecs: [],
            source: .manual
        )
        let discovered = TVDevice(
            id: "device1",
            name: "Bhost",
            model: nil,
            endpoint: .service(name: "service1"),
            maxResolution: nil,
            videoCodecs: [],
            source: .discovered
        )
        dir.addManual(manual)
        dir.apply(.found(discovered))
        #expect(dir.devices[0].source == .discovered)
        #expect(dir.devices[1].source == .manual)
    }

    // Test 10: Devices sorted by name (case-insensitive)
    @Test("devices sorted by name within group")
    func sortedByNameCaseInsensitive() {
        var dir = DeviceDirectory()
        let device1 = TVDevice(
            id: "device1",
            name: "Zebra",
            model: nil,
            endpoint: .service(name: "service1"),
            maxResolution: nil,
            videoCodecs: [],
            source: .discovered
        )
        let device2 = TVDevice(
            id: "device2",
            name: "Apple",
            model: nil,
            endpoint: .service(name: "service2"),
            maxResolution: nil,
            videoCodecs: [],
            source: .discovered
        )
        dir.apply(.found(device1))
        dir.apply(.found(device2))
        #expect(dir.devices[0].name == "Apple")
        #expect(dir.devices[1].name == "Zebra")
    }

    // Test 11: Tied by name, sorted by id
    @Test("devices with same name sorted by id")
    func tiedBySortedById() {
        var dir = DeviceDirectory()
        let device1 = TVDevice(
            id: "zzz",
            name: "TV",
            model: nil,
            endpoint: .service(name: "service1"),
            maxResolution: nil,
            videoCodecs: [],
            source: .discovered
        )
        let device2 = TVDevice(
            id: "aaa",
            name: "TV",
            model: nil,
            endpoint: .service(name: "service2"),
            maxResolution: nil,
            videoCodecs: [],
            source: .discovered
        )
        dir.apply(.found(device1))
        dir.apply(.found(device2))
        #expect(dir.devices[0].id == "aaa")
        #expect(dir.devices[1].id == "zzz")
    }

    // Test 12: Same host:port as discovered keeps both (different ids)
    @Test("manual and discovered with same host:port both kept")
    func keepsBothSameHostPort() {
        var dir = DeviceDirectory()
        let discovered = TVDevice(
            id: "device1",
            name: "TV1",
            model: nil,
            endpoint: .hostPort(host: "192.168.1.20", port: 47800),
            maxResolution: nil,
            videoCodecs: [],
            source: .discovered
        )
        let manual = TVDevice(
            id: "manual:192.168.1.20:47800",
            name: "192.168.1.20",
            model: nil,
            endpoint: .hostPort(host: "192.168.1.20", port: 47800),
            maxResolution: nil,
            videoCodecs: [],
            source: .manual
        )
        dir.apply(.found(discovered))
        dir.addManual(manual)
        #expect(dir.devices.count == 2)
    }

    // Test 13: Manual devices sorted by name (case-insensitive), independently of the discovered group.
    // Kills survivors at TVDevice.swift:209 (`== .orderedSame` in sortedManual) and :212
    // (`== .orderedAscending` in sortedManual): with only one manual device in earlier tests,
    // that branch of the sortedManual closure was never exercised.
    @Test("manual devices sorted by name within group")
    func manualDevicesSortedByNameCaseInsensitive() {
        var dir = DeviceDirectory()
        let zebra = TVDevice(
            id: "manual:zebra",
            name: "Zebra",
            model: nil,
            endpoint: .hostPort(host: "zebra.local", port: 47800),
            maxResolution: nil,
            videoCodecs: [],
            source: .manual
        )
        let apple = TVDevice(
            id: "manual:apple",
            name: "Apple",
            model: nil,
            endpoint: .hostPort(host: "apple.local", port: 47800),
            maxResolution: nil,
            videoCodecs: [],
            source: .manual
        )
        dir.addManual(zebra)
        dir.addManual(apple)
        #expect(dir.devices[0].name == "Apple")
        #expect(dir.devices[1].name == "Zebra")
    }

    // Test 14: Manual devices with the same name are tie-broken by id, independently of the
    // discovered group. Kills the survivor at TVDevice.swift:210 (`a.id < b.id` in sortedManual).
    @Test("manual devices with same name sorted by id")
    func manualDevicesTiedByNameSortedById() {
        var dir = DeviceDirectory()
        let zzz = TVDevice(
            id: "manual:zzz",
            name: "TV",
            model: nil,
            endpoint: .hostPort(host: "host1", port: 47800),
            maxResolution: nil,
            videoCodecs: [],
            source: .manual
        )
        let aaa = TVDevice(
            id: "manual:aaa",
            name: "TV",
            model: nil,
            endpoint: .hostPort(host: "host2", port: 47800),
            maxResolution: nil,
            videoCodecs: [],
            source: .manual
        )
        dir.addManual(zzz)
        dir.addManual(aaa)
        #expect(dir.devices[0].id == "manual:aaa")
        #expect(dir.devices[1].id == "manual:zzz")
    }
}
