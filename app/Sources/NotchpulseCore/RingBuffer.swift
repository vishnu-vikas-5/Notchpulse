import Foundation

/// A fixed-capacity buffer that overwrites the oldest element, so long-running
/// history (temperature, CPU) never grows memory.
public struct RingBuffer<Element>: Sequence {
    private var storage: [Element?]
    private var head = 0          // index of the oldest element
    public private(set) var count = 0
    public let capacity: Int

    public init(capacity: Int) {
        precondition(capacity > 0)
        self.capacity = capacity
        storage = Array(repeating: nil, count: capacity)
    }

    public mutating func append(_ element: Element) {
        let tail = (head + count) % capacity
        storage[tail] = element
        if count == capacity {
            head = (head + 1) % capacity
        } else {
            count += 1
        }
    }

    /// Removes elements from the oldest end while `shouldRemove` returns true.
    public mutating func removeOldest(while shouldRemove: (Element) -> Bool) {
        while count > 0, let first = storage[head], shouldRemove(first) {
            storage[head] = nil
            head = (head + 1) % capacity
            count -= 1
        }
    }

    public mutating func removeAll() {
        storage = Array(repeating: nil, count: capacity)
        head = 0
        count = 0
    }

    public var last: Element? {
        count == 0 ? nil : storage[(head + count - 1) % capacity]
    }

    public var elements: [Element] { Array(self) }

    public func makeIterator() -> AnyIterator<Element> {
        var i = 0
        return AnyIterator {
            guard i < count else { return nil }
            defer { i += 1 }
            return storage[(head + i) % capacity]
        }
    }
}
