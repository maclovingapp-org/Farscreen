import Foundation

/// Matches the Mac's keyboard input source to a Windows keyboard layout ID (KLID), so keys sent as
/// scancodes type the same characters on the remote computer.
public enum KeyboardLayouts {
    /// TIS input source IDs (`com.apple.keylayout.…`) to Windows KLIDs.
    static let table: [String: UInt32] = [
        "US": 0x0409, "USExtended": 0x0409, "ABC": 0x0409, "USInternational-PC": 0x0002_0409, "ABC-QWERTZ": 0x0407,
        "Dvorak": 0x0001_0409, "Dvorak-Left": 0x0003_0409, "Dvorak-Right": 0x0004_0409, "Colemak": 0x0409,
        "British": 0x0809, "British-PC": 0x0809, "Irish": 0x1809, "Australian": 0x0409,
        "Canadian": 0x1009, "Canadian-CSA": 0x1009, "CanadianFrench-PC": 0x0C0C,
        "German": 0x0407, "Austrian": 0x0407, "SwissGerman": 0x0807, "SwissFrench": 0x100C,
        "French": 0x040C, "French-PC": 0x040C, "French-numerical": 0x040C, "Belgian": 0x080C,
        "Spanish": 0x040A, "Spanish-ISO": 0x040A, "LatinAmerican": 0x080A,
        "Italian": 0x0410, "Italian-Pro": 0x0410, "Portuguese": 0x0816, "Brazilian": 0x0416, "Brazilian-ABNT2": 0x0001_0416,
        "Dutch": 0x0413, "Danish": 0x0406, "Norwegian": 0x0414, "NorwegianExtended": 0x0414, "Swedish": 0x041D,
        "Swedish-Pro": 0x041D, "Finnish": 0x040B, "FinnishExtended": 0x040B, "Icelandic": 0x040F,
        "Polish": 0x0001_0415, "PolishPro": 0x0415, "Czech": 0x0405, "Czech-QWERTY": 0x0001_0405, "Slovak": 0x041B,
        "Hungarian": 0x040E, "Slovenian": 0x0424, "Croatian": 0x041A, "Romanian": 0x0418, "Estonian": 0x0425,
        "Latvian": 0x0426, "Lithuanian": 0x0427, "Turkish": 0x041F, "Turkish-QWERTY-PC": 0x041F,
        "Russian": 0x0419, "Russian-PC": 0x0419, "RussianWin": 0x0419, "Ukrainian": 0x0422, "Ukrainian-PC": 0x0422,
        "Greek": 0x0408, "Hebrew": 0x040D, "Arabic": 0x0401, "Korean": 0x0412,
    ]

    /// The KLID for an input source ID, or US English when there's no good match.
    public static func windowsLayoutID(forInputSource id: String) -> UInt32 {
        let prefix = "com.apple.keylayout."
        if id.hasPrefix(prefix), let klid = table[String(id.dropFirst(prefix.count))] { return klid }
        if id.contains("Japanese") || id.contains("Kotoeri") { return 0xE001_0411 }
        if id.contains("Korean") { return 0x0412 }
        return 0x0409
    }
}
