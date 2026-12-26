// Generated from docs/miniapp.schema.json by scripts/sync-schema.mjs. Do not edit.
export const manifestSchema = {
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "https://github.com/hrudek/orbit/docs/miniapp.schema.json",
  "title": "Orbit app manifest",
  "description": "formatVersion 1 and 2, revision 2.10. See docs/miniapp-format.md.",
  "type": "object",
  "additionalProperties": false,
  "required": [
    "formatVersion",
    "id",
    "name",
    "symbol",
    "tint",
    "version",
    "dataBindings",
    "widgets"
  ],
  "if": {
    "required": [
      "formatVersion"
    ],
    "properties": {
      "formatVersion": {
        "const": 2
      }
    }
  },
  "then": {
    "dependentRequired": {
      "layout": [
        "web"
      ]
    },
    "if": {
      "not": {
        "required": [
          "web"
        ]
      }
    },
    "then": {
      "properties": {
        "widgets": {
          "minProperties": 1
        }
      }
    }
  },
  "else": {
    "required": [
      "layout"
    ],
    "not": {
      "required": [
        "web"
      ]
    }
  },
  "properties": {
    "formatVersion": {
      "description": "1: declarative layout. 2: web app (web, layout optional), or widget-only without web and layout (at least one widget).",
      "enum": [
        1,
        2
      ]
    },
    "id": {
      "type": "string",
      "pattern": "^[a-z0-9][a-z0-9-]{0,63}$"
    },
    "name": {
      "type": "string",
      "minLength": 1
    },
    "symbol": {
      "$ref": "#/$defs/symbolName"
    },
    "tint": {
      "$ref": "#/$defs/color"
    },
    "version": {
      "type": "integer",
      "minimum": 1
    },
    "summary": {
      "type": "string"
    },
    "dataBindings": {
      "type": "array",
      "uniqueItems": true,
      "items": {
        "$ref": "#/$defs/dataKey"
      }
    },
    "state": {
      "description": "Values the app keeps on this device: counters, switches, notes and lists. Read as state.<name>.",
      "type": "object",
      "maxProperties": 20,
      "propertyNames": {
        "$ref": "#/$defs/stateName"
      },
      "additionalProperties": {
        "$ref": "#/$defs/stateSpec"
      }
    },
    "queries": {
      "description": "Revision 2.5: lists computed on the device, by name. Read as query.<name>.count, query.<name>.total and query.<name>.<n>.<field>, or item(\"<name>\", n, \"<field>\") in an expression. See Queries in docs/miniapp-format.md.",
      "type": "object",
      "maxProperties": 10,
      "propertyNames": {
        "$ref": "#/$defs/stateName"
      },
      "additionalProperties": {
        "$ref": "#/$defs/query"
      }
    },
    "layout": {
      "$ref": "#/$defs/node"
    },
    "web": {
      "$ref": "#/$defs/web"
    },
    "widgets": {
      "type": "object",
      "additionalProperties": false,
      "properties": {
        "systemSmall": {
          "$ref": "#/$defs/node"
        },
        "systemMedium": {
          "$ref": "#/$defs/node"
        },
        "systemLarge": {
          "$ref": "#/$defs/node"
        },
        "systemExtraLargePortrait": {
          "$ref": "#/$defs/node",
          "description": "Extra large portrait widget (iOS 27): a whole Home Screen page, 4 × 6 cells. Falls back to systemLarge."
        },
        "accessoryCircular": {
          "$ref": "#/$defs/node"
        },
        "accessoryRectangular": {
          "$ref": "#/$defs/node"
        },
        "accessoryInline": {
          "$ref": "#/$defs/node"
        },
        "background": {
          "$ref": "#/$defs/fill",
          "description": "Background of the Home Screen families (revision 2.2); lock screen families keep the system's."
        },
        "tapToggle": {
          "$ref": "#/$defs/stateName",
          "description": "Revision 2.9: the name of a flag in state. A tap that refreshes a Home Screen widget flips it first, so the widget can switch between two views with \"when\": \"=state.<name> == 1\". See Links in docs/miniapp-format.md."
        }
      }
    }
  },
  "$defs": {
    "web": {
      "description": "formatVersion 2: the full-screen app as one HTML document that talks to Orbit through window.orbit. Self-contained; https CDN libraries only when they clearly help.",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "bridgeVersion",
        "html"
      ],
      "properties": {
        "bridgeVersion": {
          "const": 1
        },
        "html": {
          "description": "At most 262144 UTF-8 bytes (aim for 64 KB); maxLength counts characters, validators also check bytes. Inline CSS and JS, plus https CDN libraries when they clearly help.",
          "type": "string",
          "minLength": 1,
          "maxLength": 262144
        },
        "actions": {
          "description": "Reserved: bridge version 1 cannot run actions, so leave it out.",
          "type": "array",
          "uniqueItems": true,
          "items": {
            "type": "string",
            "pattern": "^(health|calendar|reminders)\\.[A-Za-z]+$"
          }
        },
        "baseStyle": {
          "type": "boolean",
          "description": "false: no Orbit baseline stylesheet."
        }
      }
    },
    "dataKey": {
      "description": "A data key; see the Data keys section of docs/miniapp-format.md.",
      "anyOf": [
        {
          "enum": [
            "date.now",
            "health.steps.today",
            "health.steps.goal",
            "health.steps.progress",
            "health.steps.updated",
            "health.sleep.asleep",
            "health.sleep.inBed",
            "health.sleep.bedtime",
            "health.sleep.wakeTime",
            "health.sleep.core",
            "health.sleep.deep",
            "health.sleep.rem",
            "health.sleep.awake",
            "health.sleep.asleepAvg7d",
            "health.workout.last.type",
            "health.workout.last.start",
            "health.workout.last.end",
            "health.workout.last.duration",
            "health.workout.last.activeEnergy",
            "health.workout.last.distance",
            "health.workout.today.count",
            "health.workout.today.duration",
            "health.workout.week.count",
            "health.workout.week.duration",
            "health.workout.week.activeEnergy",
            "health.activity.move",
            "health.activity.moveGoal",
            "health.activity.moveTime",
            "health.activity.moveTimeGoal",
            "health.activity.moveProgress",
            "health.activity.exercise",
            "health.activity.exerciseGoal",
            "health.activity.stand",
            "health.activity.standGoal",
            "health.characteristic.dateOfBirth",
            "health.characteristic.age",
            "health.characteristic.biologicalSex",
            "health.characteristic.bloodType",
            "health.characteristic.fitzpatrickSkinType",
            "health.characteristic.wheelchairUse",
            "health.characteristic.activityMoveMode",
            "health.stateOfMind.latest.valence",
            "health.stateOfMind.latest.feeling",
            "health.stateOfMind.latest.kind",
            "health.stateOfMind.latest.labels",
            "health.stateOfMind.latest.associations",
            "health.stateOfMind.latest.date",
            "health.stateOfMind.count7d",
            "health.stateOfMind.valenceAvg7d",
            "health.gad7.score",
            "health.gad7.risk",
            "health.gad7.date",
            "health.phq9.score",
            "health.phq9.risk",
            "health.phq9.date",
            "health.ecg.latest.classification",
            "health.ecg.latest.averageHeartRate",
            "health.ecg.latest.symptoms",
            "health.ecg.latest.date",
            "health.ecg.count7d",
            "health.audiogram.latestDate",
            "health.heartbeatSeries.latestDate",
            "health.medications.active.count",
            "health.medications.active.names",
            "health.medications.today.scheduled",
            "health.medications.today.taken",
            "health.medications.today.skipped",
            "health.medications.today.missed",
            "health.medications.lastTaken.name",
            "health.medications.lastTaken.date",
            "health.visionPrescription.latest.type",
            "health.visionPrescription.latest.issued",
            "health.visionPrescription.latest.expires",
            "calendar.next.title",
            "calendar.next.start",
            "calendar.next.end",
            "calendar.next.location",
            "calendar.next.calendar",
            "calendar.next.color",
            "calendar.next2.title",
            "calendar.next2.start",
            "calendar.next2.end",
            "calendar.next2.location",
            "calendar.next2.calendar",
            "calendar.next2.color",
            "calendar.next3.title",
            "calendar.next3.start",
            "calendar.next3.end",
            "calendar.next3.location",
            "calendar.next3.calendar",
            "calendar.next3.color",
            "calendar.today.count",
            "calendar.today.remaining",
            "calendar.tomorrow.count",
            "calendar.freeUntil",
            "calendar.busyUntil",
            "calendar.upcoming1.title",
            "calendar.upcoming1.start",
            "calendar.upcoming1.end",
            "calendar.upcoming1.allDay",
            "calendar.upcoming1.days",
            "calendar.upcoming1.location",
            "calendar.upcoming1.calendar",
            "calendar.upcoming1.color",
            "calendar.upcoming2.title",
            "calendar.upcoming2.start",
            "calendar.upcoming2.end",
            "calendar.upcoming2.allDay",
            "calendar.upcoming2.days",
            "calendar.upcoming2.location",
            "calendar.upcoming2.calendar",
            "calendar.upcoming2.color",
            "calendar.upcoming3.title",
            "calendar.upcoming3.start",
            "calendar.upcoming3.end",
            "calendar.upcoming3.allDay",
            "calendar.upcoming3.days",
            "calendar.upcoming3.location",
            "calendar.upcoming3.calendar",
            "calendar.upcoming3.color",
            "calendar.upcoming4.title",
            "calendar.upcoming4.start",
            "calendar.upcoming4.end",
            "calendar.upcoming4.allDay",
            "calendar.upcoming4.days",
            "calendar.upcoming4.location",
            "calendar.upcoming4.calendar",
            "calendar.upcoming4.color",
            "calendar.upcoming5.title",
            "calendar.upcoming5.start",
            "calendar.upcoming5.end",
            "calendar.upcoming5.allDay",
            "calendar.upcoming5.days",
            "calendar.upcoming5.location",
            "calendar.upcoming5.calendar",
            "calendar.upcoming5.color",
            "calendar.upcoming6.title",
            "calendar.upcoming6.start",
            "calendar.upcoming6.end",
            "calendar.upcoming6.allDay",
            "calendar.upcoming6.days",
            "calendar.upcoming6.location",
            "calendar.upcoming6.calendar",
            "calendar.upcoming6.color",
            "calendar.upcoming7.title",
            "calendar.upcoming7.start",
            "calendar.upcoming7.end",
            "calendar.upcoming7.allDay",
            "calendar.upcoming7.days",
            "calendar.upcoming7.location",
            "calendar.upcoming7.calendar",
            "calendar.upcoming7.color",
            "calendar.upcoming8.title",
            "calendar.upcoming8.start",
            "calendar.upcoming8.end",
            "calendar.upcoming8.allDay",
            "calendar.upcoming8.days",
            "calendar.upcoming8.location",
            "calendar.upcoming8.calendar",
            "calendar.upcoming8.color",
            "calendar.upcoming.count",
            "shift.next.kind",
            "shift.next.title",
            "shift.next.start",
            "shift.next.end",
            "shift.next.days",
            "shift.next.calendar",
            "shift.next2.kind",
            "shift.next2.title",
            "shift.next2.start",
            "shift.next2.end",
            "shift.next2.days",
            "shift.next2.calendar",
            "shift.next3.kind",
            "shift.next3.title",
            "shift.next3.start",
            "shift.next3.end",
            "shift.next3.days",
            "shift.next3.calendar",
            "shift.day1.kind",
            "shift.day2.kind",
            "shift.day3.kind",
            "shift.day4.kind",
            "shift.day5.kind",
            "shift.day6.kind",
            "shift.day7.kind",
            "shift.count7d",
            "reminders.open.count",
            "reminders.today.count",
            "reminders.overdue.count",
            "reminders.next.title",
            "reminders.next.due",
            "reminders.next.list",
            "reminders.next2.title",
            "reminders.next2.due",
            "reminders.next2.list",
            "reminders.next3.title",
            "reminders.next3.due",
            "reminders.next3.list",
            "contacts.birthdays.count",
            "contacts.birthdays.next.name",
            "contacts.birthdays.next.date",
            "contacts.birthdays.next.days",
            "contacts.birthdays.next.age",
            "contacts.birthdays.next2.name",
            "contacts.birthdays.next2.date",
            "contacts.birthdays.next2.days",
            "contacts.birthdays.next2.age",
            "contacts.birthdays.next3.name",
            "contacts.birthdays.next3.date",
            "contacts.birthdays.next3.days",
            "contacts.birthdays.next3.age",
            "location.place",
            "location.name",
            "location.latitude",
            "location.longitude",
            "location.updated",
            "weather.temperature",
            "weather.condition",
            "weather.symbol",
            "weather.icon",
            "weather.code",
            "weather.high",
            "weather.low",
            "weather.precipitation",
            "weather.sunrise",
            "weather.sunset",
            "weather.hour1.time",
            "weather.hour1.temperature",
            "weather.hour1.symbol",
            "weather.hour1.icon",
            "weather.hour1.condition",
            "weather.hour1.precipitation",
            "weather.hour2.time",
            "weather.hour2.temperature",
            "weather.hour2.symbol",
            "weather.hour2.icon",
            "weather.hour2.condition",
            "weather.hour2.precipitation",
            "weather.hour3.time",
            "weather.hour3.temperature",
            "weather.hour3.symbol",
            "weather.hour3.icon",
            "weather.hour3.condition",
            "weather.hour3.precipitation",
            "weather.hour4.time",
            "weather.hour4.temperature",
            "weather.hour4.symbol",
            "weather.hour4.icon",
            "weather.hour4.condition",
            "weather.hour4.precipitation",
            "weather.hour5.time",
            "weather.hour5.temperature",
            "weather.hour5.symbol",
            "weather.hour5.icon",
            "weather.hour5.condition",
            "weather.hour5.precipitation",
            "weather.hour6.time",
            "weather.hour6.temperature",
            "weather.hour6.symbol",
            "weather.hour6.icon",
            "weather.hour6.condition",
            "weather.hour6.precipitation",
            "weather.updated",
            "motion.activity",
            "motion.activity.symbol",
            "motion.updated",
            "device.battery.level",
            "device.battery.state",
            "device.battery.charging"
          ]
        },
        {
          "type": "string",
          "pattern": "^health\\.(stepCount|distanceWalkingRunning|distanceCycling|distanceWheelchair|distanceSwimming|distanceDownhillSnowSports|distanceRowing|distancePaddleSports|distanceCrossCountrySkiing|distanceSkatingSports|flightsClimbed|nikeFuel|pushCount|swimmingStrokeCount|activeEnergyBurned|basalEnergyBurned|appleExerciseTime|appleMoveTime|appleStandTime|timeInDaylight|insulinDelivery|numberOfAlcoholicBeverages|inhalerUsage|numberOfTimesFallen|dietaryEnergyConsumed|dietaryWater|dietaryCaffeine|dietaryProtein|dietaryCarbohydrates|dietaryFiber|dietarySugar|dietaryFatTotal|dietaryFatSaturated|dietaryFatMonounsaturated|dietaryFatPolyunsaturated|dietaryCholesterol|dietarySodium|dietaryPotassium|dietaryCalcium|dietaryIron|dietaryMagnesium|dietaryPhosphorus|dietaryZinc|dietaryCopper|dietaryManganese|dietaryChloride|dietarySelenium|dietaryIodine|dietaryChromium|dietaryMolybdenum|dietaryVitaminA|dietaryVitaminB6|dietaryVitaminB12|dietaryVitaminC|dietaryVitaminD|dietaryVitaminE|dietaryVitaminK|dietaryThiamin|dietaryRiboflavin|dietaryNiacin|dietaryPantothenicAcid|dietaryFolate|dietaryBiotin)\\.(today|yesterday|sum7d|avg7d)$"
        },
        {
          "type": "string",
          "pattern": "^health\\.(vo2Max|walkingSpeed|walkingStepLength|walkingAsymmetryPercentage|walkingDoubleSupportPercentage|appleWalkingSteadiness|sixMinuteWalkTestDistance|stairAscentSpeed|stairDescentSpeed|runningSpeed|runningStrideLength|runningPower|runningGroundContactTime|runningVerticalOscillation|cyclingSpeed|cyclingPower|cyclingFunctionalThresholdPower|cyclingCadence|crossCountrySkiingSpeed|paddleSportsSpeed|rowingSpeed|physicalEffort|workoutEffortScore|estimatedWorkoutEffortScore|underwaterDepth|waterTemperature|height|bodyMass|bodyMassIndex|leanBodyMass|bodyFatPercentage|waistCircumference|bodyTemperature|basalBodyTemperature|appleSleepingWristTemperature|heartRate|restingHeartRate|walkingHeartRateAverage|heartRateVariabilitySDNN|heartRateVariabilityRMSSD|heartRateRecoveryOneMinute|atrialFibrillationBurden|oxygenSaturation|respiratoryRate|bloodPressureSystolic|bloodPressureDiastolic|bloodGlucose|bloodAlcoholContent|electrodermalActivity|forcedExpiratoryVolume1|forcedVitalCapacity|peakExpiratoryFlowRate|peripheralPerfusionIndex|appleSleepingBreathingDisturbances|environmentalAudioExposure|headphoneAudioExposure|environmentalSoundReduction|uvExposure)\\.(latest|latestDate|todayAvg|todayMin|todayMax|avg7d|min7d|max7d)$"
        },
        {
          "type": "string",
          "pattern": "^health\\.(appleStandHour|mindfulSession|handwashingEvent|toothbrushingEvent|highHeartRateEvent|lowHeartRateEvent|irregularHeartRhythmEvent|lowCardioFitnessEvent|appleWalkingSteadinessEvent|environmentalAudioExposureEvent|headphoneAudioExposureEvent|sleepApneaEvent|hypertensionEvent|menstrualFlow|intermenstrualBleeding|infrequentMenstrualCycles|irregularMenstrualCycles|persistentIntermenstrualBleeding|prolongedMenstrualPeriods|ovulationTestResult|pregnancyTestResult|progesteroneTestResult|cervicalMucusQuality|sexualActivity|contraceptive|pregnancy|lactation|bleedingAfterPregnancy|bleedingDuringPregnancy|menopausalState|bleedingAfterMenopause|abdominalCramps|acne|appetiteChanges|bladderIncontinence|bloating|breastPain|chestTightnessOrPain|chills|constipation|coughing|diarrhea|dizziness|drySkin|fainting|fatigue|fever|generalizedBodyAche|hairLoss|headache|heartburn|hotFlashes|lossOfSmell|lossOfTaste|lowerBackPain|memoryLapse|moodChanges|nausea|nightSweats|pelvicPain|rapidPoundingOrFlutteringHeartbeat|runnyNose|shortnessOfBreath|sinusCongestion|skippedHeartbeat|sleepChanges|soreThroat|vaginalDryness|vomiting|wheezing)\\.(countToday|count7d|durationToday|duration7d|latestDate)$"
        },
        {
          "type": "string",
          "pattern": "^health\\.(appleStandHour|appleWalkingSteadinessEvent|menstrualFlow|ovulationTestResult|pregnancyTestResult|progesteroneTestResult|cervicalMucusQuality|contraceptive|bleedingAfterPregnancy|bleedingDuringPregnancy|menopausalState|bleedingAfterMenopause|abdominalCramps|acne|appetiteChanges|bladderIncontinence|bloating|breastPain|chestTightnessOrPain|chills|constipation|coughing|diarrhea|dizziness|drySkin|fainting|fatigue|fever|generalizedBodyAche|hairLoss|headache|heartburn|hotFlashes|lossOfSmell|lossOfTaste|lowerBackPain|memoryLapse|moodChanges|nausea|nightSweats|pelvicPain|rapidPoundingOrFlutteringHeartbeat|runnyNose|shortnessOfBreath|sinusCongestion|skippedHeartbeat|sleepChanges|soreThroat|vaginalDryness|vomiting|wheezing)\\.(latestValue)$"
        }
      ]
    },
    "numericKey": {
      "description": "A data key that holds a number.",
      "anyOf": [
        {
          "enum": [
            "health.steps.today",
            "health.steps.goal",
            "health.steps.progress",
            "health.sleep.asleep",
            "health.sleep.inBed",
            "health.sleep.core",
            "health.sleep.deep",
            "health.sleep.rem",
            "health.sleep.awake",
            "health.sleep.asleepAvg7d",
            "health.workout.last.duration",
            "health.workout.last.activeEnergy",
            "health.workout.last.distance",
            "health.workout.today.count",
            "health.workout.today.duration",
            "health.workout.week.count",
            "health.workout.week.duration",
            "health.workout.week.activeEnergy",
            "health.activity.move",
            "health.activity.moveGoal",
            "health.activity.moveTime",
            "health.activity.moveTimeGoal",
            "health.activity.moveProgress",
            "health.activity.exercise",
            "health.activity.exerciseGoal",
            "health.activity.stand",
            "health.activity.standGoal",
            "health.characteristic.age",
            "health.stateOfMind.latest.valence",
            "health.stateOfMind.count7d",
            "health.stateOfMind.valenceAvg7d",
            "health.gad7.score",
            "health.phq9.score",
            "health.ecg.latest.averageHeartRate",
            "health.ecg.count7d",
            "health.medications.active.count",
            "health.medications.today.scheduled",
            "health.medications.today.taken",
            "health.medications.today.skipped",
            "health.medications.today.missed",
            "calendar.today.count",
            "calendar.today.remaining",
            "calendar.tomorrow.count",
            "calendar.upcoming1.allDay",
            "calendar.upcoming1.days",
            "calendar.upcoming2.allDay",
            "calendar.upcoming2.days",
            "calendar.upcoming3.allDay",
            "calendar.upcoming3.days",
            "calendar.upcoming4.allDay",
            "calendar.upcoming4.days",
            "calendar.upcoming5.allDay",
            "calendar.upcoming5.days",
            "calendar.upcoming6.allDay",
            "calendar.upcoming6.days",
            "calendar.upcoming7.allDay",
            "calendar.upcoming7.days",
            "calendar.upcoming8.allDay",
            "calendar.upcoming8.days",
            "calendar.upcoming.count",
            "shift.next.days",
            "shift.next2.days",
            "shift.next3.days",
            "shift.count7d",
            "reminders.open.count",
            "reminders.today.count",
            "reminders.overdue.count",
            "contacts.birthdays.count",
            "contacts.birthdays.next.days",
            "contacts.birthdays.next.age",
            "contacts.birthdays.next2.days",
            "contacts.birthdays.next2.age",
            "contacts.birthdays.next3.days",
            "contacts.birthdays.next3.age",
            "location.latitude",
            "location.longitude",
            "weather.temperature",
            "weather.code",
            "weather.high",
            "weather.low",
            "weather.precipitation",
            "weather.hour1.temperature",
            "weather.hour1.precipitation",
            "weather.hour2.temperature",
            "weather.hour2.precipitation",
            "weather.hour3.temperature",
            "weather.hour3.precipitation",
            "weather.hour4.temperature",
            "weather.hour4.precipitation",
            "weather.hour5.temperature",
            "weather.hour5.precipitation",
            "weather.hour6.temperature",
            "weather.hour6.precipitation",
            "device.battery.level",
            "device.battery.charging"
          ]
        },
        {
          "type": "string",
          "pattern": "^health\\.(stepCount|distanceWalkingRunning|distanceCycling|distanceWheelchair|distanceSwimming|distanceDownhillSnowSports|distanceRowing|distancePaddleSports|distanceCrossCountrySkiing|distanceSkatingSports|flightsClimbed|nikeFuel|pushCount|swimmingStrokeCount|activeEnergyBurned|basalEnergyBurned|appleExerciseTime|appleMoveTime|appleStandTime|timeInDaylight|insulinDelivery|numberOfAlcoholicBeverages|inhalerUsage|numberOfTimesFallen|dietaryEnergyConsumed|dietaryWater|dietaryCaffeine|dietaryProtein|dietaryCarbohydrates|dietaryFiber|dietarySugar|dietaryFatTotal|dietaryFatSaturated|dietaryFatMonounsaturated|dietaryFatPolyunsaturated|dietaryCholesterol|dietarySodium|dietaryPotassium|dietaryCalcium|dietaryIron|dietaryMagnesium|dietaryPhosphorus|dietaryZinc|dietaryCopper|dietaryManganese|dietaryChloride|dietarySelenium|dietaryIodine|dietaryChromium|dietaryMolybdenum|dietaryVitaminA|dietaryVitaminB6|dietaryVitaminB12|dietaryVitaminC|dietaryVitaminD|dietaryVitaminE|dietaryVitaminK|dietaryThiamin|dietaryRiboflavin|dietaryNiacin|dietaryPantothenicAcid|dietaryFolate|dietaryBiotin)\\.(today|yesterday|sum7d|avg7d)$"
        },
        {
          "type": "string",
          "pattern": "^health\\.(vo2Max|walkingSpeed|walkingStepLength|walkingAsymmetryPercentage|walkingDoubleSupportPercentage|appleWalkingSteadiness|sixMinuteWalkTestDistance|stairAscentSpeed|stairDescentSpeed|runningSpeed|runningStrideLength|runningPower|runningGroundContactTime|runningVerticalOscillation|cyclingSpeed|cyclingPower|cyclingFunctionalThresholdPower|cyclingCadence|crossCountrySkiingSpeed|paddleSportsSpeed|rowingSpeed|physicalEffort|workoutEffortScore|estimatedWorkoutEffortScore|underwaterDepth|waterTemperature|height|bodyMass|bodyMassIndex|leanBodyMass|bodyFatPercentage|waistCircumference|bodyTemperature|basalBodyTemperature|appleSleepingWristTemperature|heartRate|restingHeartRate|walkingHeartRateAverage|heartRateVariabilitySDNN|heartRateVariabilityRMSSD|heartRateRecoveryOneMinute|atrialFibrillationBurden|oxygenSaturation|respiratoryRate|bloodPressureSystolic|bloodPressureDiastolic|bloodGlucose|bloodAlcoholContent|electrodermalActivity|forcedExpiratoryVolume1|forcedVitalCapacity|peakExpiratoryFlowRate|peripheralPerfusionIndex|appleSleepingBreathingDisturbances|environmentalAudioExposure|headphoneAudioExposure|environmentalSoundReduction|uvExposure)\\.(latest|todayAvg|todayMin|todayMax|avg7d|min7d|max7d)$"
        },
        {
          "type": "string",
          "pattern": "^health\\.(appleStandHour|mindfulSession|handwashingEvent|toothbrushingEvent|highHeartRateEvent|lowHeartRateEvent|irregularHeartRhythmEvent|lowCardioFitnessEvent|appleWalkingSteadinessEvent|environmentalAudioExposureEvent|headphoneAudioExposureEvent|sleepApneaEvent|hypertensionEvent|menstrualFlow|intermenstrualBleeding|infrequentMenstrualCycles|irregularMenstrualCycles|persistentIntermenstrualBleeding|prolongedMenstrualPeriods|ovulationTestResult|pregnancyTestResult|progesteroneTestResult|cervicalMucusQuality|sexualActivity|contraceptive|pregnancy|lactation|bleedingAfterPregnancy|bleedingDuringPregnancy|menopausalState|bleedingAfterMenopause|abdominalCramps|acne|appetiteChanges|bladderIncontinence|bloating|breastPain|chestTightnessOrPain|chills|constipation|coughing|diarrhea|dizziness|drySkin|fainting|fatigue|fever|generalizedBodyAche|hairLoss|headache|heartburn|hotFlashes|lossOfSmell|lossOfTaste|lowerBackPain|memoryLapse|moodChanges|nausea|nightSweats|pelvicPain|rapidPoundingOrFlutteringHeartbeat|runnyNose|shortnessOfBreath|sinusCongestion|skippedHeartbeat|sleepChanges|soreThroat|vaginalDryness|vomiting|wheezing)\\.(countToday|count7d|durationToday|duration7d)$"
        }
      ]
    },
    "iconKey": {
      "description": "A data key whose text is an Orbit icon name.",
      "enum": [
        "weather.icon",
        "weather.hour1.icon",
        "weather.hour2.icon",
        "weather.hour3.icon",
        "weather.hour4.icon",
        "weather.hour5.icon",
        "weather.hour6.icon"
      ]
    },
    "iconTemplate": {
      "description": "A dynamic icon name: {key} of an iconKey.",
      "enum": [
        "{weather.icon}",
        "{weather.hour1.icon}",
        "{weather.hour2.icon}",
        "{weather.hour3.icon}",
        "{weather.hour4.icon}",
        "{weather.hour5.icon}",
        "{weather.hour6.icon}"
      ]
    },
    "symbolKey": {
      "description": "A data key whose text is an SF Symbol name, for a symbol component's name {key}.",
      "enum": [
        "weather.symbol",
        "weather.hour1.symbol",
        "weather.hour2.symbol",
        "weather.hour3.symbol",
        "weather.hour4.symbol",
        "weather.hour5.symbol",
        "weather.hour6.symbol",
        "motion.activity.symbol"
      ]
    },
    "operand": {
      "description": "A number is a constant, a string is a numeric data key, state.<name> or (revision 2.5) a query value, or (revision 2.4) an expression starting with \"=\".",
      "oneOf": [
        {
          "type": "number"
        },
        {
          "$ref": "#/$defs/numericKey"
        },
        {
          "$ref": "#/$defs/stateKey"
        },
        {
          "$ref": "#/$defs/queryKey"
        },
        {
          "$ref": "#/$defs/expression"
        }
      ]
    },
    "expression": {
      "description": "Revision 2.4: \"=\" and a formula over data keys, state.<name>, index, now and functions, such as \"=daysUntil(nextDate(12, 24))\". See Expressions in docs/miniapp-format.md.",
      "type": "string",
      "pattern": "^=",
      "maxLength": 501
    },
    "condition": {
      "description": "Revision 2.4: an expression (the leading \"=\" is optional); the component draws only while it is true. false, 0, empty text and no value are false.",
      "type": "string",
      "minLength": 1,
      "maxLength": 501
    },
    "stateKey": {
      "description": "A value declared in state: state.<name>, or state.<name>.count for a list.",
      "type": "string",
      "pattern": "^state\\.[a-z][A-Za-z0-9]{0,31}(\\.count)?$"
    },
    "queryKey": {
      "description": "Revision 2.5: a value of a query in queries: query.<name>.count (rows), query.<name>.total (every match), query.<name>.<n>.<field> for n from 1 to its limit, or a whole-query value such as a health query's query.<name>.value or an executor query's updated, error or a field of its one-row result.",
      "type": "string",
      "pattern": "^query\\.[a-z][A-Za-z0-9]{0,31}\\.([a-z][A-Za-z0-9]{0,31}|[1-9][0-9]?\\.[a-z][A-Za-z0-9]{0,31})$"
    },
    "query": {
      "description": "Revision 2.5: one query; source picks its parameters, and only that source's are checked.",
      "type": "object",
      "required": [
        "source"
      ],
      "properties": {
        "source": {
          "enum": [
            "calendar",
            "health",
            "workouts",
            "sleep",
            "reminders",
            "birthdays",
            "executor"
          ]
        }
      },
      "allOf": [
        {
          "if": {
            "required": [
              "source"
            ],
            "properties": {
              "source": {
                "const": "calendar"
              }
            }
          },
          "then": {
            "$ref": "#/$defs/calendarQuery"
          }
        },
        {
          "if": {
            "required": [
              "source"
            ],
            "properties": {
              "source": {
                "const": "health"
              }
            }
          },
          "then": {
            "$ref": "#/$defs/healthQuery"
          }
        },
        {
          "if": {
            "required": [
              "source"
            ],
            "properties": {
              "source": {
                "const": "workouts"
              }
            }
          },
          "then": {
            "$ref": "#/$defs/workoutsQuery"
          }
        },
        {
          "if": {
            "required": [
              "source"
            ],
            "properties": {
              "source": {
                "const": "sleep"
              }
            }
          },
          "then": {
            "$ref": "#/$defs/sleepQuery"
          }
        },
        {
          "if": {
            "required": [
              "source"
            ],
            "properties": {
              "source": {
                "const": "reminders"
              }
            }
          },
          "then": {
            "$ref": "#/$defs/remindersQuery"
          }
        },
        {
          "if": {
            "required": [
              "source"
            ],
            "properties": {
              "source": {
                "const": "birthdays"
              }
            }
          },
          "then": {
            "$ref": "#/$defs/birthdaysQuery"
          }
        },
        {
          "if": {
            "required": [
              "source"
            ],
            "properties": {
              "source": {
                "const": "executor"
              }
            }
          },
          "then": {
            "$ref": "#/$defs/executorQuery"
          }
        }
      ]
    },
    "calendarQuery": {
      "description": "Events of the next days, sorted by day with all-day events first, then by start. Fields: title, start, end, allDay (1 or 0), days (0 today), location, calendar, color, matched (the titleStartsWith entry that matched, else the titleContains one, as written).",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "source"
      ],
      "properties": {
        "source": {
          "const": "calendar"
        },
        "days": {
          "description": "Today and the days after it, default 14.",
          "type": "integer",
          "minimum": 1,
          "maximum": 60
        },
        "calendars": {
          "description": "Calendar names, any case; default all calendars.",
          "type": "array",
          "minItems": 1,
          "maxItems": 20,
          "items": {
            "type": "string",
            "minLength": 1,
            "maxLength": 100
          }
        },
        "titleStartsWith": {
          "description": "Keeps events whose title, without leading white space, starts with one of these followed by its end or a character that is no letter or digit: Früh matches \"Früh 6:00\", not \"Frühstück\". Compared lowercased and without accents.",
          "$ref": "#/$defs/titleTexts"
        },
        "titleContains": {
          "description": "Keeps events whose title contains one of these, compared lowercased and without accents.",
          "$ref": "#/$defs/titleTexts"
        },
        "titleExcludes": {
          "description": "Leaves out events whose title contains one of these, compared lowercased and without accents.",
          "$ref": "#/$defs/titleTexts"
        },
        "allDay": {
          "description": "Default include.",
          "enum": [
            "include",
            "exclude",
            "only"
          ]
        },
        "limit": {
          "description": "Rows, default 8.",
          "type": "integer",
          "minimum": 1,
          "maximum": 20
        },
        "startsFrom": {
          "description": "now (default): events that have not ended, running ones included. today: every event of today, ended ones too.",
          "enum": [
            "now",
            "today"
          ]
        }
      }
    },
    "remindersQuery": {
      "description": "Open reminders, and with completed recently completed ones. Open ones first, by due date (overdue first, undated last), then completed ones, the latest first. Fields: title, due, days (due day from today, negative when overdue), overdue (1 or 0), list, color, priority (0 none, 1 low, 2 medium, 3 high), notes (first line), completed (1 or 0), completedAt, matched (the titleStartsWith entry that matched, else the titleContains one, as written), id (revision 2.7, for completeReminder and reminderURL), location (revision 2.8, only when the reminder has a place).",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "source"
      ],
      "properties": {
        "source": {
          "const": "reminders"
        },
        "lists": {
          "description": "List names, any case; default all lists.",
          "type": "array",
          "minItems": 1,
          "maxItems": 20,
          "items": {
            "type": "string",
            "minLength": 1,
            "maxLength": 100
          }
        },
        "defaultList": {
          "description": "Revision 2.7: reminders of the default list, the one new reminders go to, whatever its name. Default include; only keeps just that list and has no rows without a default list.",
          "enum": [
            "include",
            "exclude",
            "only"
          ]
        },
        "dueWithinDays": {
          "description": "Keeps open reminders due by the end of the day this many days from today (0 today), overdue ones included; default any due date.",
          "type": "integer",
          "minimum": 0,
          "maximum": 60
        },
        "overdue": {
          "description": "Open reminders past their due date. Default include.",
          "enum": [
            "include",
            "exclude",
            "only"
          ]
        },
        "undated": {
          "description": "Open reminders without a due date. Default include, exclude with dueWithinDays.",
          "enum": [
            "include",
            "exclude",
            "only"
          ]
        },
        "completed": {
          "description": "Completed reminders. Default exclude.",
          "enum": [
            "include",
            "exclude",
            "only"
          ]
        },
        "completedWithinDays": {
          "description": "Completed reminders of today and this many days before it, default 7; read with completed include or only.",
          "type": "integer",
          "minimum": 0,
          "maximum": 60
        },
        "minPriority": {
          "description": "Keeps reminders with at least this priority.",
          "enum": [
            "low",
            "medium",
            "high"
          ]
        },
        "titleStartsWith": {
          "description": "Keeps reminders whose title starts with one of these followed by its end or a character that is no letter or digit, as for calendar queries.",
          "$ref": "#/$defs/titleTexts"
        },
        "titleContains": {
          "description": "Keeps reminders whose title contains one of these, compared lowercased and without accents.",
          "$ref": "#/$defs/titleTexts"
        },
        "titleExcludes": {
          "description": "Leaves out reminders whose title contains one of these, compared lowercased and without accents.",
          "$ref": "#/$defs/titleTexts"
        },
        "limit": {
          "description": "Rows, default 8.",
          "type": "integer",
          "minimum": 1,
          "maximum": 20
        }
      }
    },
    "birthdaysQuery": {
      "description": "Contacts' birthdays of the next days, the soonest first. Fields: name, date, days (0 today), age (when the contact's birth year is known).",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "source"
      ],
      "properties": {
        "source": {
          "const": "birthdays"
        },
        "days": {
          "description": "Today and the days after it, default 30.",
          "type": "integer",
          "minimum": 1,
          "maximum": 366
        },
        "limit": {
          "description": "Rows, default 8.",
          "type": "integer",
          "minimum": 1,
          "maximum": 20
        }
      }
    },
    "executorQuery": {
      "description": "The result of an Executor tool, which Orbit fetches every refreshMinutes and keeps for the widgets. rows picks a list in the result, each entry a row; without it a list result is the rows and any other result is one row whose fields also read as query.<name>.<field>. fields maps field names to paths in a row; without it a row's fields are its own top-level numbers, texts and flags whose names fit ^[a-z][A-Za-z0-9]{0,31}$ (a list of plain values: value). Values read as numbers (flags 1 or 0), dates (ISO 8601 with a time and an offset) or texts (at most 200 characters); at most 20 rows. Also query.<name>.updated (the last fetch) and query.<name>.error (why it failed; the rows stay, except when Executor asks for approval).",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "source",
        "path"
      ],
      "properties": {
        "source": {
          "const": "executor"
        },
        "path": {
          "description": "The Executor tool, such as tools.orbit-mail.important or tools[\"google-calendar\"].listEvents; not tools.executor.*. It must run without approval.",
          "type": "string",
          "minLength": 8,
          "maxLength": 300,
          "pattern": "^tools[.\\[]\\S*$"
        },
        "input": {
          "description": "The tool's input, the same on every fetch; at most 4096 bytes as JSON.",
          "type": "object"
        },
        "refreshMinutes": {
          "description": "Minutes between fetches, default 30.",
          "type": "integer",
          "minimum": 15,
          "maximum": 1440
        },
        "rows": {
          "description": "The list in the result whose entries are the rows.",
          "$ref": "#/$defs/queryDotPath"
        },
        "fields": {
          "description": "Field names (not count, total, updated or error) to paths in a row.",
          "type": "object",
          "minProperties": 1,
          "maxProperties": 20,
          "propertyNames": {
            "pattern": "^[a-z][A-Za-z0-9]{0,31}$"
          },
          "additionalProperties": {
            "$ref": "#/$defs/queryDotPath"
          }
        },
        "limit": {
          "description": "Rows, default 10.",
          "type": "integer",
          "minimum": 1,
          "maximum": 20
        }
      }
    },
    "queryDotPath": {
      "description": "Names or list indexes joined by dots, such as messages or data.items.0.title; at most 8.",
      "type": "string",
      "minLength": 1,
      "maxLength": 100,
      "pattern": "^[A-Za-z0-9_-]+(\\.[A-Za-z0-9_-]+){0,7}$"
    },
    "titleTexts": {
      "type": "array",
      "minItems": 1,
      "maxItems": 20,
      "items": {
        "type": "string",
        "minLength": 1,
        "maxLength": 40
      }
    },
    "healthQuery": {
      "description": "One Health type's statistic over the last days (today included), or a series of day or week buckets, oldest first; values in the type's fixed unit, as health.<type>.* keys. Fields: date (the bucket's start), value. query.<name>.value is the whole window's value.",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "source",
        "type"
      ],
      "properties": {
        "source": {
          "const": "health"
        },
        "type": {
          "description": "A quantity or category type id from docs/data-bindings.json, such as stepCount, heartRate or mindfulSession.",
          "type": "string",
          "minLength": 1,
          "maxLength": 100
        },
        "aggregate": {
          "description": "Cumulative quantities: sum (default) or avg (per day). Discrete quantities: avg (default), min, max or latest. Categories: count (default) or duration (seconds).",
          "enum": [
            "sum",
            "avg",
            "min",
            "max",
            "latest",
            "count",
            "duration"
          ]
        },
        "days": {
          "description": "Today and the days before it, default 1; not with bucket.",
          "type": "integer",
          "minimum": 1,
          "maximum": 90
        },
        "bucket": {
          "description": "day or week (calendar weeks): one row per bucket, the last one today's.",
          "enum": [
            "day",
            "week"
          ]
        },
        "buckets": {
          "description": "Rows of a bucketed query, default 7.",
          "type": "integer",
          "minimum": 1,
          "maximum": 31
        }
      }
    },
    "workoutsQuery": {
      "description": "Workouts that started in the last days (today included), newest first. Fields: type (the activity, as health.workout.lastType), start, end, duration (seconds), activeEnergy (kcal), distance (meters, when recorded).",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "source"
      ],
      "properties": {
        "source": {
          "const": "workouts"
        },
        "days": {
          "description": "Today and the days before it, default 7.",
          "type": "integer",
          "minimum": 1,
          "maximum": 90
        },
        "activity": {
          "description": "Only workouts of this activity, any case, such as Running, Cycling or Yoga.",
          "type": "string",
          "minLength": 1,
          "maxLength": 100
        },
        "limit": {
          "description": "Rows, default 5.",
          "type": "integer",
          "minimum": 1,
          "maximum": 20
        }
      }
    },
    "sleepQuery": {
      "description": "One row per night, oldest first; the last one is the night that ended today. Each is the longest sleep that ended on that day; a night without sleep has date and zeros. Fields: date (the wake-up day), asleep, inBed, deep, rem, core, awake (seconds), bedtime, wakeTime.",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "source"
      ],
      "properties": {
        "source": {
          "const": "sleep"
        },
        "nights": {
          "description": "Rows, default 7.",
          "type": "integer",
          "minimum": 1,
          "maximum": 14
        }
      }
    },
    "template": {
      "description": "Literal text; {key} or {key:format} inserts a data value, {=expression} or {=expression:format} a computed one (revision 2.4); {{ and }} are literal braces.",
      "type": "string"
    },
    "symbolName": {
      "type": "string",
      "minLength": 1,
      "description": "An SF Symbol name."
    },
    "color": {
      "oneOf": [
        {
          "enum": [
            "tint",
            "primary",
            "secondary",
            "tertiary",
            "red",
            "orange",
            "yellow",
            "green",
            "mint",
            "teal",
            "cyan",
            "blue",
            "indigo",
            "purple",
            "pink",
            "brown",
            "gray",
            "white",
            "black"
          ]
        },
        {
          "type": "string",
          "pattern": "^#[0-9A-Fa-f]{6}$"
        }
      ]
    },
    "fill": {
      "description": "A color, or a linear gradient of 2 to 4 colors (direction vertical by default).",
      "anyOf": [
        {
          "$ref": "#/$defs/color"
        },
        {
          "type": "object",
          "additionalProperties": false,
          "required": [
            "colors"
          ],
          "properties": {
            "colors": {
              "type": "array",
              "minItems": 2,
              "maxItems": 4,
              "items": {
                "$ref": "#/$defs/color"
              }
            },
            "direction": {
              "enum": [
                "vertical",
                "horizontal",
                "diagonal"
              ]
            }
          }
        }
      ]
    },
    "nodeColor": {
      "description": "A color, or (revision 2.4) an expression that computes a color name or #RRGGBB, such as \"=index == 23 ? 'red' : '#313244'\"; one that computes anything else draws in the default color.",
      "anyOf": [
        {
          "$ref": "#/$defs/color"
        },
        {
          "$ref": "#/$defs/expression"
        }
      ]
    },
    "nodeFill": {
      "description": "A fill, or (revision 2.4) an expression that computes a color name or #RRGGBB.",
      "anyOf": [
        {
          "$ref": "#/$defs/fill"
        },
        {
          "$ref": "#/$defs/expression"
        }
      ]
    },
    "format": {
      "enum": [
        "plain",
        "number",
        "decimal",
        "percent",
        "time",
        "date",
        "weekday",
        "duration",
        "unit"
      ]
    },
    "textStyle": {
      "enum": [
        "largeTitle",
        "title",
        "title2",
        "title3",
        "headline",
        "subheadline",
        "body",
        "callout",
        "footnote",
        "caption",
        "caption2"
      ]
    },
    "weight": {
      "enum": [
        "ultraLight",
        "thin",
        "light",
        "regular",
        "medium",
        "semibold",
        "bold",
        "heavy",
        "black"
      ]
    },
    "alignment": {
      "enum": [
        "leading",
        "center",
        "trailing",
        "top",
        "bottom",
        "topLeading",
        "topTrailing",
        "bottomLeading",
        "bottomTrailing"
      ]
    },
    "stackAlignment": {
      "description": "An alignment, or (revision 2.10, hstack only) firstTextBaseline: the first lines of text share a baseline.",
      "anyOf": [
        {
          "$ref": "#/$defs/alignment"
        },
        {
          "const": "firstTextBaseline"
        }
      ]
    },
    "length": {
      "type": "number",
      "minimum": 0
    },
    "axes": {
      "enum": [
        true,
        "horizontal",
        "vertical"
      ]
    },
    "expand": {
      "description": "Fill the available space: true on both axes, or one axis (horizontal, vertical since revision 2.3).",
      "enum": [
        true,
        false,
        "horizontal",
        "vertical"
      ]
    },
    "frameLength": {
      "type": "number",
      "minimum": 0,
      "maximum": 2000
    },
    "frameMaximum": {
      "anyOf": [
        {
          "$ref": "#/$defs/frameLength"
        },
        {
          "const": "infinity"
        }
      ]
    },
    "frame": {
      "description": "SwiftUI .frame after padding (revision 2.3): fixed width and height, or minimum and maximum sizes; infinity fills.",
      "type": "object",
      "additionalProperties": false,
      "properties": {
        "width": {
          "$ref": "#/$defs/frameLength"
        },
        "height": {
          "$ref": "#/$defs/frameLength"
        },
        "minWidth": {
          "$ref": "#/$defs/frameLength"
        },
        "maxWidth": {
          "$ref": "#/$defs/frameMaximum"
        },
        "minHeight": {
          "$ref": "#/$defs/frameLength"
        },
        "maxHeight": {
          "$ref": "#/$defs/frameMaximum"
        },
        "alignment": {
          "$ref": "#/$defs/alignment"
        }
      }
    },
    "link": {
      "description": "Revision 2.6: in a Home Screen widget, a tap on the component opens this link (https:, http:, mailto:, tel:, sms:, maps:, orbit:, calshow:, weather:, x-apple-reminderkit:), or the link an expression computes, such as \"=calendarURL(calendar.next.start)\". See Links in docs/miniapp-format.md.",
      "anyOf": [
        {
          "type": "string",
          "pattern": "^(https|http|mailto|tel|sms|maps|orbit|calshow|weather|x-apple-reminderkit):",
          "maxLength": 2000
        },
        {
          "$ref": "#/$defs/expression"
        }
      ]
    },
    "completeReminder": {
      "$ref": "#/$defs/expression",
      "description": "Revision 2.7: in a medium or larger Home Screen widget, a tap on the component completes the reminder whose id this expression computes, such as \"=item('todo', index + 1, 'id')\". Not together with link. See Links in docs/miniapp-format.md."
    },
    "offset": {
      "description": "Moves the drawn component by points without changing its layout (revision 2.3).",
      "type": "object",
      "additionalProperties": false,
      "properties": {
        "x": {
          "type": "number"
        },
        "y": {
          "type": "number"
        }
      }
    },
    "fontDesign": {
      "enum": [
        "default",
        "rounded",
        "monospaced",
        "serif"
      ]
    },
    "minScale": {
      "type": "number",
      "minimum": 0.3,
      "maximum": 1,
      "description": "Shrink to this fraction before truncating (revision 2.3)."
    },
    "tracking": {
      "type": "number",
      "minimum": -20,
      "maximum": 20,
      "description": "Letter spacing: points added after every character (revision 2.10)."
    },
    "iconName": {
      "type": "string",
      "pattern": "^[a-z0-9][a-z0-9.-]*$",
      "description": "An icon name from docs/icons/icons.json: a Phosphor name such as cloud-sun, or an Orbit glyph such as weather.rain."
    },
    "node": {
      "oneOf": [
        {
          "$ref": "#/$defs/stack"
        },
        {
          "$ref": "#/$defs/text"
        },
        {
          "$ref": "#/$defs/number"
        },
        {
          "$ref": "#/$defs/meter"
        },
        {
          "$ref": "#/$defs/gauge"
        },
        {
          "$ref": "#/$defs/symbol"
        },
        {
          "$ref": "#/$defs/icon"
        },
        {
          "$ref": "#/$defs/shape"
        },
        {
          "$ref": "#/$defs/segmentedBar"
        },
        {
          "$ref": "#/$defs/switch"
        },
        {
          "$ref": "#/$defs/repeat"
        },
        {
          "$ref": "#/$defs/spacer"
        },
        {
          "$ref": "#/$defs/divider"
        },
        {
          "$ref": "#/$defs/button"
        },
        {
          "$ref": "#/$defs/quickLog"
        },
        {
          "$ref": "#/$defs/stepper"
        },
        {
          "$ref": "#/$defs/toggle"
        },
        {
          "$ref": "#/$defs/field"
        },
        {
          "$ref": "#/$defs/form"
        }
      ]
    },
    "stack": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "children"
      ],
      "if": {
        "properties": {
          "type": {
            "enum": [
              "vstack",
              "zstack"
            ]
          }
        }
      },
      "then": {
        "properties": {
          "alignment": {
            "$ref": "#/$defs/alignment"
          }
        }
      },
      "properties": {
        "type": {
          "enum": [
            "vstack",
            "hstack",
            "zstack"
          ]
        },
        "children": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/node"
          }
        },
        "spacing": {
          "type": "number",
          "minimum": -40,
          "description": "Negative spacing overlaps children (revision 2.3)."
        },
        "alignment": {
          "$ref": "#/$defs/stackAlignment"
        },
        "background": {
          "$ref": "#/$defs/nodeFill"
        },
        "cornerRadius": {
          "$ref": "#/$defs/length"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "text": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "text"
      ],
      "properties": {
        "type": {
          "const": "text"
        },
        "text": {
          "$ref": "#/$defs/template"
        },
        "style": {
          "$ref": "#/$defs/textStyle"
        },
        "weight": {
          "$ref": "#/$defs/weight"
        },
        "alignment": {
          "$ref": "#/$defs/alignment"
        },
        "lineLimit": {
          "type": "integer",
          "minimum": 1
        },
        "size": {
          "type": "number",
          "minimum": 6,
          "maximum": 120,
          "description": "Font size in points; overrides style."
        },
        "minScale": {
          "$ref": "#/$defs/minScale"
        },
        "monospacedDigit": {
          "type": "boolean"
        },
        "design": {
          "$ref": "#/$defs/fontDesign"
        },
        "tracking": {
          "$ref": "#/$defs/tracking"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "number": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "value"
      ],
      "properties": {
        "type": {
          "const": "number"
        },
        "value": {
          "$ref": "#/$defs/operand"
        },
        "format": {
          "$ref": "#/$defs/format"
        },
        "style": {
          "$ref": "#/$defs/textStyle"
        },
        "weight": {
          "$ref": "#/$defs/weight"
        },
        "size": {
          "type": "number",
          "minimum": 6,
          "maximum": 120,
          "description": "Font size in points; overrides style (revision 2.3)."
        },
        "minScale": {
          "$ref": "#/$defs/minScale",
          "description": "Default 0.5."
        },
        "monospacedDigit": {
          "type": "boolean",
          "description": "Default true."
        },
        "design": {
          "$ref": "#/$defs/fontDesign",
          "description": "Default rounded."
        },
        "tracking": {
          "$ref": "#/$defs/tracking"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "meter": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "value",
        "goal"
      ],
      "properties": {
        "type": {
          "enum": [
            "ring",
            "progress"
          ]
        },
        "value": {
          "$ref": "#/$defs/operand"
        },
        "goal": {
          "$ref": "#/$defs/operand"
        },
        "lineWidth": {
          "$ref": "#/$defs/length",
          "description": "ring only"
        },
        "size": {
          "$ref": "#/$defs/length",
          "description": "ring only"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "gauge": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "value",
        "goal"
      ],
      "properties": {
        "type": {
          "const": "gauge"
        },
        "value": {
          "$ref": "#/$defs/operand"
        },
        "goal": {
          "$ref": "#/$defs/operand"
        },
        "text": {
          "$ref": "#/$defs/template"
        },
        "symbol": {
          "$ref": "#/$defs/symbolName"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "symbol": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "name"
      ],
      "if": {
        "required": [
          "renderingMode"
        ],
        "properties": {
          "renderingMode": {
            "const": "palette"
          }
        }
      },
      "then": {
        "required": [
          "colors"
        ]
      },
      "properties": {
        "type": {
          "const": "symbol"
        },
        "name": {
          "description": "An SF Symbol name, or {key} for a data key that holds one (see symbolKey).",
          "anyOf": [
            {
              "type": "string",
              "minLength": 1,
              "pattern": "^[^{}]+$"
            },
            {
              "type": "string",
              "pattern": "^\\{[^{}:]+\\}$"
            }
          ]
        },
        "fallback": {
          "$ref": "#/$defs/symbolName",
          "description": "Drawn when {key} has no value or names no SF Symbol. Default questionmark."
        },
        "renderingMode": {
          "enum": [
            "monochrome",
            "hierarchical",
            "palette",
            "multicolor"
          ]
        },
        "colors": {
          "type": "array",
          "minItems": 1,
          "maxItems": 3,
          "items": {
            "$ref": "#/$defs/color"
          },
          "description": "The palette layers."
        },
        "style": {
          "$ref": "#/$defs/textStyle"
        },
        "size": {
          "$ref": "#/$defs/length"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "icon": {
      "description": "An icon from docs/icons/icons.json drawn in a size x size square (revision 2.3).",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "name"
      ],
      "properties": {
        "type": {
          "const": "icon"
        },
        "name": {
          "description": "An icon name, or {key} for a data key that holds one (see iconKey).",
          "anyOf": [
            {
              "$ref": "#/$defs/iconName"
            },
            {
              "$ref": "#/$defs/iconTemplate"
            }
          ]
        },
        "weight": {
          "enum": [
            "regular",
            "bold",
            "fill",
            "thin",
            "light",
            "duotone"
          ],
          "description": "Phosphor icons: regular (default), bold or fill; thin, light and duotone are accepted for older apps and drawn as regular. Orbit glyphs (weather.*) draw every weight as fill."
        },
        "size": {
          "type": "number",
          "minimum": 1,
          "maximum": 2000,
          "description": "Points, default 17."
        },
        "colors": {
          "description": "Layer role to color; a layer whose role has none draws in color. Phosphor icons have the one role main.",
          "type": "object",
          "additionalProperties": false,
          "properties": {
            "main": {
              "$ref": "#/$defs/color"
            },
            "cloud": {
              "$ref": "#/$defs/color"
            },
            "sun": {
              "$ref": "#/$defs/color"
            },
            "moon": {
              "$ref": "#/$defs/color"
            },
            "rain": {
              "$ref": "#/$defs/color"
            },
            "snow": {
              "$ref": "#/$defs/color"
            },
            "fog": {
              "$ref": "#/$defs/color"
            },
            "bolt": {
              "$ref": "#/$defs/color"
            },
            "sunrise": {
              "$ref": "#/$defs/color"
            },
            "sunset": {
              "$ref": "#/$defs/color"
            }
          }
        },
        "fallback": {
          "$ref": "#/$defs/iconName",
          "description": "Drawn when {key} has no value or names no icon. Default question."
        },
        "matchSymbol": {
          "type": "boolean",
          "description": "true: a weather glyph is drawn as large as the matching SF Symbol at font size size, its ink up to a fifth of size past the square (revision 2.4). Otherwise its ink stays inside the square."
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "shape": {
      "description": "A shape that fills its proposed space; size it with frame (revision 2.3).",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "shape"
      ],
      "properties": {
        "type": {
          "const": "shape"
        },
        "shape": {
          "enum": [
            "rectangle",
            "roundedRectangle",
            "capsule",
            "circle"
          ]
        },
        "fill": {
          "$ref": "#/$defs/nodeFill",
          "description": "Default color."
        },
        "stroke": {
          "$ref": "#/$defs/nodeColor",
          "description": "An outline inside the shape."
        },
        "lineWidth": {
          "$ref": "#/$defs/length",
          "description": "Of the stroke, default 1."
        },
        "cornerRadius": {
          "$ref": "#/$defs/length",
          "description": "roundedRectangle only."
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "segmentedBar": {
      "description": "A bar over the full width, split into segments as long as their values' shares, with transparent gaps (revision 2.10). A value of 0, below 0 or missing draws no segment and no gap.",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "segments"
      ],
      "properties": {
        "type": {
          "const": "segmentedBar"
        },
        "segments": {
          "type": "array",
          "minItems": 1,
          "maxItems": 20,
          "items": {
            "type": "object",
            "additionalProperties": false,
            "required": [
              "value",
              "color"
            ],
            "properties": {
              "value": {
                "$ref": "#/$defs/operand"
              },
              "color": {
                "$ref": "#/$defs/nodeColor"
              },
              "label": {
                "$ref": "#/$defs/template",
                "minLength": 1,
                "description": "What VoiceOver reads before the segment's share, such as its name."
              }
            }
          }
        },
        "height": {
          "type": "number",
          "minimum": 1,
          "maximum": 200,
          "description": "Points, default 8."
        },
        "spacing": {
          "$ref": "#/$defs/length",
          "description": "The gap between segments, default 2."
        },
        "cornerRadius": {
          "$ref": "#/$defs/length",
          "description": "Of the bar's ends, default round."
        },
        "minLength": {
          "$ref": "#/$defs/length",
          "description": "The shortest a segment with a value above 0 gets, default 0."
        },
        "track": {
          "$ref": "#/$defs/nodeColor",
          "description": "Fills the bar while no value is above 0; without it nothing is drawn."
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "switch": {
      "description": "Draws the case whose name equals the value (text; whole numbers without decimals), else default, else nothing (revision 2.3); missing instead when the value has no data (revision 2.4).",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "value",
        "cases"
      ],
      "properties": {
        "type": {
          "const": "switch"
        },
        "value": {
          "description": "A data key or state.<name>, without braces, or (revision 2.4) an expression starting with \"=\".",
          "anyOf": [
            {
              "$ref": "#/$defs/dataKey"
            },
            {
              "$ref": "#/$defs/stateKey"
            },
            {
              "$ref": "#/$defs/queryKey"
            },
            {
              "$ref": "#/$defs/expression"
            }
          ]
        },
        "cases": {
          "type": "object",
          "minProperties": 1,
          "additionalProperties": {
            "$ref": "#/$defs/node"
          }
        },
        "default": {
          "$ref": "#/$defs/node"
        },
        "missing": {
          "$ref": "#/$defs/node",
          "description": "Revision 2.4: drawn instead of default when the value has no data (no permission, nothing recorded, an expression without a value)."
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "repeat": {
      "description": "Draws item count times with index 0, 1, …: in a row, a column, or a grid of columns items per row (revision 2.4).",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "count",
        "item"
      ],
      "properties": {
        "type": {
          "const": "repeat"
        },
        "count": {
          "description": "How many items: 1 to 60, or an expression whose value is rounded down and kept within 0 to 60.",
          "oneOf": [
            {
              "type": "integer",
              "minimum": 1,
              "maximum": 60
            },
            {
              "$ref": "#/$defs/expression"
            }
          ]
        },
        "columns": {
          "type": "integer",
          "minimum": 1,
          "maximum": 60,
          "description": "Items per row of a grid; without it the items form one row or column."
        },
        "direction": {
          "enum": [
            "horizontal",
            "vertical"
          ],
          "description": "Without columns: a row (default) or a column."
        },
        "spacing": {
          "type": "number",
          "minimum": -40,
          "description": "Between items, and between rows unless rowSpacing is set."
        },
        "rowSpacing": {
          "type": "number",
          "minimum": -40
        },
        "alignment": {
          "$ref": "#/$defs/alignment"
        },
        "item": {
          "$ref": "#/$defs/node"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "spacer": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type"
      ],
      "properties": {
        "type": {
          "const": "spacer"
        },
        "minLength": {
          "$ref": "#/$defs/length"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "divider": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type"
      ],
      "properties": {
        "type": {
          "const": "divider"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "actions": {
      "description": "Actions run in order; the first failure stops the rest. Only in layout, never in widgets.",
      "type": "array",
      "minItems": 1,
      "maxItems": 5,
      "items": {
        "$ref": "#/$defs/invocation"
      }
    },
    "buttonStyle": {
      "enum": [
        "prominent",
        "bordered",
        "plain"
      ]
    },
    "button": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "title",
        "actions"
      ],
      "properties": {
        "type": {
          "const": "button"
        },
        "title": {
          "$ref": "#/$defs/template"
        },
        "symbol": {
          "$ref": "#/$defs/symbolName"
        },
        "style": {
          "$ref": "#/$defs/buttonStyle"
        },
        "actions": {
          "$ref": "#/$defs/actions"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "quickLog": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "title",
        "label",
        "actions"
      ],
      "properties": {
        "type": {
          "const": "quickLog"
        },
        "title": {
          "$ref": "#/$defs/template"
        },
        "subtitle": {
          "$ref": "#/$defs/template"
        },
        "symbol": {
          "$ref": "#/$defs/symbolName"
        },
        "label": {
          "type": "string",
          "minLength": 1,
          "maxLength": 20,
          "description": "The button, e.g. \"+250 ml\"."
        },
        "actions": {
          "$ref": "#/$defs/actions"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "stepper": {
      "description": "Changes a number state (state) or a number input (name); exactly one of them.",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "title"
      ],
      "oneOf": [
        {
          "required": [
            "state"
          ]
        },
        {
          "required": [
            "name"
          ]
        }
      ],
      "properties": {
        "type": {
          "const": "stepper"
        },
        "title": {
          "$ref": "#/$defs/template"
        },
        "state": {
          "$ref": "#/$defs/stateName"
        },
        "name": {
          "$ref": "#/$defs/inputName"
        },
        "step": {
          "type": "number",
          "exclusiveMinimum": 0
        },
        "min": {
          "type": "number"
        },
        "max": {
          "type": "number"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "toggle": {
      "description": "Switches a flag state (state) or a yes/no input (name); exactly one of them.",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "title"
      ],
      "oneOf": [
        {
          "required": [
            "state"
          ]
        },
        {
          "required": [
            "name"
          ]
        }
      ],
      "properties": {
        "type": {
          "const": "toggle"
        },
        "title": {
          "$ref": "#/$defs/template"
        },
        "state": {
          "$ref": "#/$defs/stateName"
        },
        "name": {
          "$ref": "#/$defs/inputName"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "field": {
      "description": "A text or number input that actions read with {\"input\": name}.",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "name"
      ],
      "properties": {
        "type": {
          "const": "field"
        },
        "name": {
          "$ref": "#/$defs/inputName"
        },
        "label": {
          "type": "string"
        },
        "placeholder": {
          "type": "string"
        },
        "kind": {
          "enum": [
            "text",
            "number"
          ]
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "form": {
      "description": "Fields and a submit button; the inputs inside are cleared after the actions succeed.",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "children",
        "submitTitle",
        "actions"
      ],
      "properties": {
        "type": {
          "const": "form"
        },
        "children": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/node"
          }
        },
        "submitTitle": {
          "type": "string",
          "minLength": 1
        },
        "symbol": {
          "$ref": "#/$defs/symbolName"
        },
        "actions": {
          "$ref": "#/$defs/actions"
        },
        "spacing": {
          "$ref": "#/$defs/length"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/nodeColor"
        },
        "expand": {
          "$ref": "#/$defs/expand"
        },
        "frame": {
          "$ref": "#/$defs/frame"
        },
        "fixedSize": {
          "$ref": "#/$defs/axes",
          "description": "Ideal size on true or the given axis instead of the proposed one (revision 2.3)."
        },
        "layoutPriority": {
          "type": "number",
          "minimum": -10,
          "maximum": 10,
          "description": "Higher priority children get space first (revision 2.3)."
        },
        "offset": {
          "$ref": "#/$defs/offset"
        },
        "opacity": {
          "type": "number",
          "minimum": 0,
          "maximum": 1
        },
        "link": {
          "$ref": "#/$defs/link"
        },
        "completeReminder": {
          "$ref": "#/$defs/completeReminder"
        },
        "when": {
          "$ref": "#/$defs/condition"
        }
      }
    },
    "invocation": {
      "description": "One action a component runs; see the Actions section of docs/miniapp-format.md.",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "action"
      ],
      "properties": {
        "action": {
          "enum": [
            "health.logWater",
            "health.logCaffeine",
            "health.logEnergy",
            "health.logProtein",
            "health.logCarbohydrates",
            "health.logFat",
            "health.logWeight",
            "health.logBodyMassIndex",
            "health.logBodyFat",
            "health.logHeight",
            "health.logHeartRate",
            "health.logBloodGlucose",
            "health.logBloodPressure",
            "health.logMindfulMinutes",
            "health.logMood",
            "health.logSleep",
            "health.logWorkout",
            "health.logMenstrualFlow",
            "health.logSymptom",
            "health.undoLast",
            "calendar.createEvent",
            "calendar.updateLastEvent",
            "calendar.deleteLastEvent",
            "reminders.create",
            "reminders.setCompleted",
            "reminders.completeAll",
            "reminders.deleteLast",
            "contacts.create",
            "notifications.schedule",
            "notifications.cancel",
            "system.openURL",
            "system.runShortcut",
            "system.haptic",
            "system.copy",
            "state.increment",
            "state.setNumber",
            "state.setText",
            "state.toggle",
            "state.append",
            "state.removeLast",
            "state.reset"
          ]
        },
        "params": {
          "type": "object"
        }
      },
      "allOf": [
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logWater"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "milliliters"
                ],
                "properties": {
                  "milliliters": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 1,
                        "maximum": 5000
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logCaffeine"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "milligrams"
                ],
                "properties": {
                  "milligrams": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 1,
                        "maximum": 1000
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logEnergy"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "kilocalories"
                ],
                "properties": {
                  "kilocalories": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 1,
                        "maximum": 10000
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logProtein"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "grams"
                ],
                "properties": {
                  "grams": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 0.1,
                        "maximum": 500
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logCarbohydrates"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "grams"
                ],
                "properties": {
                  "grams": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 0.1,
                        "maximum": 1000
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logFat"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "grams"
                ],
                "properties": {
                  "grams": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 0.1,
                        "maximum": 500
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logWeight"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "kilograms"
                ],
                "properties": {
                  "kilograms": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 20,
                        "maximum": 400
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logBodyMassIndex"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "value"
                ],
                "properties": {
                  "value": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 10,
                        "maximum": 80
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logBodyFat"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "percent"
                ],
                "properties": {
                  "percent": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 2,
                        "maximum": 75
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logHeight"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "centimeters"
                ],
                "properties": {
                  "centimeters": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 40,
                        "maximum": 250
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logHeartRate"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "bpm"
                ],
                "properties": {
                  "bpm": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 25,
                        "maximum": 250
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logBloodGlucose"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "mgPerDeciliter"
                ],
                "properties": {
                  "mgPerDeciliter": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 20,
                        "maximum": 600
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logBloodPressure"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "systolic",
                  "diastolic"
                ],
                "properties": {
                  "systolic": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 60,
                        "maximum": 250
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "diastolic": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 30,
                        "maximum": 150
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logMindfulMinutes"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "minutes"
                ],
                "properties": {
                  "minutes": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 1,
                        "maximum": 180
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logMood"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "valence"
                ],
                "properties": {
                  "valence": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": -1,
                        "maximum": 1
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "kind": {
                    "enum": [
                      "momentaryEmotion",
                      "dailyMood"
                    ]
                  },
                  "label": {
                    "enum": [
                      "amazed",
                      "amused",
                      "angry",
                      "annoyed",
                      "anxious",
                      "ashamed",
                      "brave",
                      "calm",
                      "confident",
                      "content",
                      "disappointed",
                      "discouraged",
                      "disgusted",
                      "drained",
                      "embarrassed",
                      "excited",
                      "frustrated",
                      "grateful",
                      "guilty",
                      "happy",
                      "hopeful",
                      "hopeless",
                      "indifferent",
                      "irritated",
                      "jealous",
                      "joyful",
                      "lonely",
                      "overwhelmed",
                      "passionate",
                      "peaceful",
                      "proud",
                      "relieved",
                      "sad",
                      "satisfied",
                      "scared",
                      "stressed",
                      "surprised",
                      "worried"
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logSleep"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "hours"
                ],
                "properties": {
                  "hours": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 0.25,
                        "maximum": 16
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "endedHoursAgo": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 0,
                        "maximum": 24
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logWorkout"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "activity",
                  "minutes"
                ],
                "properties": {
                  "activity": {
                    "enum": [
                      "walking",
                      "running",
                      "cycling",
                      "swimming",
                      "hiking",
                      "yoga",
                      "pilates",
                      "dance",
                      "functionalStrengthTraining",
                      "traditionalStrengthTraining",
                      "highIntensityIntervalTraining",
                      "rowing",
                      "elliptical",
                      "stairClimbing",
                      "mindAndBody",
                      "other"
                    ]
                  },
                  "minutes": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 1,
                        "maximum": 600
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "kilocalories": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 1,
                        "maximum": 5000
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logMenstrualFlow"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "flow"
                ],
                "properties": {
                  "flow": {
                    "enum": [
                      "unspecified",
                      "light",
                      "medium",
                      "heavy",
                      "none"
                    ]
                  },
                  "cycleStart": {
                    "anyOf": [
                      {
                        "type": "boolean"
                      },
                      {
                        "$ref": "#/$defs/inputRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.logSymptom"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "symptom"
                ],
                "properties": {
                  "symptom": {
                    "enum": [
                      "abdominalCramps",
                      "acne",
                      "bladderIncontinence",
                      "bloating",
                      "breastPain",
                      "chestTightnessOrPain",
                      "chills",
                      "constipation",
                      "coughing",
                      "diarrhea",
                      "dizziness",
                      "drySkin",
                      "fainting",
                      "fatigue",
                      "fever",
                      "generalizedBodyAche",
                      "hairLoss",
                      "headache",
                      "heartburn",
                      "hotFlashes",
                      "lossOfSmell",
                      "lossOfTaste",
                      "lowerBackPain",
                      "memoryLapse",
                      "nausea",
                      "nightSweats",
                      "pelvicPain",
                      "rapidPoundingOrFlutteringHeartbeat",
                      "runnyNose",
                      "shortnessOfBreath",
                      "sinusCongestion",
                      "skippedHeartbeat",
                      "soreThroat",
                      "vaginalDryness",
                      "vomiting",
                      "wheezing"
                    ]
                  },
                  "severity": {
                    "enum": [
                      "unspecified",
                      "notPresent",
                      "mild",
                      "moderate",
                      "severe"
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "health.undoLast"
              }
            }
          },
          "then": {
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "properties": {}
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "calendar.createEvent"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "title"
                ],
                "properties": {
                  "title": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 1,
                        "maxLength": 200
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "startsInMinutes": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 0,
                        "maximum": 525600
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "durationMinutes": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 1,
                        "maximum": 10080
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "allDay": {
                    "anyOf": [
                      {
                        "type": "boolean"
                      },
                      {
                        "$ref": "#/$defs/inputRef"
                      }
                    ]
                  },
                  "notes": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 0,
                        "maxLength": 500
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "calendar.updateLastEvent"
              }
            }
          },
          "then": {
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "properties": {
                  "title": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 0,
                        "maxLength": 200
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "startsInMinutes": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 0,
                        "maximum": 525600
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "durationMinutes": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 1,
                        "maximum": 10080
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "calendar.deleteLastEvent"
              }
            }
          },
          "then": {
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "properties": {}
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "reminders.create"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "title"
                ],
                "properties": {
                  "title": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 1,
                        "maxLength": 200
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "list": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 0,
                        "maxLength": 100
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "dueInMinutes": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 0,
                        "maximum": 525600
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "notes": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 0,
                        "maxLength": 500
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "reminders.setCompleted"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "title"
                ],
                "properties": {
                  "title": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 1,
                        "maxLength": 200
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "list": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 0,
                        "maxLength": 100
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "completed": {
                    "anyOf": [
                      {
                        "type": "boolean"
                      },
                      {
                        "$ref": "#/$defs/inputRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "reminders.completeAll"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "list"
                ],
                "properties": {
                  "list": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 1,
                        "maxLength": 100
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "reminders.deleteLast"
              }
            }
          },
          "then": {
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "properties": {}
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "contacts.create"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "givenName"
                ],
                "properties": {
                  "givenName": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 1,
                        "maxLength": 100
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "familyName": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 0,
                        "maxLength": 100
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "phone": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 0,
                        "maxLength": 40
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "email": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 0,
                        "maxLength": 200
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "notifications.schedule"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "name",
                  "title",
                  "inMinutes"
                ],
                "properties": {
                  "name": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 1,
                        "maxLength": 40
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "title": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 1,
                        "maxLength": 100
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "body": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 0,
                        "maxLength": 300
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "inMinutes": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": 1,
                        "maximum": 10080
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "notifications.cancel"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "name"
                ],
                "properties": {
                  "name": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 1,
                        "maxLength": 40
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "system.openURL"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "url"
                ],
                "properties": {
                  "url": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 1,
                        "maxLength": 2000,
                        "pattern": "^(https|http|mailto|tel|sms|maps|orbit|calshow|weather|x-apple-reminderkit):"
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "system.runShortcut"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "name"
                ],
                "properties": {
                  "name": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 1,
                        "maxLength": 100
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  },
                  "input": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 0,
                        "maxLength": 500
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "system.haptic"
              }
            }
          },
          "then": {
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "properties": {
                  "style": {
                    "enum": [
                      "success",
                      "warning",
                      "error",
                      "light",
                      "medium",
                      "heavy",
                      "selection"
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "system.copy"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "text"
                ],
                "properties": {
                  "text": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 1,
                        "maxLength": 2000
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "state.increment"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "state"
                ],
                "properties": {
                  "state": {
                    "$ref": "#/$defs/stateName",
                    "$comment": "stateKinds: number"
                  },
                  "by": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": -100000,
                        "maximum": 100000
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "state.setNumber"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "state",
                  "value"
                ],
                "properties": {
                  "state": {
                    "$ref": "#/$defs/stateName",
                    "$comment": "stateKinds: number"
                  },
                  "value": {
                    "anyOf": [
                      {
                        "type": "number",
                        "minimum": -1000000,
                        "maximum": 1000000
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "state.setText"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "state",
                  "text"
                ],
                "properties": {
                  "state": {
                    "$ref": "#/$defs/stateName",
                    "$comment": "stateKinds: text"
                  },
                  "text": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 1,
                        "maxLength": 500
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "state.toggle"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "state"
                ],
                "properties": {
                  "state": {
                    "$ref": "#/$defs/stateName",
                    "$comment": "stateKinds: flag"
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "state.append"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "state",
                  "text"
                ],
                "properties": {
                  "state": {
                    "$ref": "#/$defs/stateName",
                    "$comment": "stateKinds: list"
                  },
                  "text": {
                    "anyOf": [
                      {
                        "type": "string",
                        "minLength": 1,
                        "maxLength": 500
                      },
                      {
                        "$ref": "#/$defs/paramRef"
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "state.removeLast"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "state"
                ],
                "properties": {
                  "state": {
                    "$ref": "#/$defs/stateName",
                    "$comment": "stateKinds: list"
                  }
                }
              }
            }
          }
        },
        {
          "if": {
            "required": [
              "action"
            ],
            "properties": {
              "action": {
                "const": "state.reset"
              }
            }
          },
          "then": {
            "required": [
              "params"
            ],
            "properties": {
              "params": {
                "type": "object",
                "additionalProperties": false,
                "required": [
                  "state"
                ],
                "properties": {
                  "state": {
                    "$ref": "#/$defs/stateName",
                    "$comment": "stateKinds: number, text, flag, list"
                  }
                }
              }
            }
          }
        }
      ]
    },
    "inputRef": {
      "description": "The current value of the field, stepper or toggle with this name.",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "input"
      ],
      "properties": {
        "input": {
          "$ref": "#/$defs/inputName"
        }
      }
    },
    "dataRef": {
      "description": "The current value of a data key from dataBindings, or of state.<name>.",
      "type": "object",
      "additionalProperties": false,
      "required": [
        "data"
      ],
      "properties": {
        "data": {
          "type": "string",
          "minLength": 1
        }
      }
    },
    "paramRef": {
      "description": "A value from an input or a data key instead of a literal.",
      "oneOf": [
        {
          "$ref": "#/$defs/inputRef"
        },
        {
          "$ref": "#/$defs/dataRef"
        }
      ]
    },
    "inputName": {
      "type": "string",
      "pattern": "^[a-z][A-Za-z0-9]{0,31}$"
    },
    "stateName": {
      "type": "string",
      "pattern": "^[a-z][A-Za-z0-9]{0,31}$"
    },
    "stateSpec": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "kind"
      ],
      "properties": {
        "kind": {
          "enum": [
            "number",
            "text",
            "flag",
            "list"
          ]
        },
        "initial": {
          "type": [
            "number",
            "string",
            "boolean"
          ],
          "description": "number: a number, text: a string, flag: a boolean; lists start empty."
        },
        "min": {
          "type": "number",
          "description": "number only"
        },
        "max": {
          "type": "number",
          "description": "number only"
        },
        "daily": {
          "type": "boolean",
          "description": "Back to initial at midnight, e.g. a counter for today."
        }
      }
    }
  }
} as const;
