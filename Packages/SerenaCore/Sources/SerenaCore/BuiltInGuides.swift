import Foundation

/// The guides Serena ships with. Written for a calm voice at about 130 words a minute, with long
/// pauses: at bedtime the silence matters as much as the words.
///
/// - Body scan: attention moved slowly through the body lowers pre-sleep arousal, the main thing that
///   keeps people awake (Harvey 2002; mindfulness for insomnia, Ong et al. 2014).
/// - 4-7-8 breathing: a slow pattern with a long exhale; slow breathing raises vagal tone and calms
///   (Zaccaro et al. 2018 review). Four rounds at a time, as it is usually taught.
/// - Morning: movement, a few brisk breaths and – most of all – daylight, which sets the body clock
///   earlier (Khalsa et al. 2003 phase-response curve).
/// - Wind-down: breathing, parking tomorrow's tasks (Scullin et al. 2018: a to-do list at bedtime
///   helped people fall asleep faster) and a calm review of the day.
public enum BuiltInGuides {
    public static let bodyScanKey = "body-scan-sleep"
    public static let breathing478Key = "breathing-478"
    public static let morningKey = "morning-wake-up"
    public static let windDownKey = "gentle-wind-down"

    public static func guide(_ key: String) -> SleepGuide? { all.first { $0.key == key } }

    public static let all: [SleepGuide] = [bodyScan, breathing478, morning, windDown]

    public static let bodyScan = SleepGuide(
        key: bodyScanKey, title: "Body scan for sleep", kind: .bodyScan, ambience: .rain, durationMinutes: 10,
        script: """
        Welcome. This is a body scan for sleep. There is nothing to do well here, and nothing to get right. You only notice, and let go.
        [pause 3s]
        Lie on your back or on your side, whichever feels easiest tonight. Let your head sink into the pillow. Let the mattress hold your weight.
        [pause 5s]
        Take a slow breath in through your nose, and let it go through your mouth, a little longer than the breath in.
        [breathe in 4 out 6 x3]
        Good. Now let your breathing find its own pace. You don't need to guide it anymore.
        [pause 10s]
        Bring your attention to your feet. Notice your toes, the soles, the heels. Maybe they feel warm, maybe cool, maybe you feel nothing at all. That's fine too.
        [pause 8s]
        Imagine your feet becoming heavy and soft, as if they were sinking a little deeper into the bed.
        [pause 15s]
        Let that heaviness move up into your ankles and your calves.
        [pause 15s]
        Your knees. The front of your thighs, the back of your thighs. Let the big muscles of your legs go loose.
        [pause 20s]
        Now your hips and your lower back. If there is some tension there, you don't have to push it away. Just breathe out towards it, and let the bed take a little more of your weight.
        [pause 20s]
        Your belly rises and falls on its own. Let it be soft.
        [pause 15s]
        Your chest. Your upper back, between the shoulder blades. With each breath out, let your shoulders slide down, away from your ears.
        [pause 20s]
        Your arms. Upper arms, elbows, forearms. Your hands, all the way into the fingertips. Heavy, warm and still.
        [pause 20s]
        Your neck. Let your head be fully held by the pillow, so your neck has nothing left to do.
        [pause 15s]
        Your jaw. Let your teeth part a little, and let your tongue rest.
        [pause 10s]
        Your cheeks, the small muscles around your eyes, your forehead. Let your face be completely smooth.
        [pause 20s]
        Now feel your whole body at once, from the top of your head down to your feet. Heavy. Warm. Resting.
        [pause 30s]
        If a thought comes, that's alright. Let it drift past like a cloud, and come back to the feeling of your body resting in bed.
        [pause 30s]
        You don't need to stay awake for the end of this guide. Let sleep come whenever it wants to.
        [pause 45s]
        Rest now. There is nothing more to do tonight.
        [pause 1m]
        [fade out 30s]
        """
    )

    public static let breathing478 = SleepGuide(
        key: breathing478Key, title: "4-7-8 breathing", kind: .breathing, ambience: .ocean, durationMinutes: 6,
        script: """
        Welcome to four, seven, eight breathing. This slow rhythm helps your body shift from busy to calm, and many people use it to fall asleep.
        [pause 2s]
        Here is how it works. You breathe in quietly through your nose while I count to four. You hold the breath for seven. Then you breathe out slowly through your mouth for eight, with a soft whooshing sound.
        [pause 2s]
        If holding for seven feels like too much, hold only as long as is comfortable. And if you feel light-headed at any point, simply go back to breathing normally.
        [pause 3s]
        Let's begin by breathing out completely, through your mouth.
        [pause 4s]
        Now follow the rhythm. Four rounds.
        [bell]
        [breathe in 4 hold 7 out 8 x4]
        [bell]
        Well done. Let your breathing be natural for a moment, and notice how your body feels now.
        [pause 20s]
        Let's do four more rounds, only if it feels good.
        [breathe in 4 hold 7 out 8 x4]
        [bell]
        That's it. Let your breath return to its own pace. Let your shoulders drop, your jaw soften, your hands rest.
        [pause 15s]
        You can come back to this rhythm any time tonight, quietly in your head. In for four, hold for seven, out for eight.
        [pause 20s]
        Sleep well.
        [fade out]
        """
    )

    public static let morning = SleepGuide(
        key: morningKey, title: "Morning wake-up", kind: .morning, ambience: .forest, durationMinutes: 4,
        script: """
        Good morning. Before you reach for your phone, give yourself these few minutes.
        [pause 3s]
        Stay where you are for a moment. Notice the light in the room, the sounds around you, the air on your face.
        [pause 8s]
        Take a long, full breath in, and let it out with a sigh.
        [breathe in 4 out 4 x5]
        Now wake your body up gently. Wiggle your toes and your fingers. Make small circles with your ankles and your wrists.
        [pause 15s]
        Stretch your arms above your head, as long as you can, and point your toes. Hold the stretch. And let go.
        [pause 10s]
        Pull one knee towards your chest, then the other. Roll your head slowly from side to side.
        [pause 15s]
        When you're ready, sit up on the edge of the bed and put both feet on the floor. Feel the ground under you.
        [pause 8s]
        Three quick, bright breaths to switch on your energy. In through the nose, out through the mouth.
        [breathe in 2 out 2 x3]
        Here is the most useful thing you can do this morning: get daylight into your eyes. Open the curtains, step out onto the balcony, or take a short walk outside. Ten to thirty minutes of morning light tell your body clock that the day has begun, and help you feel sleepy on time tonight.
        [pause 3s]
        Drink a glass of water, too. Your body has gone all night without one.
        [pause 3s]
        And think of one small thing you are looking forward to today.
        [pause 10s]
        That's it. Have a good day.
        [bell]
        [fade out 10s]
        """
    )

    public static let windDown = SleepGuide(
        key: windDownKey, title: "Gentle wind-down", kind: .windDown, ambience: .rain, durationMinutes: 7,
        script: """
        This is your time to let the day go. You have done enough for today. Whatever is unfinished can wait until tomorrow.
        [pause 4s]
        Make yourself comfortable. Dim the lights if you haven't already, and put your phone face down while this guide plays.
        [pause 6s]
        Let's begin with a few slow breaths, a little longer out than in. Breathing out slowly is one of the quickest ways to tell your body it is safe to rest.
        [breathe in 4 out 6 x6]
        Good. Now let your breath go back to its own rhythm.
        [pause 10s]
        Think back over your day, without judging it. Like watching a film from far away. The morning. The middle of the day. This evening.
        [pause 20s]
        If there is something you still need to do, imagine writing it on a note and leaving it on the table for tomorrow. It's safe there. You don't have to carry it tonight.
        [pause 20s]
        Now notice where you still hold some tension. Often it's the forehead, the jaw or the shoulders.
        [pause 8s]
        Breathe in, and as you breathe out, let that place soften, just a little.
        [pause 15s]
        Once more. Breathe in, and let go.
        [pause 15s]
        Let your hands become heavy. Let your arms and your legs become heavy. You are not going anywhere now.
        [pause 20s]
        Think of three small things from today that were good. A taste, a kind word, a moment of quiet. Stay with each one for a breath or two.
        [pause 30s]
        Ending the day on something good makes it easier to let go.
        [pause 10s]
        When you're ready, go to bed, and keep the lights low on the way. And if you are already in bed, let the sound of the rain carry you.
        [pause 30s]
        Good night.
        [fade out 30s]
        """
    )
}
