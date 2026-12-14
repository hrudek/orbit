#if canImport(EventKit)
import Contacts
import CoreLocation
import CoreMotion
import EventKit
import Testing

struct PermissionMappingTests {
    @Test func eventKit() {
        #expect(DataAccess(EKAuthorizationStatus.fullAccess) == .granted)
        #expect(DataAccess(EKAuthorizationStatus.writeOnly) == .writeOnly)
        #expect(DataAccess(EKAuthorizationStatus.notDetermined) == .notDetermined)
        #expect(DataAccess(EKAuthorizationStatus.restricted) == .restricted)
        #expect(DataAccess(EKAuthorizationStatus.denied) == .denied)
    }

    @Test func location() {
        #expect(DataAccess(CLAuthorizationStatus.authorizedWhenInUse) == .granted)
        #expect(DataAccess(CLAuthorizationStatus.authorizedAlways) == .granted)
        #expect(DataAccess(CLAuthorizationStatus.notDetermined) == .notDetermined)
        #expect(DataAccess(CLAuthorizationStatus.denied) == .denied)
    }

    @Test func contactsAndMotion() {
        #expect(DataAccess(CNAuthorizationStatus.authorized) == .granted)
        #expect(DataAccess(CNAuthorizationStatus.limited) == .limited)
        #expect(DataAccess(CNAuthorizationStatus.denied) == .denied)
        #expect(DataAccess(CMAuthorizationStatus.authorized) == .granted)
        #expect(DataAccess(CMAuthorizationStatus.restricted) == .restricted)
    }

    @Test func calendarColorsAsHex() {
        #expect(EventKitReader.hex(CGColor(srgbRed: 1, green: 0.176, blue: 0.333, alpha: 1)) == "#FF2D55")
    }
}
#endif
