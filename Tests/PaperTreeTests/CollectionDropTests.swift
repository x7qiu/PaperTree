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

@Test func movingABranchKeepsChildrenAndMembershipIDs() throws {
  let parent = Folder("Reading")
  let branch = Folder("Networks")
  let child = Folder("Transport", parent: branch.id)
  let leaf = Folder("QUIC", parent: child.id)
  var catalog = Catalog()
  catalog.folders = [branch, child, leaf, parent]
  let original = catalog
  var paper = Paper()
  paper.collections = [leaf.id]

  catalog.moveCollection(branch.id, under: parent.id)
  #expect(catalog.folders.map(\.id) == original.folders.map(\.id))
  #expect(catalog.manualCollection(child.id) == child)
  #expect(catalog.manualCollection(leaf.id) == leaf)
  #expect(!catalog.descendants(of: parent.id).isDisjoint(with: paper.collections))
  let restored = try JSONDecoder().decode(Catalog.self, from: JSONEncoder().encode(catalog))
  #expect(restored == catalog)
  catalog.moveCollection(branch.id, under: nil)
  #expect(catalog == original)
}

@Test func collectionMoveRejectsCyclesSmartCollectionsAndMissingTargets() {
  let root = Folder("A")
  let child = Folder("B", parent: root.id)
  let leaf = Folder("C", parent: child.id)
  let smart = Folder("Smart", rule: Filter())
  var catalog = Catalog()
  catalog.folders = [root, child, leaf, smart]
  let before = catalog
  #expect(!catalog.canMoveCollection(root.id, under: root.id))
  #expect(!catalog.canMoveCollection(root.id, under: leaf.id))
  #expect(!catalog.canMoveCollection(child.id, under: root.id))
  #expect(!catalog.canMoveCollection(root.id, under: nil))
  #expect(!catalog.canMoveCollection(root.id, under: smart.id))
  #expect(!catalog.canMoveCollection(smart.id, under: root.id))
  #expect(!catalog.canMoveCollection(root.id, under: UUID()))
  #expect(!catalog.canMoveCollection(UUID(), under: root.id))
  catalog.moveCollection(root.id, under: leaf.id)
  catalog.moveCollection(smart.id, under: root.id)
  #expect(catalog == before)
}

@Test func collectionRowsFollowReparentingAndDisclosure() {
  let a = Folder("A"), b = Folder("B")
  let child = Folder("Same", parent: a.id)
  let other = Folder("Same", parent: b.id)
  var catalog = Catalog()
  catalog.folders = [child, a, b, other, Folder("Smart", rule: Filter())]
  #expect(catalog.visibleCollectionRows(expanded: []).map(\.id) == [a.id, b.id])
  #expect(catalog.visibleCollectionRows(expanded: [a.id]).map(\.id) == [a.id, child.id, b.id])
  catalog.moveCollection(child.id, under: other.id)
  let rows = catalog.visibleCollectionRows(expanded: [b.id, other.id])
  #expect(rows.map(\.id) == [a.id, b.id, other.id, child.id])
  #expect(rows.map(\.depth) == [0, 0, 1, 2])
  #expect(rows.map(\.hasChildren) == [false, true, true, false])
}
