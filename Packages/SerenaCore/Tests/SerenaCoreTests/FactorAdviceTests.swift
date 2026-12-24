import Foundation
import Testing
@testable import SerenaCore

@Suite("Factor advice")
struct FactorAdviceTests {
    @Test func everyQuestionAndStandardFactorHasAdvice() {
        for question in BuddyQuestions.bank {
            #expect(FactorAdvice.of(question.factor) != nil, "\(question.id)")
            #expect(FactorAdvice.of(.tag(question.id)) != nil, "\(question.id)")
            // A flag and the tag it covers share one step.
            #expect(FactorAdvice.key(for: question.factor) == question.id)
        }
        for factor in InsightFactor.standard {
            #expect(FactorAdvice.of(factor) != nil, "\(factor.id)")
        }
        #expect(FactorAdvice.key(for: .above(.caffeineMg, 100)) == "caffeine_late")
        #expect(FactorAdvice.key(for: .atLeast(.exerciseMinutes, 30)) == "exercise")
        #expect(FactorAdvice.key(for: .flag(.workout)) == "exercise")
        #expect(FactorAdvice.key(for: .above(.steps, 10_000)) == "steps")
        #expect(FactorAdvice.key(for: .atLeast(.daylightMinutes, 30)) == "daylight")
        #expect(FactorAdvice.key(for: .flag(.meditation)) == "meditation")
        #expect(FactorAdvice.key(for: .tag("meditated")) == "meditation")
        // A tag without a step has no advice.
        #expect(FactorAdvice.of(.tag("reading")) == nil)
        #expect(FactorAdvice.key(for: .tag("travel")) == nil)
    }

    @Test func stepsFitTheDirectionAndUseBuiltInHabits() {
        #expect(Set(FactorAdvice.all.map(\.key)).count == FactorAdvice.all.count)
        for advice in FactorAdvice.all {
            if let habit = advice.habitID { #expect(HabitCatalog.builtIn(habit) != nil, "\(advice.key)") }
            #expect(!advice.text.contains("!"), "\(advice.key)")
            #expect(BuddyCopy.isCalmForEvening(advice.text), "\(advice.key)")
            #expect(!advice.levers.isEmpty)
            #expect(advice.matches(isPositive: advice.helpful))
            #expect(!advice.matches(isPositive: !advice.helpful))
        }
        #expect(FactorAdvice.named("alcohol")?.habitID == "no_alcohol")
        #expect(FactorAdvice.named("alcohol")?.helpful == false)
        #expect(FactorAdvice.named("daylight")?.helpful == true)
        #expect(FactorAdvice.named("stress")?.text == FactorAdvice.named("worry")?.text)
        #expect(FactorAdvice.named("caffeine_late")?.text == "Letzter Kaffee oder Tee mit Koffein vor 14 Uhr.")
    }
}
