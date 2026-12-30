import SwiftUI

@main
struct Lact8App: App {
    let persistenceController = PersistenceController.shared

    var body: some Scene {
        WindowGroup {
            if persistenceController.isLoaded {
                ContentView()
                    .environment(\.managedObjectContext, persistenceController.container.viewContext)
            } else {
                StoreUnavailableView(detail: persistenceController.loadError?.localizedDescription)
            }
        }
    }
}

/// Shown instead of the app when saved tests cannot be opened, so an empty
/// history is never mistaken for lost data.
struct StoreUnavailableView: View {
    let detail: String?

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.system(size: 52))
                .foregroundStyle(.orange)
            Text("Can't open your saved tests")
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
            Text("Nothing has been deleted. Close Lact8 completely and open it again. If this keeps happening, restart your iPhone and make sure it has free storage.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(32)
    }
}
