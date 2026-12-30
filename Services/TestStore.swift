import CoreData
import os.log

extension TestEntity {
    /// The full test stored in this record's JSON payload.
    var decodedTest: LactateTest? {
        guard let data = testData else { return nil }
        return try? JSONDecoder().decode(LactateTest.self, from: data)
    }
}

/// Reads and writes tests in Core Data.
enum TestStore {
    private static let logger = Logger(subsystem: "com.BenReeve.Lact8", category: "TestStore")

    /// Saves a test, replacing any existing record with the same id.
    @discardableResult
    static func save(_ test: LactateTest, in context: NSManagedObjectContext) throws -> TestEntity {
        // Encode before touching the record, so a failure cannot leave it half updated.
        let payload = try JSONEncoder().encode(test)
        let entity = try existingEntity(for: test.id, in: context) ?? TestEntity(context: context)
        entity.testId = test.id
        entity.testDate = test.testDate
        entity.testType = test.testType.rawValue
        entity.lt1Intensity = test.lt1Intensity ?? 0
        entity.lt1HeartRate = Int32(clamping: test.lt1HeartRate ?? 0)
        entity.lt2Intensity = test.lt2Intensity ?? 0
        entity.lt2HeartRate = Int32(clamping: test.lt2HeartRate ?? 0)
        entity.testData = payload

        do {
            try context.save()
        } catch {
            context.rollback()
            logger.error("Failed to save test: \(error.localizedDescription)")
            throw Lact8Error.persistenceSaveFailed(underlying: error)
        }
        return entity
    }

    static func delete(_ entity: TestEntity, in context: NSManagedObjectContext) throws {
        context.delete(entity)
        do {
            try context.save()
        } catch {
            context.rollback()
            logger.error("Failed to delete test: \(error.localizedDescription)")
            throw Lact8Error.persistenceSaveFailed(underlying: error)
        }
    }

    static func deleteAll(in context: NSManagedObjectContext) throws {
        let request = TestEntity.fetchRequest()
        do {
            for entity in try context.fetch(request) {
                context.delete(entity)
            }
            try context.save()
        } catch {
            context.rollback()
            logger.error("Failed to clear tests: \(error.localizedDescription)")
            throw Lact8Error.persistenceSaveFailed(underlying: error)
        }
    }

    /// Version 1.0 saved a new record on every tap of Save and kept the same id after
    /// "Clear All", so an upgraded store can hold different tests sharing one id. Everything
    /// in 1.2 looks tests up by id, so give each extra record its own. No test is removed.
    @discardableResult
    static func repairDuplicateIDs(in context: NSManagedObjectContext) -> Int {
        let request = TestEntity.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(keyPath: \TestEntity.testDate, ascending: true)]
        guard let entities = try? context.fetch(request) else { return 0 }

        var seen = Set<UUID>()
        var repaired = 0
        for entity in entities {
            if let id = entity.testId, seen.insert(id).inserted { continue }
            let newID = UUID()
            seen.insert(newID)
            entity.testId = newID
            if var test = entity.decodedTest {
                test.id = newID
                if let data = try? JSONEncoder().encode(test) { entity.testData = data }
            }
            repaired += 1
        }
        guard repaired > 0 else { return 0 }
        do {
            try context.save()
            logger.notice("Gave \(repaired) tests sharing an id their own ids")
        } catch {
            context.rollback()
            logger.error("Failed to repair duplicate ids: \(error.localizedDescription)")
            return 0
        }
        return repaired
    }

    static func existingEntity(for id: UUID, in context: NSManagedObjectContext) throws -> TestEntity? {
        let request = TestEntity.fetchRequest()
        request.predicate = NSPredicate(format: "testId == %@", id as CVarArg)
        request.fetchLimit = 1
        return try context.fetch(request).first
    }

    /// The most recent comparable test taken before the given one.
    static func previousTest(before test: LactateTest, among tests: [LactateTest]) -> LactateTest? {
        tests
            .filter {
                $0.id != test.id
                    && $0.testType == test.testType
                    && $0.sportName == test.sportName
                    && $0.unit.dimension == test.unit.dimension
                    && $0.testDate < test.testDate
                    && $0.lt1Intensity != nil
            }
            .max { $0.testDate < $1.testDate }
    }
}

/// Keeps an in-progress test safe if the app is closed mid-session.
enum DraftStore {
    private static let key = "draftTest"

    static func load(from defaults: UserDefaults = .standard) -> LactateTest? {
        guard let data = defaults.data(forKey: key),
              let test = try? JSONDecoder().decode(LactateTest.self, from: data),
              test.hasContent else { return nil }
        return test
    }

    static func save(_ test: LactateTest, to defaults: UserDefaults = .standard) {
        guard test.hasContent, let data = try? JSONEncoder().encode(test) else {
            clear(from: defaults)
            return
        }
        defaults.set(data, forKey: key)
    }

    static func clear(from defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}

/// Realistic example tests so new users can explore the app before their first session.
enum SampleData {
    static func makeTests(now: Date = Date()) -> [LactateTest] {
        func daysAgo(_ days: Int) -> Date {
            Calendar.current.date(byAdding: .day, value: -days, to: now) ?? now
        }

        // Fixed ids make adding the samples twice a no-op rather than a pile of duplicates.
        var nextSample = 0
        func test(_ sport: LactateTest.TestType, unit: IntensityUnit, daysAgo days: Int,
                  intensities: [String], heartRates: [Int], lactates: [Double], notes: String) -> LactateTest {
            nextSample += 1
            let id = UUID(uuidString: "5A3B1E00-0000-4000-8000-00000000000\(nextSample)") ?? UUID()
            var test = LactateTest(id: id, testDate: daysAgo(days), testType: sport)
            test.intensityUnit = unit
            test.stageMinutes = 5
            test.notes = notes
            test.steps = intensities.indices.map { index in
                TestStep(stepNumber: index + 1,
                         intensity: intensities[index],
                         heartRate: String(heartRates[index]),
                         lactate: String(format: "%.1f", lactates[index]))
            }
            test.recalculateThresholds()
            return test
        }

        let paces = ["6:00", "5:27", "5:00", "4:37", "4:17", "4:00", "3:45"]

        return [
            test(.cycling, unit: .watts, daysAgo: 245,
                 intensities: ["120", "150", "180", "210", "240", "270", "300"],
                 heartRates: [108, 119, 131, 143, 155, 166, 176],
                 lactates: [1.1, 1.0, 1.2, 1.8, 2.9, 4.8, 8.1],
                 notes: "Sample data. Start of base block, indoor trainer."),
            test(.cycling, unit: .watts, daysAgo: 168,
                 intensities: ["130", "160", "190", "220", "250", "280", "310"],
                 heartRates: [107, 118, 130, 141, 153, 164, 175],
                 lactates: [1.0, 1.0, 1.1, 1.5, 2.4, 4.1, 7.4],
                 notes: "Sample data. After 10 weeks of mostly easy volume."),
            test(.cycling, unit: .watts, daysAgo: 91,
                 intensities: ["140", "170", "200", "230", "260", "290", "320"],
                 heartRates: [106, 117, 128, 140, 151, 163, 174],
                 lactates: [0.9, 1.0, 1.0, 1.4, 2.0, 3.5, 6.9],
                 notes: "Sample data. Mid-season check."),
            test(.cycling, unit: .watts, daysAgo: 12,
                 intensities: ["150", "180", "210", "240", "270", "300", "330"],
                 heartRates: [105, 116, 127, 138, 150, 162, 173],
                 lactates: [0.9, 0.9, 1.0, 1.5, 2.2, 4.0, 6.8],
                 notes: "Sample data. Felt strong, fan on, 5 min stages."),
            test(.running, unit: .pace, daysAgo: 130,
                 intensities: paces,
                 heartRates: [124, 133, 142, 151, 160, 169, 178],
                 lactates: [1.3, 1.2, 1.6, 2.4, 4.2, 6.0, 8.3],
                 notes: "Sample data. Treadmill at 1% incline."),
            test(.running, unit: .pace, daysAgo: 20,
                 intensities: paces,
                 heartRates: [122, 131, 140, 149, 158, 167, 176],
                 lactates: [1.2, 1.1, 1.3, 1.7, 2.6, 4.3, 7.2],
                 notes: "Sample data. Same treadmill protocol as last time.")
        ]
    }

    static let ids: Set<UUID> = Set(makeTests().map(\.id))

    static func isSample(_ test: LactateTest) -> Bool { ids.contains(test.id) }

    /// Adds any sample that is not already there. Existing ones, edited or not, are left alone.
    static func insert(into context: NSManagedObjectContext) throws {
        for test in makeTests() where try TestStore.existingEntity(for: test.id, in: context) == nil {
            try TestStore.save(test, in: context)
        }
    }

    static func removeAll(from context: NSManagedObjectContext) throws {
        for id in ids {
            if let entity = try TestStore.existingEntity(for: id, in: context) {
                try TestStore.delete(entity, in: context)
            }
        }
    }
}
