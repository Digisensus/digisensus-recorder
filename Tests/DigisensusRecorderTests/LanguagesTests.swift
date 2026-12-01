import Foundation
import Testing
@testable import DigisensusRecorder

struct LanguagesTests {
    private let english = Locale(identifier: "en")

    @Test func hundredLanguagesEachListedOnce() {
        #expect(Languages.codes.count == 100)
        #expect(Set(Languages.codes).count == 100)
        #expect(Set(Languages.english.map(\.value)).count == 100)
        #expect(Languages.englishName(of: "lt") == "Lithuanian")
        #expect(Languages.englishName(of: "yue") == "Cantonese")
        #expect(Languages.englishName(of: "xx") == nil)
        for code in ["en", "lt", "lv", "et", "pl", "de", "fr", "es", "it", "nl", "sv", "fi", "uk", "ru"] {
            #expect(Languages.codes.contains(code))
        }
    }

    @Test func listIsSortedByTheNameShown() {
        let shown = Languages.all(in: english)
        #expect(shown.count == 100)
        #expect(shown.first == .init(code: "af", name: "Afrikaans"))
        #expect(shown.last == .init(code: "yo", name: "Yoruba"))
        let names = shown.map(\.name)
        #expect(names == names.sorted { $0.compare($1, options: .caseInsensitive, range: nil, locale: english) == .orderedAscending })

        let lithuanian = Languages.all(in: Locale(identifier: "lt"))
        #expect(lithuanian.first { $0.code == "de" }?.name == "Vokiečių")
        #expect(lithuanian.map(\.code) != shown.map(\.code))
    }

    @Test func pickerStartsWithAutomaticDetectionAndKeepsAnUnlistedChoice() {
        let choices = Languages.choices(including: "", in: english)
        #expect(choices.count == 101)
        #expect(choices.first?.code == "")
        #expect(choices.dropFirst().map(\.code) == Languages.all(in: english).map(\.code))
        #expect(Languages.choices(including: "lt", in: english).count == 101)
        #expect(Languages.choices(including: "xx", in: english).contains(.init(code: "xx", name: "xx")))
    }

    @Test func namesFallBackToEnglishAndThenToTheCode() {
        #expect(Languages.name(of: "lt", in: english, localized: { _ in nil }) == "Lithuanian")
        #expect(Languages.name(of: "jw", in: english, localized: { _ in "" }) == "Javanese")
        #expect(Languages.name(of: "haw", in: english, localized: { $0 }) == "Hawaiian")
        #expect(Languages.name(of: "xx", in: english, localized: { _ in nil }) == "xx")
        #expect(Languages.name(of: "fr", in: Locale(identifier: "fr"), localized: { _ in "français" }) == "Français")
        #expect(Languages.name(of: "de", in: english) == "German")
    }
}
