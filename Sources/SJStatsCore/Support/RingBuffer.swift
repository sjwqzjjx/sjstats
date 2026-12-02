/// 固定容量的历史序列（值语义）。超出容量时丢弃最旧的元素。
public struct RingBuffer<Element: Sendable>: Sendable {
    public let capacity: Int
    public private(set) var elements: [Element]

    public init(capacity: Int, elements: [Element] = []) {
        precondition(capacity > 0, "capacity 必须大于 0")
        self.capacity = capacity
        self.elements = Array(elements.suffix(capacity))
    }

    /// 返回追加新元素后的新序列，原序列不变。
    public func appending(_ element: Element) -> RingBuffer {
        RingBuffer(capacity: capacity, elements: elements + [element])
    }

    public var last: Element? { elements.last }
    public var count: Int { elements.count }
}

extension RingBuffer: Equatable where Element: Equatable {}
