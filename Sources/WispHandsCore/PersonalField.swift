import Foundation

/// Tells by its name whether a field asks for a personal detail, such as an email or home address. Errs on the side of no:
/// this only decides whether handing in a form is worth a question.
enum PersonalField {
    /// `isInPage`: in a web page. "Name" alone is a person's name there, but mostly a file's anywhere else.
    static func isAsked(by name: String, isInPage: Bool) -> Bool {
        let words = plainWords(name)
        let line = " " + words.joined(separator: " ") + " "
        if isInPage, words.count == 1, onlyNames.contains(words[0]) { return true }
        return phrases.contains { line.contains(" \($0) ") } || chinese.contains(where: name.contains)
    }

    /// Lowercase, without accents and punctuation: "E-Mail-Adresse *" is "e mail adresse".
    private static func plainWords(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en"))
            .replacingOccurrences(of: "ß", with: "ss")
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    private static let onlyNames: Set<String> = ["name", "nom", "nombre"]

    /// English, then German, French and Spanish, without accents.
    private static let phrases = [
        "email", "e mail", "phone", "telephone", "mobile", "address", "street", "city", "zip", "zip code", "postcode",
        "postal code", "first name", "last name", "full name", "your name", "surname", "birthday", "date of birth",
        "social security", "ssn", "passport", "iban", "card number", "account number",
        "telefon", "telefonnummer", "handynummer", "adresse", "anschrift", "strasse", "hausnummer", "plz", "postleitzahl",
        "wohnort", "vorname", "nachname", "geburtsdatum", "kartennummer", "kontonummer",
        "courriel", "code postal", "ville", "rue", "prenom", "nom de famille", "date de naissance", "numero de carte",
        "correo", "telefono", "movil", "direccion", "calle", "ciudad", "codigo postal", "apellido", "apellidos",
        "fecha de nacimiento", "dni", "numero de tarjeta",
    ]

    private static let chinese = [
        "邮箱", "郵箱", "邮件地址", "电话", "電話", "手机", "手機", "地址", "姓名", "生日", "身份证", "身份證", "卡号",
    ]
}
