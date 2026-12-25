import SwiftUI

@main
struct MuneApp: App {
    @State private var app = AppRuntime.shared

    var body: some Scene {
        WindowGroup {
            MainShellView(app: app)
                .onOpenURL { url in
                    app.handleIncomingFileUrl(url)
                }
        }
    }
}
