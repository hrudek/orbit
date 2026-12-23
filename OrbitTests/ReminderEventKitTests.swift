#if os(iOS)
import EventKit
import Testing

/// Apple-only: needs EventKit (project.yml's OrbitTests target).
struct ReminderEventKitTests {
    @Test func onlyTheDefaultListsRemindersAreInTheDefaultList() {
        let store = EKEventStore()
        func reminder() -> EKReminder {
            let list = EKCalendar(for: .reminder, eventStore: store)
            list.title = "Erinnerungen"
            let reminder = EKReminder(eventStore: store)
            reminder.title = "Milch"
            reminder.calendar = list
            return reminder
        }
        let (mine, shared) = (reminder(), reminder())
        let defaultList = mine.calendar.calendarIdentifier
        #expect(EventKitReader.item(mine, defaultList: defaultList).inDefaultList)
        #expect(!EventKitReader.item(shared, defaultList: defaultList).inDefaultList)
        #expect(!EventKitReader.item(mine, defaultList: nil).inDefaultList)
        #expect(EventKitReader.item(mine, defaultList: nil).id == mine.calendarItemIdentifier)
    }

    @Test func thePlaceIsTheLocationAlarmsElseTheRemindersOwn() {
        func location(alarms: [String?], own: String? = nil) -> String? {
            let reminder = EKReminder(eventStore: EKEventStore())
            reminder.location = own
            reminder.addAlarm(EKAlarm(relativeOffset: -600))
            for title in alarms {
                let alarm = EKAlarm()
                let place = EKStructuredLocation()
                place.title = title
                alarm.structuredLocation = place
                alarm.proximity = .enter
                reminder.addAlarm(alarm)
            }
            return EventKitReader.item(reminder, defaultList: nil).location
        }
        #expect(location(alarms: ["Rewe\nHauptstraße 5"], own: "Zuhause") == "Rewe")
        #expect(location(alarms: [" ", "Rewe"]) == "Rewe")
        #expect(location(alarms: [], own: " Zuhause ") == "Zuhause")
        #expect(location(alarms: [nil], own: "Zuhause") == "Zuhause")
        #expect(location(alarms: [" "], own: "\n") == nil)
        #expect(location(alarms: []) == nil)
    }
}
#endif
