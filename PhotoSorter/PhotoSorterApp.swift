import SwiftUI

@main
struct PhotoSorterApp: App {
    @StateObject private var library = PhotoLibraryManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(library)
        }
    }
}
