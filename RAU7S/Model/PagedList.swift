import Foundation

/// A long list of which only the newest part is followed live; older parts come page by page as somebody scrolls to
/// them. Newest first.
struct PagedList<Item: Identifiable, Cursor> {
    private var live: [Item] = []
    private var earlier: [Item] = []
    private var started = false
    /// Where the next older page begins.
    private(set) var cursor: Cursor?
    private(set) var more = false

    var items: [Item] {
        let here = Set(live.map(\.id))
        return live + earlier.filter { !here.contains($0.id) }
    }

    /// The newest part as it is now. `full` says that it is as long as it was asked for, so older ones may exist.
    mutating func follow(_ rows: [Item], full: Bool, last: Cursor?, date: (Item) -> Date?) {
        let here = Set(rows.map(\.id))
        if !full {
            // Everything there is.
            earlier = []
            started = false
        } else if started, !live.isEmpty, !live.contains(where: { here.contains($0.id) }) {
            // So much is new that something is missing in between: the list begins anew.
            earlier = []
            started = false
        } else if started, let oldest = rows.last.flatMap(date) {
            // What newer ones have pushed out stays. What is missing from the middle has been deleted.
            let known = Set(earlier.map(\.id))
            earlier = live.filter { !here.contains($0.id) && !known.contains($0.id) && (date($0) ?? .distantFuture) <= oldest } + earlier
        }
        if !started {
            started = true
            cursor = last
            more = full
        }
        live = rows
    }

    /// The next older page has come.
    mutating func append(_ rows: [Item], full: Bool, last: Cursor?) {
        let known = Set(items.map(\.id))
        earlier += rows.filter { !known.contains($0.id) }
        cursor = last ?? cursor
        more = full
    }

    /// Nothing older is wanted.
    mutating func close() { more = false }

    mutating func remove(_ id: Item.ID) { earlier.removeAll { $0.id == id } }
}
