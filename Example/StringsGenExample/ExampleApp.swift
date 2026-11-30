import StringsGen
import StringsGenCrowdin
import SwiftUI

@main
struct ExampleApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .stringsGenEnvironment()
                .task {
                    _ = try? await StringsStore.shared.update(from: ExampleApp.crowdin)
                }
        }
    }

    static let crowdin = CrowdinProvider(distributionHash: LocalSettings.crowdinDistributionHash)
}
