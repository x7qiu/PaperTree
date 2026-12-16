import Foundation
import Testing

@testable import PaperTreeCore

@Test func flatCatalogCanGainNestedTagsWithoutRetaggingPapers() throws {
  let old =
    #"{"folders":[],"colors":{"networks":4},"template":"","naming":"{title}","lookup":true}"#
  var catalog = try JSONDecoder().decode(Catalog.self, from: Data(old.utf8))
  #expect(catalog.tagNodes == nil)
  #expect(catalog.tagBranch("Networks") == ["networks"])
  catalog.placeTag("Protocols", under: "Networks")
  catalog.placeTag("DTLS", under: "Protocols")
  catalog.placeTag("WireGuard", under: "Protocols")
  let saved = try JSONEncoder().encode(catalog)
  let restored = try JSONDecoder().decode(Catalog.self, from: saved)
  #expect(restored.parentTag(of: "dtls") == "Protocols")
  #expect(restored.tagBranch("Networks") == ["networks", "protocols", "dtls", "wireguard"])
  #expect(restored.tagBranch("DTLS") == ["dtls"])
  #expect(restored.colorSlot(for: "wireguard") == 4)
  #expect(restored.colorSlot(for: "DTLS") == 4)
}

@Test func colorOverridesFollowTheNearestAncestor() {
  var c = Catalog()
  c.placeTag("Protocols", under: "Networking")
  c.placeTag("DTLS", under: "Protocols")
  let automatic = c.colorSlot(for: "Networking")
  #expect(c.colorSlot(for: "DTLS") == automatic)
  c.colors["networking"] = 1
  #expect(c.colorSlot(for: "DTLS") == 1)
  c.colors["protocols"] = 3
  c.colors["networking"] = 4
  #expect(c.colorSlot(for: "DTLS") == 3)
  c.colors["dtls"] = 5
  c.colors["protocols"] = nil
  #expect(c.colorSlot(for: "DTLS") == 5)
  c.colors["dtls"] = nil
  #expect(c.colorSlot(for: "DTLS") == 4)
}

@Test func movingTagKeepsChildrenAndRejectsCycles() {
  var c = Catalog()
  c.placeTag("Protocols", under: "Networking")
  c.placeTag("DTLS", under: "Protocols")
  let prior = c
  let loop = c.placeTag("Networking", under: "dtls")
  let selfParent = c.placeTag("Protocols", under: "PROTOCOLS")
  #expect(!loop && !selfParent)
  #expect(prior == c)
  c.placeTag("Protocols", under: "Security")
  #expect(c.tagBranch("Networking") == ["networking"])
  #expect(c.tagBranch("Security") == ["security", "protocols", "dtls"])
  c.placeTag("Protocols", under: nil)
  #expect(c.parentTag(of: "Protocols") == nil)
  #expect(c.parentTag(of: "DTLS") == "Protocols")
}

@Test func renameAndDeleteUnassignedParentKeepsChildren() throws {
  var c = Catalog()
  c.placeTag("Protocols", under: "Networks")
  c.placeTag("DTLS", under: "Protocols")
  c.colors["networks"] = 2
  let renamed = try TagChange(tag: "Protocols", renameTo: "Transport", papers: [:], catalog: c)
  #expect(renamed.catalog.parentTag(of: "DTLS") == "Transport")
  #expect(renamed.catalog.parentTag(of: "Transport") == "Networks")
  #expect(renamed.catalog.colors["transport"] == nil)
  let removed = try TagChange(
    tag: "Transport", renameTo: nil, papers: [:], catalog: renamed.catalog)
  #expect(removed.catalog.parentTag(of: "DTLS") == "Networks")
  #expect(removed.catalog.colorSlot(for: "DTLS") == 2)
  #expect(removed.papers.isEmpty)
}

@Test func mergeIntoDescendantAvoidsCycles() throws {
  var c = Catalog()
  c.colors["root"] = 6
  c.placeTag("Middle", under: "Root")
  c.placeTag("Leaf", under: "Middle")
  let merged = try TagChange(tag: "Root", renameTo: "Leaf", papers: [:], catalog: c)
  #expect(merged.merging)
  #expect(merged.catalog.parentTag(of: "Leaf") == nil)
  #expect(merged.catalog.parentTag(of: "Middle") == "Leaf")
  #expect(merged.catalog.colorSlot(for: "Leaf") == 6)
}

@Test func draggingTagMovesEntireBranchWithoutChangingPaperAssignments() throws {
  var c = Catalog()
  c.colors = ["networks": 2, "security": 4, "dtls": 1]
  c.placeTag("Protocols", under: "Networks")
  c.placeTag("WireGuard", under: "Protocols")
  c.placeTag("DTLS", under: "Protocols")
  var paper = Paper()
  paper.tags = ["WireGuard"]
  #expect(!c.canMoveTag("Protocols", under: "networks"))
  #expect(!c.canMoveTag("Protocols", under: "PROTOCOLS"))
  #expect(!c.canMoveTag("Networks", under: "DTLS"))
  #expect(!c.canMoveTag("Networks", under: nil))
  #expect(c.canMoveTag("Protocols", under: "Security"))
  c.placeTag("Protocols", under: "Security")
  let reopened = try JSONDecoder().decode(Catalog.self, from: JSONEncoder().encode(c))
  #expect(reopened.tagBranch("Security").isSuperset(of: paper.tags.map(\.canonical)))
  #expect(reopened.tagBranch("Networks").isDisjoint(with: paper.tags.map(\.canonical)))
  #expect(reopened.colorSlot(for: "WireGuard") == 4)
  #expect(reopened.colorSlot(for: "DTLS") == 1)
  #expect(c.canMoveTag("Protocols", under: nil))
  c.placeTag("Protocols", under: nil)
  #expect(c.tagBranch("Protocols") == ["protocols", "wireguard", "dtls"])
  #expect(c.parentTag(of: "Protocols") == nil)
}

@Test func tagRowsStayDistinctWhenABranchMovesAcrossLevels() {
  let tags = ["Middlebox", "NAT", "Tunnel", "VPN", "OT", "Packet Manipulation", "Paper Type"]
  var catalog = Catalog()
  for tag in ["NAT", "Tunnel", "VPN"] { catalog.placeTag(tag, under: "Middlebox") }
  let original = catalog.visibleTagRows(tags, collapsed: [])
  #expect(original.map(\.name) == tags)
  #expect(original.map(\.depth) == [0, 1, 1, 1, 0, 0, 0])
  #expect(original.filter(\.hasChildren).map(\.name) == ["Middlebox"])
  for _ in 0..<5 {
    catalog.placeTag("NAT", under: "OT")
    let moved = catalog.visibleTagRows(tags, collapsed: [])
    #expect(
      moved.map(\.name) == [
        "Middlebox", "Tunnel", "VPN", "OT", "NAT", "Packet Manipulation", "Paper Type",
      ])
    #expect(Set(moved.map(\.id)) == Set(original.map(\.id)))
    let collapsed = catalog.visibleTagRows(tags, collapsed: ["middlebox"])
    #expect(
      collapsed.map(\.name) == ["Middlebox", "OT", "NAT", "Packet Manipulation", "Paper Type"])
    catalog.placeTag("NAT", under: "Middlebox")
    #expect(catalog.visibleTagRows(tags, collapsed: []) == original)
  }
}

@Test func collapsedTagRowsHideOnlyDescendants() {
  var catalog = Catalog()
  catalog.placeTag("Protocols", under: "Networks")
  catalog.placeTag("DTLS", under: "Protocols")
  let tags = ["Networks", "Protocols", "DTLS", "dtls", "Transport"]
  let shown = catalog.visibleTagRows(tags, collapsed: [])
  #expect(shown.map(\.depth) == [0, 1, 2, 0])
  #expect(shown.map(\.name) == ["Networks", "Protocols", "DTLS", "Transport"])
  let hidden = catalog.visibleTagRows(tags, collapsed: ["protocols"])
  #expect(hidden.map(\.name) == ["Networks", "Protocols", "Transport"])
  #expect(catalog.tagBranch("Networks").contains("dtls"))
}

@Test func promotedBranchRemainsVisibleWhenItsOldParentCollapses() {
  var catalog = Catalog()
  let tags = ["Networks", "Protocols", "DTLS", "Routing"]
  catalog.placeTag("Protocols", under: "Networks")
  catalog.placeTag("DTLS", under: "Protocols")
  catalog.placeTag("Routing", under: "Networks")

  catalog.placeTag("Protocols", under: nil)
  let rows = catalog.visibleTagRows(tags, collapsed: ["networks"])
  #expect(rows.map(\.name) == ["Networks", "Protocols", "DTLS"])
  #expect(rows.map(\.depth) == [0, 0, 1])
  #expect(!catalog.canMoveTag("Protocols", under: nil))
}
