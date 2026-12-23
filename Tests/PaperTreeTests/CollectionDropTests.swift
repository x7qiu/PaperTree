import Foundation
import Testing

@testable import PaperTreeCore

@Test func onlyOrdinaryCollectionsAreDropTargets() {
  let parent = Folder("Reading")
  let child = Folder("Queue", parent: parent.id)
  let smart = Folder("Queue", rule: Filter())
  var catalog = Catalog()
  catalog.folders = [parent, child, smart]
  #expect(catalog.manualCollection(parent.id) == parent)
  #expect(catalog.manualCollection(child.id) == child)
  #expect(catalog.manualCollection(smart.id) == nil)
  catalog.folders.removeAll { $0.id == child.id }
  #expect(catalog.manualCollection(child.id) == nil)
}

@Test func collectionDropAddsOnlyMissingMembersAndKeepsOtherCollections() {
  let original = UUID(), destination = UUID(), later = UUID()
  var existing = Paper(), fresh = Paper(), trash = Paper()
  let outside = Paper()
  existing.collections = [destination]
  fresh.collections = [original]
  fresh.tags = ["Reading"]
  trash.trashed = true
  let selection: Set<UUID> = [existing.id, fresh.id, trash.id, UUID()]
  let records = [existing.id: existing, fresh.id: fresh, trash.id: trash, outside.id: outside]
  let drop = PaperDrop(.collection(destination), row: existing.id, selection: selection)
  #expect(drop.affectedIDs(in: records) == [fresh.id])
  #expect(PaperDrop(drop.target, row: outside.id, selection: selection).ids == [outside.id])

  let changes = drop.changes(in: records)
  #expect(Set(changes.keys) == [fresh.id])
  #expect(changes[fresh.id]?.collections == [original, destination])
  #expect(changes[fresh.id]?.tags == fresh.tags)
  var now = records.merging(changes) { _, updated in updated }
  #expect(drop.changes(in: now).isEmpty)

  now[fresh.id]?.collections.insert(later)
  now[fresh.id]?.title = "Edited after drop"
  let inverse = PaperDrop(drop.target, ids: Set(changes.keys))
  let undone = now.merging(inverse.changes(in: now, adding: false)) { _, updated in updated }
  #expect(undone[existing.id] == existing)
  #expect(undone[fresh.id]?.collections == [original, later])
  #expect(undone[fresh.id]?.title == "Edited after drop")
  #expect(inverse.changes(in: undone)[fresh.id] == now[fresh.id])
}

@Test func failedCollectionDropRestoresAllPapers() throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let library = try Library(root)
  let a = Paper(), b = Paper()
  let records = [a.id: a, b.id: b]
  let metadata = try records.mapValues {
    try library.write($0, to: library.record($0.id), expected: nil)
  }
  let drop = PaperDrop(.collection(UUID()), ids: Set(records.keys))
  #expect(throws: Issue.self) {
    try library.writePaperUpdates(drop.changes(in: records), metadata: metadata) {
      throw Issue("Destination removed during sync.")
    }
  }
  for (id, bytes) in metadata {
    #expect(try library.read(library.record(id)) == bytes)
  }
}
