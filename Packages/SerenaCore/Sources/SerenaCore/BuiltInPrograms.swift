import Foundation

/// The programs Serena ships with: short, one small step a day, each day saying why it helps.
///
/// - Reset your rhythm: a fixed wake-up time is the strongest anchor of the body clock, and regular
///   sleep goes with better health and mood (Phillips et al. 2017, Sleep Regularity Index); morning
///   light shifts the clock earlier (Khalsa et al. 2003); caffeine even 6 hours before bed costs sleep
///   (Drake et al. 2013); "bed only for sleep" is stimulus control (Bootzin 1972).
/// - Wind down better: lowering pre-sleep arousal (Harvey 2002) with a to-do list (Scullin et al.
///   2018), slow breathing (Zaccaro et al. 2018) and a warm shower 1–2 hours before bed
///   (Haghayegh et al. 2019 meta-analysis).
/// - Jet lag east: shift sleep earlier before the flight with morning light and dim evenings, then
///   live on local time (Eastman & Burgess 2009; Waterhouse et al. 2007). 30 minutes a day is
///   gentle enough without a light box.
public enum BuiltInPrograms {
    public static let resetRhythmKey = "reset-rhythm"
    public static let windDownKey = "wind-down-better"
    public static let jetLagEastKey = "jet-lag-east"

    public static func program(_ key: String) -> SleepProgram? { all.first { $0.key == key } }

    public static let all: [SleepProgram] = [resetRhythm, windDownBetter, jetLagEast]

    public static let resetRhythm = SleepProgram(
        key: resetRhythmKey, title: "Reset your rhythm – 14 days",
        summary: "Two weeks to steady your body clock: one wake-up time every day, daylight in the morning, a calmer evening – and a bedtime that follows by itself.",
        goal: "Wake up at the same time every day and feel sleepy at a regular hour.",
        category: .sleep, symbol: "sunrise.fill", length: 14,
        days: [
            ProgramDay(day: 1, title: "Pick your anchor",
                       instructions: "Choose one wake-up time you can keep seven days a week – weekends included. A steady wake-up time is the strongest signal for your body clock; your bedtime will follow it.",
                       tasks: ["Choose one wake-up time for every day", "Set it as your alarm, weekend included",
                               "Get up within 30 minutes of it"],
                       habits: [HabitCatalog.consistentWake]),
            ProgramDay(day: 2, title: "Morning light",
                       instructions: "Daylight in the first hour after waking moves your inner clock earlier and makes evening sleepiness arrive on time. Outdoor light is far brighter than indoor light, even on a cloudy day.",
                       tasks: ["Spend 10–30 minutes outside in the first hour after waking", "Have breakfast near a window"],
                       habits: ["morning_light", HabitCatalog.consistentWake]),
            ProgramDay(day: 3, title: "Caffeine curfew",
                       instructions: "Caffeine stays in your body for hours: even a coffee six hours before bed can cost you sleep. Keep caffeine to the morning and early afternoon.",
                       tasks: ["Last coffee, black tea or energy drink before 14:00", "Swap the afternoon coffee for water or decaf"],
                       habits: ["no_late_caffeine"]),
            ProgramDay(day: 4, title: "Find your wind-down",
                       instructions: "The last 30–60 minutes before bed shape how fast you fall asleep. Dim the lights, put work away and do something calm.",
                       tasks: ["Dim the lights an hour before bed", "Listen to the wind-down guide"],
                       guide: BuiltInGuides.windDownKey, habits: [HabitCatalog.windDown]),
            ProgramDay(day: 5, title: "Bed is for sleep",
                       instructions: "Go to bed when you feel sleepy, not just tired. If you lie awake for what feels like 20 minutes, get up, do something quiet in dim light, and come back when you're sleepy. Your brain learns again that bed means sleep.",
                       tasks: ["Go to bed only when sleepy", "If awake for ~20 minutes, get up until sleepy again"],
                       habits: [HabitCatalog.inBedOnTime]),
            ProgramDay(day: 6, title: "The weekend test",
                       instructions: "Sleeping in on weekends feels good but shifts your clock like a small jet lag. Keep your wake-up time – at most an hour later. If you're tired, a short nap is the better fix.",
                       tasks: ["Get up within an hour of your anchor time", "If tired, nap at most 20 minutes, before 15:00"],
                       habits: [HabitCatalog.consistentWake, "morning_light"]),
            ProgramDay(day: 7, title: "Look back",
                       instructions: "One week done. Look at your nights in Serena: how close did your wake-up times stay? Notice what made the mornings easier.",
                       tasks: ["Look at this week's wake-up times in Serena", "Write down one thing that helped"],
                       habits: [HabitCatalog.consistentWake]),
            ProgramDay(day: 8, title: "Cool, dark, quiet",
                       instructions: "A cool room (around 17–19 °C), real darkness and quiet make deep sleep easier. Small changes count: thicker curtains, an eye mask, earplugs.",
                       tasks: ["Turn the heating down in the bedroom", "Make the room as dark as you can"],
                       habits: ["cool_dark_room"]),
            ProgramDay(day: 9, title: "Screens down",
                       instructions: "It's less the light of the screen than what's on it: messages, news and series keep the brain busy. Give your phone a place outside the bed.",
                       tasks: ["Screens off an hour before bed", "Charge your phone away from the bed"],
                       habits: ["screens_off"]),
            ProgramDay(day: 10, title: "Move in the daylight",
                       instructions: "Being active during the day deepens sleep at night. A walk outside gives you light and movement at once. Hard workouts are fine – finish them at least an hour before bed.",
                       tasks: ["Take a walk outside", "Finish hard workouts at least an hour before bed"],
                       habits: ["morning_light"]),
            ProgramDay(day: 11, title: "Drinks and dinner",
                       instructions: "Alcohol makes you sleepy but breaks up the second half of the night. A heavy late meal keeps your body busy. Give both some distance from bedtime.",
                       tasks: ["No alcohol in the last 3 hours before bed", "Finish dinner 2–3 hours before bed"],
                       habits: ["no_alcohol"]),
            ProgramDay(day: 12, title: "Park your thoughts",
                       instructions: "Writing tomorrow's to-do list before bed helped people in a study fall asleep faster: the list holds what your head would otherwise keep turning over.",
                       tasks: ["Spend five minutes writing tomorrow's to-do list"],
                       habits: [HabitCatalog.windDown]),
            ProgramDay(day: 13, title: "Let your body rest",
                       instructions: "Tonight, try the body scan in bed. It moves your attention away from thoughts and into the body, slowly and kindly.",
                       tasks: ["Listen to the body scan in bed"],
                       guide: BuiltInGuides.bodyScanKey, habits: [HabitCatalog.windDown]),
            ProgramDay(day: 14, title: "Keep what works",
                       instructions: "Two weeks of a steadier rhythm. Keep your wake-up time and the two or three habits that helped most – the rest can go.",
                       tasks: ["Pick the habits that helped most", "Turn them on in Habits", "Keep your wake-up time"],
                       habits: [HabitCatalog.consistentWake]),
        ]
    )

    public static let windDownBetter = SleepProgram(
        key: windDownKey, title: "Wind down better – 7 days",
        summary: "A week to build a calm last hour that tells your body the day is over – so falling asleep stops being work.",
        goal: "Fall asleep more easily with a calm, repeatable routine before bed.",
        category: .windDown, symbol: "moon.stars.fill", length: 7,
        days: [
            ProgramDay(day: 1, title: "Set the signal",
                       instructions: "A routine starts with a cue. Let Serena remind you 45–60 minutes before your bedtime; when it comes, dim the lights and start slowing down.",
                       tasks: ["Turn on the wind-down reminder", "Dim the lights when it comes"],
                       habits: [HabitCatalog.windDown]),
            ProgramDay(day: 2, title: "Park your thoughts",
                       instructions: "Write down what's still open for tomorrow. Putting it on paper lets your mind stop rehearsing it.",
                       tasks: ["Write tomorrow's to-do list", "Put the list where you'll see it in the morning"],
                       habits: [HabitCatalog.windDown]),
            ProgramDay(day: 3, title: "Breathe slower",
                       instructions: "Slow breathing with a long exhale calms the body. Try the 4-7-8 guide in bed – four rounds are enough.",
                       tasks: ["Do the 4-7-8 breathing guide in bed"],
                       guide: BuiltInGuides.breathing478Key, habits: [HabitCatalog.windDown]),
            ProgramDay(day: 4, title: "Warm shower, cool room",
                       instructions: "A warm shower or bath one to two hours before bed helps you fall asleep sooner: afterwards your body cools down, which is a natural signal for sleep.",
                       tasks: ["Take a warm shower 1–2 hours before bed", "Keep the bedroom cool"],
                       habits: ["cool_dark_room", HabitCatalog.windDown]),
            ProgramDay(day: 5, title: "Screens out",
                       instructions: "Tonight, the last hour is screen-free. Read something on paper, stretch, talk, or listen to something calm.",
                       tasks: ["Screens off an hour before bed", "Choose a paper book or calm music instead"],
                       habits: ["screens_off", HabitCatalog.windDown]),
            ProgramDay(day: 6, title: "Let your body rest",
                       instructions: "Try the body scan once you are in bed. You don't need to stay awake until it ends.",
                       tasks: ["Listen to the body scan in bed"],
                       guide: BuiltInGuides.bodyScanKey, habits: [HabitCatalog.windDown]),
            ProgramDay(day: 7, title: "Make it yours",
                       instructions: "Pick the three or four steps that felt best this week and turn them into your own routine – the same steps in the same order, every evening.",
                       tasks: ["Write your routine as 3–4 steps", "Save it as a routine in Serena"],
                       guide: BuiltInGuides.windDownKey, habits: [HabitCatalog.windDown]),
        ]
    )

    public static let jetLagEast = SleepProgram(
        key: jetLagEastKey, title: "Jet lag east – 5 days",
        summary: "For flights east across three or more time zones. Start three days before your flight: each day you go to bed and get up 30 minutes earlier, with bright light in the morning and dim evenings. From landing, you live on local time.",
        goal: "Arrive with your body clock already partly shifted to the new time zone.",
        category: .jetLag, symbol: "airplane", length: 5,
        days: [
            ProgramDay(day: 1, title: "30 minutes earlier",
                       instructions: "Three days before your flight. Get up 30 minutes earlier than usual and get bright light right away – outside if you can. Tonight, go to bed 30 minutes earlier and keep the evening dim.",
                       tasks: ["Get bright light right after waking", "Dim the lights in the evening", "Go to bed 30 minutes earlier"],
                       shiftMinutes: -30, habits: ["morning_light"]),
            ProgramDay(day: 2, title: "An hour earlier",
                       instructions: "Another 30 minutes: up an hour earlier than usual, light first thing, a dim evening and bed an hour earlier.",
                       tasks: ["Get bright light right after waking", "No caffeine after midday", "Go to bed an hour earlier"],
                       shiftMinutes: -60, habits: ["morning_light", "no_late_caffeine"]),
            ProgramDay(day: 3, title: "90 minutes earlier",
                       instructions: "The day before your flight. Up 90 minutes earlier, light in the morning, bed 90 minutes earlier. Pack early so the evening stays calm.",
                       tasks: ["Get bright light right after waking", "Pack before dinner", "Go to bed 90 minutes earlier"],
                       shiftMinutes: -90, habits: ["morning_light", "no_late_caffeine"]),
            ProgramDay(day: 4, title: "Travel day",
                       instructions: "Set your watch to the destination's time when you board. Sleep on the plane only if it is night there. Drink water, skip alcohol, and have caffeine only in the destination's morning. If you're thinking about melatonin, ask a doctor or pharmacist first.",
                       tasks: ["Switch to destination time when you board", "Sleep on the plane only during the destination's night",
                               "Water instead of alcohol"],
                       habits: ["no_alcohol"]),
            ProgramDay(day: 5, title: "Live on local time",
                       instructions: "Get up at your usual time, local time. Get outdoor light from late morning on – after crossing many time zones, very early light can push your clock the wrong way. Nap at most 20 minutes before 15:00, and go to bed at your usual local bedtime.",
                       tasks: ["Get up at your usual local time", "Get outdoor light from late morning",
                               "Nap at most 20 minutes, before 15:00", "Go to bed at your usual local bedtime"],
                       habits: [HabitCatalog.consistentWake, "morning_light"]),
        ]
    )
}
