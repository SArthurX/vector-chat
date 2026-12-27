import Foundation

struct ChatMessage: Identifiable, Codable, Equatable, Sendable {
    enum DeliveryState: String, Codable, Equatable, Sendable {
        case sending
        case delivered
        case failed
    }

    let id: UUID
    let senderID: String
    let recipientID: String
    let text: String
    let timestamp: Date
    var deliveryState: DeliveryState

    init(
        id: UUID = UUID(),
        senderID: String,
        recipientID: String,
        text: String,
        timestamp: Date = Date(),
        deliveryState: DeliveryState = .sending
    ) {
        self.id = id
        self.senderID = senderID
        self.recipientID = recipientID
        self.text = text
        self.timestamp = timestamp
        self.deliveryState = deliveryState
    }
}
