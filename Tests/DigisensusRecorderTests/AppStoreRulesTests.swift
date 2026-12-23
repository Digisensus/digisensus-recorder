import Foundation
import Testing
@testable import DigisensusRecorder

@Suite(.serialized)
@MainActor
struct AppStoreRulesTests {
    @Test func theAppStoreVersionAsksAboutStatisticsAndHasNoInviteCodesOrUpdater() {
        #expect(AppDistribution.appStore.asksAboutStatistics)
        #expect(!AppDistribution.appStore.offersInvites)
        #expect(!AppDistribution.appStore.updatesItself)
        #expect(!AppDistribution.direct.asksAboutStatistics)
        #expect(AppDistribution.direct.offersInvites)
    }

    @Test func nothingIsAnsweredForThePerson() {
        let flow = OnboardingFlow()
        #expect(flow.answers.isEmpty)
        #expect(OnboardingFlow.questions.prefix(2) == [.autoRecord, .openAtLogin])
        #expect(OnboardingFlow.questions.contains(.statistics) == AppDistribution.current.asksAboutStatistics)
        #expect(UsageStatistics.isSharedAtFirst == !AppDistribution.current.asksAboutStatistics)
    }

    @Test func eachQuestionHasAPageAndAnAnswerMovesOn() {
        let flow = OnboardingFlow()
        flow.step = OnboardingFlow.stepCount - 1 - OnboardingFlow.questions.count
        for (index, question) in OnboardingFlow.questions.enumerated() {
            #expect(flow.question == question)
            flow.answer(question, index == 0)
        }
        #expect(flow.question == nil)
        #expect(flow.step == OnboardingFlow.stepCount - 1)
        #expect(flow.answers[.autoRecord] == true)
        #expect(flow.answers[.openAtLogin] == false)
    }

    @Test func statisticsOfTheAppStoreVersionCarryNoIdentifier() {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: UsageStatistics.sharingKey)
        defer { defaults.set(saved, forKey: UsageStatistics.sharingKey) }
        defaults.set(true, forKey: UsageStatistics.sharingKey)
        var request = URLRequest(url: URL(string: "https://recorder.example/v1/messages")!)
        UsageStatistics.tag(&request, launch: true)
        #expect(request.value(forHTTPHeaderField: "X-App-Model") != nil)
        #expect((request.value(forHTTPHeaderField: "X-Device-ID") == nil) == AppDistribution.current.asksAboutStatistics)
    }
}
