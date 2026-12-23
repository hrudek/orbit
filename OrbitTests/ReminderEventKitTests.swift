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
}
#endif
