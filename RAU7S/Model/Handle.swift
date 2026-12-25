import Foundation

func normalizedHandle(_ raw: String) -> String {
    var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if value.hasPrefix("@") { value.removeFirst() }
    return value
}

func validCloudHandle(_ name: String) -> Bool {
    // The normalized handle is used directly as a Firestore document ID.
    guard (1...30).contains(name.count), name != ".", name != "..",
          !(name.count >= 4 && name.hasPrefix("__") && name.hasSuffix("__")) else {
        return false
    }
    let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789._")
    return name.unicodeScalars.allSatisfy(allowed.contains)
}

/// A nick made of a name: plain letters, a dot between the words.
func suggestedHandle(_ name: String) -> String {
    let plain = name.lowercased().replacingOccurrences(of: "ł", with: "l").folding(options: .diacriticInsensitive, locale: nil)
    let words = plain.split(whereSeparator: { $0.isWhitespace || $0 == "-" })
        .map { $0.filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) } }.filter { !$0.isEmpty }
    let handle = String(words.joined(separator: ".").prefix(26))
    return handle.hasSuffix(".") ? String(handle.dropLast()) : handle
}
