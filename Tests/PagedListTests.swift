import Foundation

private struct Row: Identifiable {
    let id: Int
}

@main
struct PagedListTests {
    static func main() {
        var list = PagedList<Row, Int>()
        // The higher the number, the newer the row.
        func rows(_ ids: Int...) -> [Row] { ids.map(Row.init) }
        func now(_ ids: [Row], full: Bool = true) {
            list.follow(ids, full: full, last: ids.last?.id) { Date(timeIntervalSince1970: Double($0.id)) }
        }
        now(rows(9, 8, 7))
        precondition(list.more && list.cursor == 7)
        list.append(rows(6, 5, 4), full: true, last: 4)
        precondition(list.items.map(\.id) == [9, 8, 7, 6, 5, 4] && list.cursor == 4)
        // A new one pushes the oldest out of the live part; it stays in the list.
        now(rows(10, 9, 8))
        precondition(list.items.map(\.id) == [10, 9, 8, 7, 6, 5, 4] && list.cursor == 4 && list.more)
        // One from the middle is deleted, and an older one moves up.
        now(rows(10, 8, 7))
        precondition(list.items.map(\.id) == [10, 8, 7, 6, 5, 4])
        list.remove(5)
        list.append(rows(4, 3), full: false, last: 3)
        precondition(list.items.map(\.id) == [10, 8, 7, 6, 4, 3] && !list.more)
        // After a long absence nothing fits together any more.
        now(rows(30, 29, 28))
        precondition(list.items.map(\.id) == [30, 29, 28] && list.more && list.cursor == 28)
        // A short list is all there is.
        now(rows(30), full: false)
        precondition(list.items.map(\.id) == [30] && !list.more)
        print("Paged list tests passed")
    }
}
