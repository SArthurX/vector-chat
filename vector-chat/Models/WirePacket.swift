import Foundation

enum WirePacket: Codable, Equatable, Sendable {
    case discoveryToken(Data)
    case profile(UserProfile)
    case stealthState(isStealth: Bool)
    case chatMessage(ChatMessage)
    case chatAck(messageID: UUID)

    func encode() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) throws -> WirePacket {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(WirePacket.self, from: data)
    }
}
