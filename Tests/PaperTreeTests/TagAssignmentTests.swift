import Foundation
import Testing

@testable import PaperTreeCore

@Test func alphabeticalTagsLeaveImportedDataAlone() {
  var paper = Paper()
  let original = ["zoology", "Tree 10", "Alpine", "water", "Tree 2", "Écology"]
  paper.tags = original
  #expect(paper.displayTags == ["Alpine", "Écology", "Tree 2", "Tree 10", "water", "zoology"])
  #expect(paper.tagText == "Alpine, Écology, Tree 2, Tree 10, water, zoology")
  #expect(paper.tags == original)
}

@Test func allLibraryTagsAreAvailableWithoutACutoff() {
  let library = (1...42).reversed().map { "Topic \($0)" }
  var draft = TagAssignments()
  var p = Paper()
  p.tags = ["topic 2", "Wildlife"]
  draft.add("Forests")
  let all = draft.available(in: library, selected: [p])
  #expect(all.count == 44)
  #expect(all.first == "Forests")
  #expect(all.last == "Wildlife")
  #expect(all[2] == "Topic 2")
  #expect(all[42] == "Topic 42")
}

@Test func multiPaperTagEditsRespectPartialAssignments() {
  var a = Paper()
  var b = Paper()
  a.tags = ["Wetlands", "Trees"]
  b.tags = ["Soil", "trees"]
  var draft = TagAssignments()
  #expect(draft.counts(for: [a, b]) == ["wetlands": 1, "soil": 1, "trees": 2])
  draft.add("Design, History")
  draft.add("Design, History")
  #expect(draft.applying(to: a.tags) == ["Design, History", "Trees", "Wetlands"])
  #expect(draft.applying(to: b.tags) == ["Design, History", "Soil", "trees"])
  draft.add("Wetlands")
  #expect(draft.counts(for: [a, b])["wetlands"] == 2)
  draft.remove("TREES")
  #expect(draft.applying(to: b.tags) == ["Design, History", "Soil", "Wetlands"])
  draft.add("Trees")
  #expect(draft.counts(for: [a, b])["trees"] == 2)
  #expect(a.tags == ["Wetlands", "Trees"] && b.tags == ["Soil", "trees"])
}

@Test func removingAndReaddingTheSameTagDoesNotChangeStoredOrder() {
  var draft = TagAssignments()
  let existing = ["Z", "A"]
  draft.remove("z")
  #expect(draft.applying(to: existing) == ["A"])
  draft.add("Z")
  draft.add("a")
  #expect(draft.applying(to: existing) == existing)
}

@Test func dropUsesSelectionOnlyForSelectedRows() {
  let a = Paper()
  let b = Paper()
  let c = Paper()
  let selection: Set<UUID> = [a.id, b.id]
  #expect(PaperDrop(.tag("Water"), row: b.id, selection: selection).ids == selection)
  #expect(PaperDrop(.tag("Water"), row: c.id, selection: selection).ids == [c.id])
  #expect(PaperDrop(.tag("Water"), row: a.id, selection: []).ids == [a.id])
}

@Test func dropIgnoresDuplicatesAndUndoesOnlyNewAssignments() {
  var a = Paper()
  var b = Paper()
  var c = Paper()
  a.tags = ["Design, History", "Other"]
  b.tags = ["Water"]
  c.trashed = true
  let original = [a.id: a, b.id: b, c.id: c]
  let drop = PaperDrop(.tag("design, history"), row: a.id, selection: [a.id, b.id, c.id, UUID()])
  let changes = drop.changes(in: original)
  #expect(Set(changes.keys) == [b.id])
  #expect(changes[b.id]?.tags == ["design, history", "Water"])
  var result = original.merging(changes) { _, updated in updated }
  #expect(drop.changes(in: result).isEmpty)
  result[b.id]?.tags.append("New")
  result[b.id]?.favorite = true
  let inverse = PaperDrop(drop.target, ids: Set(changes.keys))
  let undone = result.merging(inverse.changes(in: result, adding: false)) { _, updated in updated }
  #expect(undone[a.id] == a)
  #expect(undone[b.id]?.favorite == true)
  #expect(undone[b.id]?.tags == ["New", "Water"])
  #expect(undone[c.id] == c)
  #expect(inverse.changes(in: undone)[b.id]?.tags == ["design, history", "New", "Water"])
}

@Test func groupDropRollsBackIfAnotherDeviceEditsAPaper() throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let library = try Library(root)
  let papers = [Paper(), Paper()].sorted { $0.id < $1.id }
  let original = Dictionary(uniqueKeysWithValues: papers.map { ($0.id, $0) })
  let bytes = try original.mapValues {
    try library.write($0, to: library.record($0.id), expected: nil)
  }
  var changed = papers[1]
  changed.title = "Changed elsewhere"
  _ = try library.write(changed, to: library.record(changed.id), expected: bytes[changed.id])
  let drop = PaperDrop(.tag("Study"), ids: Set(original.keys))
  #expect(throws: Issue.self) {
    try library.writePaperUpdates(drop.changes(in: original), metadata: bytes)
  }
  #expect(try library.loadPaper(papers[0].id).0 == papers[0])
  #expect(try library.loadPaper(changed.id).0 == changed)
  let fresh = try original.mapValues { try library.loadPaper($0.id) }
  try library.writePaperUpdates(
    drop.changes(in: fresh.mapValues { $0.0 }), metadata: fresh.mapValues { $0.1 })
  for paper in papers { #expect(try library.loadPaper(paper.id).0.tags == ["Study"]) }
  #expect(try library.loadPaper(changed.id).0.title == changed.title)
  #expect(try library.read(library.settings) == nil)
}
