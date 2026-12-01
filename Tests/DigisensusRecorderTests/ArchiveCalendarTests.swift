import Foundation
import Testing
@testable import DigisensusRecorder

struct ArchiveCalendarTests {
    private func symbols(_ language: String, firstWeekday: Int = 2) -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: language)
        calendar.firstWeekday = firstWeekday
        return ArchiveCalendar.weekdaySymbols(in: calendar)
    }

    @Test func everyLanguageNamesSevenDifferentWeekdays() {
        for code in AppLanguage.codes {
            let named = symbols(code)
            #expect(Set(named).count == 7, "\(code): \(named)")
            #expect(named.allSatisfy { !$0.isEmpty && $0.count <= 3 }, "\(code): \(named)")
        }
    }

    @Test func weekdaysStartOnTheCalendarsFirstDay() {
        #expect(symbols("en") == ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"])
        #expect(symbols("en", firstWeekday: 1) == ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"])
        #expect(symbols("lt") == ["pr", "an", "tr", "kt", "pn", "št", "sk"])
    }

    @Test func languagesWhoseTwoLetterNamesRepeatUseTheirOwnShortForms() {
        #expect(symbols("he") == ["ב׳", "ג׳", "ד׳", "ה׳", "ו׳", "ש׳", "א׳"])
        #expect(symbols("ar") == ["ن", "ث", "ر", "خ", "ج", "س", "ح"])
        #expect(symbols("vi") == ["T2", "T3", "T4", "T5", "T6", "T7", "CN"])
        #expect(symbols("pt-BR") == ["seg", "ter", "qua", "qui", "sex", "sáb", "dom"])
        #expect(symbols("id") == ["Sen", "Sel", "Rab", "Kam", "Jum", "Sab", "Min"])
    }
}
