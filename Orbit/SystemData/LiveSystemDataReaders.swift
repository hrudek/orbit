import Contacts
import CoreLocation
import CoreMotion
import MapKit
import os

/// The system frameworks behind `SystemDataReading`. Calendar and contacts reads leave the main actor.
@MainActor
final class LiveSystemDataReaders: NSObject, SystemDataReading, CLLocationManagerDelegate {
    private let eventKit = EventKitReader()
    private let contacts = CNContactStore()
    private let health: HealthAccess
    /// The app's "Allow All Health Data" request, which also starts reading the mini-apps' keys.
    var requestHealth: () async -> Void = {}
    private let motion = CMMotionActivityManager()
    private let locationManager = CLLocationManager()
    private var authorizationWaiters: [CheckedContinuation<Void, Never>] = []
    private var locationWaiters: [CheckedContinuation<CLLocation?, Never>] = []

    init(health: HealthAccess) {
        self.health = health
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func access(_ source: Permission) async -> DataAccess {
        switch source {
        case .health:
            await health.updateState()
            return switch health.state {
            case .unavailable: .unavailable
            case .notRequested: .notDetermined
            case .requested: .requested
            }
        case .calendar: return EventKitReader.calendarAccess
        case .reminders: return EventKitReader.reminderAccess
        case .location: return DataAccess(locationManager.authorizationStatus)
        case .contacts: return DataAccess(CNContactStore.authorizationStatus(for: .contacts))
        case .motion:
            guard CMMotionActivityManager.isActivityAvailable() else { return .unavailable }
            return DataAccess(CMMotionActivityManager.authorizationStatus())
        }
    }

    func request(_ source: Permission) async {
        do {
            switch source {
            case .health: await requestHealth()
            case .calendar: _ = try await eventKit.store.requestFullAccessToEvents()
            case .reminders: _ = try await eventKit.store.requestFullAccessToReminders()
            case .contacts: _ = try await contacts.requestAccess(for: .contacts)
            case .location: await requestLocationAuthorization()
            case .motion: await requestMotionAuthorization()
            }
        } catch {
            Logger.orbit.error("Asking for \(source.rawValue, privacy: .public) access failed: \(error.localizedDescription)")
        }
    }

    // MARK: Reads

    func events(in interval: DateInterval) async -> [CalendarEvent] {
        let eventKit = eventKit
        return await Task.detached { eventKit.events(in: interval) }.value
    }

    func openReminders() async -> [ReminderItem] {
        await eventKit.openReminders()
    }

    func birthdays() async -> [Birthday] {
        await Task.detached {
            let store = CNContactStore()
            let keys = [CNContactFormatter.descriptorForRequiredKeys(for: .fullName), CNContactBirthdayKey as CNKeyDescriptor]
            var birthdays: [Birthday] = []
            do {
                try store.enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { contact, _ in
                    guard let birthday = contact.birthday, let month = birthday.month, let day = birthday.day else { return }
                    let name = CNContactFormatter.string(from: contact, style: .fullName) ?? ""
                    birthdays.append(Birthday(name: name, month: month, day: day, year: birthday.year))
                }
            } catch {
                Logger.orbit.error("Reading birthdays failed: \(error.localizedDescription)")
            }
            return birthdays
        }.value
    }

    func currentLocation() async -> Place? {
        let location = await withCheckedContinuation { continuation in
            locationWaiters.append(continuation)
            if locationWaiters.count == 1 { locationManager.requestLocation() }
        }
        return location.map {
            Place(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude, locality: nil, name: nil, updatedAt: $0.timestamp)
        }
    }

    func geocode(_ place: Place) async -> Place {
        var place = place
        let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
        guard let request = MKReverseGeocodingRequest(location: location) else { return place }
        do {
            let item = try await request.mapItems.first
            place.locality = item?.addressRepresentations?.cityName
            place.name = item?.address?.shortAddress ?? item?.name
        } catch {
            Logger.orbit.error("Reverse geocoding failed: \(error.localizedDescription)")
        }
        return place
    }

    func battery() -> BatteryStatus {
        BatteryReader.current()
    }

    // MARK: Motion

    func startMotionUpdates(_ update: @escaping @MainActor (MotionActivity) -> Void) {
        guard CMMotionActivityManager.isActivityAvailable(), CMMotionActivityManager.authorizationStatus() == .authorized else { return }
        motion.startActivityUpdates(to: .main, withHandler: Self.activityHandler(update))
    }

    func stopMotionUpdates() {
        motion.stopActivityUpdates()
    }

    /// Built outside the main actor: CoreMotion calls it on the queue it was given.
    private nonisolated static func activityHandler(_ update: @escaping @MainActor (MotionActivity) -> Void) -> CMMotionActivityHandler {
        { activity in
            guard let activity else { return }
            let kind = MotionActivity(stationary: activity.stationary, walking: activity.walking, running: activity.running,
                                      cycling: activity.cycling, automotive: activity.automotive)
            Task { @MainActor in update(kind) }
        }
    }

    /// Core Motion has no request call: the first query shows the dialog.
    private func requestMotionAuthorization() async {
        guard CMMotionActivityManager.isActivityAvailable() else { return }
        let now = Date.now
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            motion.queryActivityStarting(from: now.addingTimeInterval(-60), to: now, to: .main) { _, _ in
                continuation.resume()
            }
        }
    }

    // MARK: Location

    private func requestLocationAuthorization() async {
        guard locationManager.authorizationStatus == .notDetermined else { return }
        await withCheckedContinuation { continuation in
            authorizationWaiters.append(continuation)
            if authorizationWaiters.count == 1 { locationManager.requestWhenInUseAuthorization() }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated {
            guard status != .notDetermined else { return }
            let waiters = authorizationWaiters
            authorizationWaiters = []
            waiters.forEach { $0.resume() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let latest = locations.last
        MainActor.assumeIsolated { finishLocation(latest) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        MainActor.assumeIsolated { finishLocation(nil) }
    }

    private func finishLocation(_ location: CLLocation?) {
        let waiters = locationWaiters
        locationWaiters = []
        waiters.forEach { $0.resume(returning: location) }
    }
}

extension DataAccess {
    init(_ status: CLAuthorizationStatus) {
        switch status {
        case .authorizedWhenInUse, .authorizedAlways: self = .granted
        case .notDetermined: self = .notDetermined
        case .restricted: self = .restricted
        default: self = .denied
        }
    }

    init(_ status: CNAuthorizationStatus) {
        switch status {
        case .authorized: self = .granted
        case .limited: self = .limited
        case .notDetermined: self = .notDetermined
        case .restricted: self = .restricted
        default: self = .denied
        }
    }

    init(_ status: CMAuthorizationStatus) {
        switch status {
        case .authorized: self = .granted
        case .notDetermined: self = .notDetermined
        case .restricted: self = .restricted
        default: self = .denied
        }
    }
}
