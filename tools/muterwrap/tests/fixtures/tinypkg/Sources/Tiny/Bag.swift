// Same shape as TVDevice.removeManual: Muter 16 emits a schema for the
// removed side effect but silently drops the one for `==` in the closure.
public struct Bag {
    public private(set) var items: [Int]

    public init(_ items: [Int]) {
        self.items = items
    }

    public mutating func remove(_ x: Int) {
        items.removeAll { $0 == x }
    }
}
