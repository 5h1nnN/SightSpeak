import SwiftUI

@main
struct SightSpeakApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 16) {
                Image(systemName: "viewfinder")
                    .font(.system(size: 52))
                Text("目之所言")
                    .font(.largeTitle.bold())
                Text("SightSpeak")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
