// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Character data for the layouts. Kept as plain data so another language is another table.
public enum KeyboardData {
    public static let lettersEN: [[String]] = [
        "qwertyuiop".map(String.init), "asdfghjkl".map(String.init), "zxcvbnm".map(String.init),
    ]
    public static let numberRow = "1234567890".map(String.init)

    /// iPhone "123" page.
    public static let numbersPage: [[String]] = [
        "-/:;()$&@\"".map(String.init), [".", ",", "?", "!", "'"],
    ]
    /// iPhone "#+=" page (the third level).
    public static let symbolsPage: [[String]] = [
        ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="], ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"], [".", ",", "?", "!", "'"],
    ]
    /// Developer page: brackets, operators, shell and regex characters.
    public static let developerPage: [[String]] = [
        ["{", "}", "[", "]", "(", ")", "<", ">", "/", "\\"], ["=", "+", "-", "*", "%", "&", "|", "^", "~", "`"],
        ["!", "?", "@", "#", "$", "_", ";", ":", "'", "\""],
    ]
    public static let developerChords: [String] = ["->", "=>", "::", "!=", "==", "&&", "||", "...", "//", "</"]

    /// Long-press alternates (accents, currency, typographic punctuation).
    public static let alternates: [String: [String]] = [
        "a": ["à", "á", "â", "ä", "æ", "ã", "å", "ā"], "e": ["è", "é", "ê", "ë", "ē", "ė", "ę"],
        "i": ["î", "ï", "í", "ī", "į", "ì"], "o": ["ô", "ö", "ò", "ó", "œ", "ø", "ō", "õ"],
        "u": ["û", "ü", "ù", "ú", "ū"], "y": ["ÿ", "ý"], "c": ["ç", "ć", "č"], "n": ["ñ", "ń"],
        "s": ["ß", "ś", "š"], "z": ["ž", "ź", "ż"], "l": ["ł"], "d": ["đ"], "g": ["ğ"],
        "0": ["°"], "-": ["–", "—", "•"], "/": ["\\"], "$": ["¢", "€", "£", "¥", "₩", "₽"], "&": ["§"],
        "\"": ["“", "”", "„", "«", "»"], "'": ["‘", "’", "`"], ".": ["…"], "?": ["¿"], "!": ["¡"], "%": ["‰"],
        "=": ["≠", "≈"], "+": ["±"],
    ]
}
