// Generated from docs/actions.json by scripts/generate-bindings.mjs. Do not edit.

public enum ActionCategory: String, CaseIterable, Codable, Sendable {
    case health, calendar, reminders, contacts, notifications, shortcuts, local
}

extension ActionCatalog {
    public static let actionsPerComponent = 5
    public static let perMiniAppPerMinute = 30
    public static let perActionPerMinute = 12
    public static let textLength = 500
    public static let listLength = 100
    /// Schemes `system.openURL` opens; the schema requires a literal link to match `^(https|http|mailto|tel|sms|maps|orbit|calshow|weather|x-apple-reminderkit):`.
    public static let urlSchemes: Set<String> = ["https", "http", "mailto", "tel", "sms", "maps", "orbit", "calshow", "weather", "x-apple-reminderkit"]

    public static let categories: [ActionCategoryInfo] = [
        ActionCategoryInfo(category: .health, title: "Health", symbol: "heart.fill", needsGrant: true, permission: "Health: write access, asked per data type the first time an action saves it."),
        ActionCategoryInfo(category: .calendar, title: "Calendar", symbol: "calendar", needsGrant: true, permission: "Calendar: full access (EventKit)."),
        ActionCategoryInfo(category: .reminders, title: "Reminders", symbol: "checklist", needsGrant: true, permission: "Reminders: full access (EventKit)."),
        ActionCategoryInfo(category: .contacts, title: "Contacts", symbol: "person.crop.circle.badge.plus", needsGrant: true, permission: "Contacts access."),
        ActionCategoryInfo(category: .notifications, title: "Notifications", symbol: "bell.badge", needsGrant: true, permission: "Notifications (alerts and sounds)."),
        ActionCategoryInfo(category: .shortcuts, title: "Shortcuts and links", symbol: "arrow.up.forward.app", needsGrant: true, permission: "None from iOS; Orbit asks before an app opens other apps."),
        ActionCategoryInfo(category: .local, title: "This app", symbol: "square.stack.3d.up", needsGrant: false, permission: "None: the app's own state, haptics and the clipboard."),
    ]

    public static let actions: [ActionSpec] = [
        ActionSpec(id: "health.logWater", category: .health, title: "Log water", grantText: "log water to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "milliliters", type: .number, required: true, min: 1, max: 5000),
                   ],
                   health: HealthQuantityWrite(typeID: "dietaryWater", identifier: "HKQuantityTypeIdentifierDietaryWater", param: "milliliters", unit: "mL", scale: 1)),
        ActionSpec(id: "health.logCaffeine", category: .health, title: "Log caffeine", grantText: "log caffeine to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "milligrams", type: .number, required: true, min: 1, max: 1000),
                   ],
                   health: HealthQuantityWrite(typeID: "dietaryCaffeine", identifier: "HKQuantityTypeIdentifierDietaryCaffeine", param: "milligrams", unit: "mg", scale: 1)),
        ActionSpec(id: "health.logEnergy", category: .health, title: "Log food energy", grantText: "log food energy to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "kilocalories", type: .number, required: true, min: 1, max: 10000),
                   ],
                   health: HealthQuantityWrite(typeID: "dietaryEnergyConsumed", identifier: "HKQuantityTypeIdentifierDietaryEnergyConsumed", param: "kilocalories", unit: "kcal", scale: 1)),
        ActionSpec(id: "health.logProtein", category: .health, title: "Log protein", grantText: "log protein to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "grams", type: .number, required: true, min: 0.1, max: 500),
                   ],
                   health: HealthQuantityWrite(typeID: "dietaryProtein", identifier: "HKQuantityTypeIdentifierDietaryProtein", param: "grams", unit: "g", scale: 1)),
        ActionSpec(id: "health.logCarbohydrates", category: .health, title: "Log carbohydrates", grantText: "log carbohydrates to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "grams", type: .number, required: true, min: 0.1, max: 1000),
                   ],
                   health: HealthQuantityWrite(typeID: "dietaryCarbohydrates", identifier: "HKQuantityTypeIdentifierDietaryCarbohydrates", param: "grams", unit: "g", scale: 1)),
        ActionSpec(id: "health.logFat", category: .health, title: "Log fat", grantText: "log fat to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "grams", type: .number, required: true, min: 0.1, max: 500),
                   ],
                   health: HealthQuantityWrite(typeID: "dietaryFatTotal", identifier: "HKQuantityTypeIdentifierDietaryFatTotal", param: "grams", unit: "g", scale: 1)),
        ActionSpec(id: "health.logWeight", category: .health, title: "Log weight", grantText: "log your weight to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "kilograms", type: .number, required: true, min: 20, max: 400),
                   ],
                   health: HealthQuantityWrite(typeID: "bodyMass", identifier: "HKQuantityTypeIdentifierBodyMass", param: "kilograms", unit: "kg", scale: 1)),
        ActionSpec(id: "health.logBodyMassIndex", category: .health, title: "Log BMI", grantText: "log your body mass index to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "value", type: .number, required: true, min: 10, max: 80),
                   ],
                   health: HealthQuantityWrite(typeID: "bodyMassIndex", identifier: "HKQuantityTypeIdentifierBodyMassIndex", param: "value", unit: "count", scale: 1)),
        ActionSpec(id: "health.logBodyFat", category: .health, title: "Log body fat", grantText: "log your body fat to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "percent", type: .number, required: true, min: 2, max: 75),
                   ],
                   health: HealthQuantityWrite(typeID: "bodyFatPercentage", identifier: "HKQuantityTypeIdentifierBodyFatPercentage", param: "percent", unit: "%", scale: 0.01)),
        ActionSpec(id: "health.logHeight", category: .health, title: "Log height", grantText: "log your height to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "centimeters", type: .number, required: true, min: 40, max: 250),
                   ],
                   health: HealthQuantityWrite(typeID: "height", identifier: "HKQuantityTypeIdentifierHeight", param: "centimeters", unit: "cm", scale: 1)),
        ActionSpec(id: "health.logHeartRate", category: .health, title: "Log heart rate", grantText: "log a heart rate to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "bpm", type: .number, required: true, min: 25, max: 250),
                   ],
                   health: HealthQuantityWrite(typeID: "heartRate", identifier: "HKQuantityTypeIdentifierHeartRate", param: "bpm", unit: "count/min", scale: 1)),
        ActionSpec(id: "health.logBloodGlucose", category: .health, title: "Log blood glucose", grantText: "log blood glucose to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "mgPerDeciliter", type: .number, required: true, min: 20, max: 600),
                   ],
                   health: HealthQuantityWrite(typeID: "bloodGlucose", identifier: "HKQuantityTypeIdentifierBloodGlucose", param: "mgPerDeciliter", unit: "mg/dL", scale: 1)),
        ActionSpec(id: "health.logBloodPressure", category: .health, title: "Log blood pressure", grantText: "log blood pressure to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "systolic", type: .number, required: true, min: 60, max: 250),
                       ActionParamSpec(name: "diastolic", type: .number, required: true, min: 30, max: 150),
                   ]),
        ActionSpec(id: "health.logMindfulMinutes", category: .health, title: "Log mindful minutes", grantText: "log mindful minutes to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "minutes", type: .number, required: true, min: 1, max: 180),
                   ]),
        ActionSpec(id: "health.logMood", category: .health, title: "Log mood", grantText: "log your mood (State of Mind) to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "valence", type: .number, required: true, min: -1, max: 1),
                       ActionParamSpec(name: "kind", type: .choice, values: ["momentaryEmotion", "dailyMood"], defaultValue: .text("momentaryEmotion")),
                       ActionParamSpec(name: "label", type: .choice, values: ["amazed", "amused", "angry", "annoyed", "anxious", "ashamed", "brave", "calm", "confident", "content", "disappointed", "discouraged", "disgusted", "drained", "embarrassed", "excited", "frustrated", "grateful", "guilty", "happy", "hopeful", "hopeless", "indifferent", "irritated", "jealous", "joyful", "lonely", "overwhelmed", "passionate", "peaceful", "proud", "relieved", "sad", "satisfied", "scared", "stressed", "surprised", "worried"]),
                   ]),
        ActionSpec(id: "health.logSleep", category: .health, title: "Log sleep", grantText: "log sleep to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "hours", type: .number, required: true, min: 0.25, max: 16),
                       ActionParamSpec(name: "endedHoursAgo", type: .number, min: 0, max: 24, defaultValue: .number(0)),
                   ]),
        ActionSpec(id: "health.logWorkout", category: .health, title: "Log workout", grantText: "log workouts to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "activity", type: .choice, required: true, values: ["walking", "running", "cycling", "swimming", "hiking", "yoga", "pilates", "dance", "functionalStrengthTraining", "traditionalStrengthTraining", "highIntensityIntervalTraining", "rowing", "elliptical", "stairClimbing", "mindAndBody", "other"]),
                       ActionParamSpec(name: "minutes", type: .number, required: true, min: 1, max: 600),
                       ActionParamSpec(name: "kilocalories", type: .number, min: 1, max: 5000),
                   ]),
        ActionSpec(id: "health.logMenstrualFlow", category: .health, title: "Log menstrual flow", grantText: "log menstrual flow to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "flow", type: .choice, required: true, values: ["unspecified", "light", "medium", "heavy", "none"]),
                       ActionParamSpec(name: "cycleStart", type: .bool, defaultValue: .bool(false)),
                   ]),
        ActionSpec(id: "health.logSymptom", category: .health, title: "Log symptom", grantText: "log symptoms to Health", destructive: false,
                   params: [
                       ActionParamSpec(name: "symptom", type: .choice, required: true, values: ["abdominalCramps", "acne", "bladderIncontinence", "bloating", "breastPain", "chestTightnessOrPain", "chills", "constipation", "coughing", "diarrhea", "dizziness", "drySkin", "fainting", "fatigue", "fever", "generalizedBodyAche", "hairLoss", "headache", "heartburn", "hotFlashes", "lossOfSmell", "lossOfTaste", "lowerBackPain", "memoryLapse", "nausea", "nightSweats", "pelvicPain", "rapidPoundingOrFlutteringHeartbeat", "runnyNose", "shortnessOfBreath", "sinusCongestion", "skippedHeartbeat", "soreThroat", "vaginalDryness", "vomiting", "wheezing"]),
                       ActionParamSpec(name: "severity", type: .choice, values: ["unspecified", "notPresent", "mild", "moderate", "severe"], defaultValue: .text("unspecified")),
                   ]),
        ActionSpec(id: "health.undoLast", category: .health, title: "Undo last Health entry", grantText: "delete the last Health entry it saved", destructive: true,
                   params: []),
        ActionSpec(id: "calendar.createEvent", category: .calendar, title: "Add event", grantText: "add events to your calendar", destructive: false,
                   params: [
                       ActionParamSpec(name: "title", type: .text, required: true, maxLength: 200),
                       ActionParamSpec(name: "startsInMinutes", type: .number, min: 0, max: 525600, defaultValue: .number(0)),
                       ActionParamSpec(name: "durationMinutes", type: .number, min: 1, max: 10080, defaultValue: .number(60)),
                       ActionParamSpec(name: "allDay", type: .bool, defaultValue: .bool(false)),
                       ActionParamSpec(name: "notes", type: .text, maxLength: 500),
                   ]),
        ActionSpec(id: "calendar.updateLastEvent", category: .calendar, title: "Change last event", grantText: "change events it added", destructive: false,
                   params: [
                       ActionParamSpec(name: "title", type: .text, maxLength: 200),
                       ActionParamSpec(name: "startsInMinutes", type: .number, min: 0, max: 525600),
                       ActionParamSpec(name: "durationMinutes", type: .number, min: 1, max: 10080),
                   ]),
        ActionSpec(id: "calendar.deleteLastEvent", category: .calendar, title: "Delete last event", grantText: "delete events it added", destructive: true,
                   params: []),
        ActionSpec(id: "reminders.create", category: .reminders, title: "Add reminder", grantText: "add reminders", destructive: false,
                   params: [
                       ActionParamSpec(name: "title", type: .text, required: true, maxLength: 200),
                       ActionParamSpec(name: "list", type: .text, maxLength: 100),
                       ActionParamSpec(name: "dueInMinutes", type: .number, min: 0, max: 525600),
                       ActionParamSpec(name: "notes", type: .text, maxLength: 500),
                   ]),
        ActionSpec(id: "reminders.setCompleted", category: .reminders, title: "Complete reminder", grantText: "complete reminders", destructive: false,
                   params: [
                       ActionParamSpec(name: "title", type: .text, required: true, maxLength: 200),
                       ActionParamSpec(name: "list", type: .text, maxLength: 100),
                       ActionParamSpec(name: "completed", type: .bool, defaultValue: .bool(true)),
                   ]),
        ActionSpec(id: "reminders.completeAll", category: .reminders, title: "Complete all in list", grantText: "complete every reminder in a list", destructive: true,
                   params: [
                       ActionParamSpec(name: "list", type: .text, required: true, maxLength: 100),
                   ]),
        ActionSpec(id: "reminders.deleteLast", category: .reminders, title: "Delete last reminder", grantText: "delete reminders it added", destructive: true,
                   params: []),
        ActionSpec(id: "contacts.create", category: .contacts, title: "Add contact", grantText: "add contacts", destructive: false,
                   params: [
                       ActionParamSpec(name: "givenName", type: .text, required: true, maxLength: 100),
                       ActionParamSpec(name: "familyName", type: .text, maxLength: 100),
                       ActionParamSpec(name: "phone", type: .text, maxLength: 40),
                       ActionParamSpec(name: "email", type: .text, maxLength: 200),
                   ]),
        ActionSpec(id: "notifications.schedule", category: .notifications, title: "Schedule notification", grantText: "send you notifications", destructive: false,
                   params: [
                       ActionParamSpec(name: "name", type: .text, required: true, maxLength: 40),
                       ActionParamSpec(name: "title", type: .text, required: true, maxLength: 100),
                       ActionParamSpec(name: "body", type: .text, maxLength: 300),
                       ActionParamSpec(name: "inMinutes", type: .number, required: true, min: 1, max: 10080),
                   ]),
        ActionSpec(id: "notifications.cancel", category: .notifications, title: "Cancel notification", grantText: "cancel its notifications", destructive: false,
                   params: [
                       ActionParamSpec(name: "name", type: .text, required: true, maxLength: 40),
                   ]),
        ActionSpec(id: "system.openURL", category: .shortcuts, title: "Open link", grantText: "open links and other apps", destructive: false,
                   params: [
                       ActionParamSpec(name: "url", type: .text, required: true, maxLength: 2000, isURL: true),
                   ]),
        ActionSpec(id: "system.runShortcut", category: .shortcuts, title: "Run shortcut", grantText: "run Shortcuts", destructive: false,
                   params: [
                       ActionParamSpec(name: "name", type: .text, required: true, maxLength: 100),
                       ActionParamSpec(name: "input", type: .text, maxLength: 500),
                   ]),
        ActionSpec(id: "system.haptic", category: .local, title: "Haptic", grantText: "play haptics", destructive: false,
                   params: [
                       ActionParamSpec(name: "style", type: .choice, values: ["success", "warning", "error", "light", "medium", "heavy", "selection"], defaultValue: .text("success")),
                   ]),
        ActionSpec(id: "system.copy", category: .local, title: "Copy", grantText: "copy text", destructive: false,
                   params: [
                       ActionParamSpec(name: "text", type: .text, required: true, maxLength: 2000),
                   ]),
        ActionSpec(id: "state.increment", category: .local, title: "Count up or down", grantText: "change its own counters", destructive: false,
                   params: [
                       ActionParamSpec(name: "state", type: .state, required: true, stateKinds: [.number]),
                       ActionParamSpec(name: "by", type: .number, min: -100000, max: 100000, defaultValue: .number(1)),
                   ]),
        ActionSpec(id: "state.setNumber", category: .local, title: "Set number", grantText: "change its own numbers", destructive: false,
                   params: [
                       ActionParamSpec(name: "state", type: .state, required: true, stateKinds: [.number]),
                       ActionParamSpec(name: "value", type: .number, required: true, min: -1000000, max: 1000000),
                   ]),
        ActionSpec(id: "state.setText", category: .local, title: "Set text", grantText: "change its own notes", destructive: false,
                   params: [
                       ActionParamSpec(name: "state", type: .state, required: true, stateKinds: [.text]),
                       ActionParamSpec(name: "text", type: .text, required: true, maxLength: 500),
                   ]),
        ActionSpec(id: "state.toggle", category: .local, title: "Toggle", grantText: "change its own switches", destructive: false,
                   params: [
                       ActionParamSpec(name: "state", type: .state, required: true, stateKinds: [.flag]),
                   ]),
        ActionSpec(id: "state.append", category: .local, title: "Add to list", grantText: "change its own lists", destructive: false,
                   params: [
                       ActionParamSpec(name: "state", type: .state, required: true, stateKinds: [.list]),
                       ActionParamSpec(name: "text", type: .text, required: true, maxLength: 500),
                   ]),
        ActionSpec(id: "state.removeLast", category: .local, title: "Remove last item", grantText: "change its own lists", destructive: false,
                   params: [
                       ActionParamSpec(name: "state", type: .state, required: true, stateKinds: [.list]),
                   ]),
        ActionSpec(id: "state.reset", category: .local, title: "Reset", grantText: "reset its own state", destructive: true,
                   params: [
                       ActionParamSpec(name: "state", type: .state, required: true, stateKinds: [.number, .text, .flag, .list]),
                   ]),
    ]

    public static let unsupported: [UnsupportedAction] = [
        UnsupportedAction(id: "health.logMedicationDose", title: "Log a medication dose", reason: "iOS 26 opened medications to apps read-only: HKUserAnnotatedMedication and HKMedicationDoseEvent can be read with per-object authorization, but the SDK has no way for third-party apps to create dose events (no public initializer, not in the share types). Unclear for iOS 27 betas; recheck when the SDK documents writing."),
        UnsupportedAction(id: "health.deleteOthers", title: "Delete other apps' Health data", reason: "HealthKit only lets an app delete samples it saved itself; Orbit additionally limits deleting to samples saved by the Orbit app that asks (health.undoLast)."),
        UnsupportedAction(id: "health.clinical", title: "Write health records, ECGs, audiograms, cycle tracking predictions or Activity ring goals", reason: "Clinical records and ECGs are read-only; audiograms and other device-measured types are out of scope for manual entry; Activity goals belong to the Fitness app."),
        UnsupportedAction(id: "location.set", title: "Change the location", reason: "Core Location reports where the device is; no API lets an app set it."),
        UnsupportedAction(id: "motion.write", title: "Write motion and fitness data", reason: "Core Motion is read-only (activity and pedometer history come from the motion coprocessor). Steps can only be added through Health."),
        UnsupportedAction(id: "battery.write", title: "Change battery or charging settings", reason: "UIDevice battery state is read-only; Low Power Mode and charging limits are Settings-only."),
        UnsupportedAction(id: "weather.write", title: "Change weather data", reason: "Weather is fetched from Open-Meteo; there is nothing to write."),
        UnsupportedAction(id: "apps.data", title: "Change other apps' data or settings (Focus, Screen Time, Wi-Fi, alarms)", reason: "iOS sandboxes apps. Run a Shortcut by name (system.runShortcut) for what Shortcuts can do; Focus and alarms need App Intents the owner sets up there."),
    ]
}
