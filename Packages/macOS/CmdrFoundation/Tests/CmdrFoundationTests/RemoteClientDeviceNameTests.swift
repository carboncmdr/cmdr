import CmdrFoundation
import Testing

struct RemoteClientDeviceNameTests {
    @Test(arguments: [
        ("MacBook.local", "cmdr-MacBook"),
        ("Austin's MacBook.local", "cmdr-Austin-s-MacBook"),
        ("build-box.example.com", "cmdr-build-box"),
        ("", "cmdr-mac"),
        (String(repeating: "x", count: 100), "cmdr-" + String(repeating: "x", count: 40))
    ])
    func keepsTheExistingRemoteLabelFormat(hostName: String, expected: String) {
        #expect(RemoteClientDeviceName(hostName: hostName).value == expected)
    }
}
