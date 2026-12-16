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
