import SwiftUI

@main
struct VectorChatApp: App {
    var body: some Scene {
        WindowGroup {
            RootHUDView()
                .preferredColorScheme(.dark)
        }
    }
}
