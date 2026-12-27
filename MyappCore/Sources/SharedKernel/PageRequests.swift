import Foundation





public struct PageRequests<Page> {
    public struct Request {
        public let id: UUID
        public let pages: [Page]
    }

    public private(set) var waiting: Request?

    public init() {}

    @discardableResult
    public mutating func ask(_ pages: [Page]) -> UUID {
        let request = Request(id: UUID(), pages: pages)
        waiting = request
        return request.id
    }


    public mutating func cancel() { waiting = nil }



    public mutating func take(_ id: UUID?) -> [Page]? {
        guard let request = waiting, request.id == id else { return nil }
        waiting = nil
        return request.pages
    }
}
