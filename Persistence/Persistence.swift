import CoreData
import os.log

struct PersistenceController {
    static let shared = PersistenceController()

    private static let logger = Logger(subsystem: "com.BenReeve.Lact8", category: "Persistence")

    let container: NSPersistentContainer

    /// Indicates whether persistence loaded successfully
    private(set) var loadError: Error?

    /// Whether the persistence store loaded successfully
    var isLoaded: Bool { loadError == nil }

    /// Loaded once so every container shares the same entity descriptions.
    private static let model: NSManagedObjectModel = {
        guard let url = Bundle.main.url(forResource: "Lact8", withExtension: "momd"),
              let model = NSManagedObjectModel(contentsOf: url) else {
            fatalError("Lact8 data model is missing from the app bundle")
        }
        return model
    }()

    init(inMemory: Bool = false) {
        container = NSPersistentContainer(name: "Lact8", managedObjectModel: Self.model)

        if inMemory {
            container.persistentStoreDescriptions.first?.url = URL(fileURLWithPath: "/dev/null")
        }

        var loadError: Error?

        container.loadPersistentStores { storeDescription, error in
            if let error = error {
                Self.logger.error("Failed to load persistent store: \(error.localizedDescription)")
                loadError = error

                // Leave the store exactly where it is. The failure may be temporary (for
                // example the phone is still locked), and the app shows an error screen
                // rather than an empty history.
            }
        }

        self.loadError = loadError
        container.viewContext.automaticallyMergesChangesFromParent = true
        if loadError == nil {
            TestStore.repairDuplicateIDs(in: container.viewContext)
        }
    }

    // MARK: - Save Context

    func save() throws {
        let context = container.viewContext
        if context.hasChanges {
            do {
                try context.save()
            } catch {
                Self.logger.error("Failed to save context: \(error.localizedDescription)")
                throw Lact8Error.persistenceSaveFailed(underlying: error)
            }
        }
    }

    // MARK: - Convenience Methods

    func deleteTest(_ entity: TestEntity) throws {
        let context = container.viewContext
        context.delete(entity)
        try save()
    }
}
