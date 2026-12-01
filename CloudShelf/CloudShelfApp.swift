import SwiftUI
import FirebaseCore

@main
struct CloudShelfApp: App {
    @StateObject private var auth: AuthService

    init() {
        FirebaseApp.configure()
        _auth = StateObject(wrappedValue: AuthService())
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if auth.user != nil {
                    NavigationStack {
                        ExplorerView(folderId: nil, title: "CloudShelf")
                    }
                } else {
                    AuthView()
                }
            }
            .environmentObject(auth)
        }
    }
}
