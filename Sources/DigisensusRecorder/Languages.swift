import Foundation

enum Languages {
    struct Choice: Equatable {
        let code: String
        let name: String
    }

    static let english: KeyValuePairs<String, String> = [
        "af": "Afrikaans", "sq": "Albanian", "am": "Amharic", "ar": "Arabic", "hy": "Armenian", "as": "Assamese",
        "az": "Azerbaijani", "ba": "Bashkir", "eu": "Basque", "be": "Belarusian", "bn": "Bengali", "bs": "Bosnian",
        "br": "Breton", "bg": "Bulgarian", "my": "Burmese", "yue": "Cantonese", "ca": "Catalan", "zh": "Chinese",
        "hr": "Croatian", "cs": "Czech", "da": "Danish", "nl": "Dutch", "en": "English", "et": "Estonian",
        "fo": "Faroese", "fi": "Finnish", "fr": "French", "gl": "Galician", "ka": "Georgian", "de": "German",
        "el": "Greek", "gu": "Gujarati", "ht": "Haitian Creole", "ha": "Hausa", "haw": "Hawaiian", "he": "Hebrew",
        "hi": "Hindi", "hu": "Hungarian", "is": "Icelandic", "id": "Indonesian", "it": "Italian", "ja": "Japanese",
        "jw": "Javanese", "kn": "Kannada", "kk": "Kazakh", "km": "Khmer", "ko": "Korean", "lo": "Lao",
        "la": "Latin", "lv": "Latvian", "ln": "Lingala", "lt": "Lithuanian", "lb": "Luxembourgish", "mk": "Macedonian",
        "mg": "Malagasy", "ms": "Malay", "ml": "Malayalam", "mt": "Maltese", "mi": "Maori", "mr": "Marathi",
        "mn": "Mongolian", "ne": "Nepali", "no": "Norwegian", "nn": "Norwegian Nynorsk", "oc": "Occitan", "ps": "Pashto",
        "fa": "Persian", "pl": "Polish", "pt": "Portuguese", "pa": "Punjabi", "ro": "Romanian", "ru": "Russian",
        "sa": "Sanskrit", "sr": "Serbian", "sn": "Shona", "sd": "Sindhi", "si": "Sinhala", "sk": "Slovak",
        "sl": "Slovenian", "so": "Somali", "es": "Spanish", "su": "Sundanese", "sw": "Swahili", "sv": "Swedish",
        "tl": "Tagalog", "tg": "Tajik", "ta": "Tamil", "tt": "Tatar", "te": "Telugu", "th": "Thai",
        "bo": "Tibetan", "tr": "Turkish", "tk": "Turkmen", "uk": "Ukrainian", "ur": "Urdu", "uz": "Uzbek",
        "vi": "Vietnamese", "cy": "Welsh", "yi": "Yiddish", "yo": "Yoruba",
    ]

    static let codes = english.map(\.key)

    static func englishName(of code: String) -> String? {
        english.first { $0.key == code }?.value
    }

    static func name(of code: String, in locale: Locale = .current) -> String {
        name(of: code, in: locale, localized: locale.localizedString(forLanguageCode:))
    }

    static func name(of code: String, in locale: Locale, localized: (String) -> String?) -> String {
        guard let name = localized(code), !name.isEmpty, name != code else { return englishName(of: code) ?? code }
        return name.prefix(1).capitalized(with: locale) + name.dropFirst()
    }

    static func all(in locale: Locale = .current) -> [Choice] {
        sorted(codes, in: locale)
    }

    static func choices(including current: String, in locale: Locale = .current) -> [Choice] {
        let listed = current.isEmpty || codes.contains(current) ? codes : codes + [current]
        return [Choice(code: "", name: String(localized: "Detect automatically"))] + sorted(listed, in: locale)
    }

    private static func sorted(_ codes: [String], in locale: Locale) -> [Choice] {
        codes.map { Choice(code: $0, name: name(of: $0, in: locale)) }
            .sorted { $0.name.compare($1.name, options: .caseInsensitive, range: nil, locale: locale) == .orderedAscending }
    }
}
