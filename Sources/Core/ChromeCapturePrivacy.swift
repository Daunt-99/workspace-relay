import Foundation

/// Runs in the Chrome capture AppleScript, so excluded rows are never returned
/// from the adapter. Swift's CaptureBlocklist separately filters before scoring,
/// storage and restore as a second layer.
public enum ChromeCapturePrivacy {
    public static func filterScript(blockedDomains: Set<String>) -> String {
        let rules = blockedDomains.sorted().filter {
            !$0.isEmpty && !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        }.map { value in
            "\"" + value.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }.joined(separator: ", ")
        return """
        use framework "Foundation"
        use scripting additions

        on allowedTabURL(addressText)
            set parsedURL to (current application's NSURLComponents's componentsWithString:addressText)
            if parsedURL is missing value then return false
            set urlScheme to parsedURL's |scheme|()
            if urlScheme is missing value then return false
            set schemeText to urlScheme as text
            ignoring case
                if schemeText is not "http" and schemeText is not "https" then return false
            end ignoring
            if (parsedURL's |user|()) is not missing value then return false
            if (parsedURL's |password|()) is not missing value then return false
            set rawHost to parsedURL's |host|()
            if rawHost is missing value then return false
            set dotCharacters to (current application's NSCharacterSet's characterSetWithCharactersInString:".")
            set hostText to (rawHost's stringByTrimmingCharactersInSet:dotCharacters) as text
            if hostText is "" then return false
            repeat with blockedRule in {\(rules)}
                set ruleText to blockedRule as text
                ignoring case
                    if hostText is ruleText or hostText ends with ("." & ruleText) then return false
                end ignoring
            end repeat
            return true
        end allowedTabURL
        """
    }
}
