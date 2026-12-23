import Foundation

/// Match whole conference names only. A journal, workshop or nearby acronym
/// that happens to contain a conference's name should keep its own identity.
package enum VenueNames {
  private static let names: [String: [String]] = [
    "SIGCOMM": [
      "ACM SIGCOMM", "ACM SIGCOMM Conference",
      "ACM Special Interest Group on Data Communication",
      "Conference of the ACM Special Interest Group on Data Communication",
      "ACM SIGCOMM Conference on Data Communication",
      "ACM Conference on Special Interest Group on Data Communication",
      "ACM SIGCOMM Conference on Applications, Technologies, Architectures, and Protocols for Computer Communications",
      "ACM SIGCOMM Conference on Applications, Technologies, Architectures, and Protocols for Computer Communication",
      "Conference on Applications, Technologies, Architectures, and Protocols for Computer Communication",
      "ACM SIGCOMM Conference on Computer Communication",
    ],
    "IMC": [
      "ACM IMC", "Internet Measurement Conference", "ACM Internet Measurement Conference",
      "ACM on Internet Measurement Conference", "ACM SIGCOMM Internet Measurement Conference",
      "ACM Conference on Internet Measurement",
    ],
    "NSDI": [
      "USENIX NSDI", "USENIX Symposium on Networked Systems Design and Implementation",
      "Symposium on Networked Systems Design and Implementation",
    ],
    "USENIX Security": [
      "USENIX Security Symposium", "USENIX Security Symp", "USENIX Security Conference",
      "USENIX Sec",
    ],
    "CCS": [
      "ACM CCS", "ACM SIGSAC Conference on Computer and Communications Security",
      "ACM Conference on Computer and Communications Security",
    ],
    "NDSS": [
      "NDSS Symposium", "Network and Distributed System Security Symposium",
      "Network and Distributed Systems Security Symposium",
    ],
    "IEEE S&P": [
      "IEEE Symposium on Security and Privacy", "IEEE Security and Privacy Symposium",
      "IEEE S and P", "IEEE SP",
    ],
    "CoNEXT": [
      "ACM CoNEXT",
      "ACM International Conference on Emerging Networking Experiments and Technologies",
      "International Conference on Emerging Networking Experiments and Technologies",
    ],
    "INFOCOM": ["IEEE INFOCOM", "IEEE Conference on Computer Communications"],
    "PAM": [
      "Passive and Active Measurement",
      "International Conference on Passive and Active Measurement",
    ],
    "SIGMETRICS": [
      "ACM SIGMETRICS",
      "ACM SIGMETRICS International Conference on Measurement and Modeling of Computer Systems",
    ],
    "SIGMOD": ["ACM SIGMOD", "ACM SIGMOD International Conference on Management of Data"],
    "NeurIPS": [
      "Advances in Neural Information Processing Systems",
      "Conference on Neural Information Processing Systems",
    ],
    "ICML": ["International Conference on Machine Learning"],
    "ICLR": ["International Conference on Learning Representations"],
    "CVPR": [
      "IEEE CVF Conference on Computer Vision and Pattern Recognition",
      "IEEE Conference on Computer Vision and Pattern Recognition",
    ],
  ]

  private static let editions = try! NSRegularExpression(
    pattern:
      #"\b(?:(?:19|20)\d{2}|\d+(?:st|nd|rd|th))\b|['’]\d{2}\b|\b\d{2}(?=\)?$)"#)

  private static func words(_ name: String) -> String {
    let text = name.canonical.replacingOccurrences(of: "&", with: " and ")
    let stripped = editions.stringByReplacingMatches(
      in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
    var key = stripped.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    for prefix in ["proceedings of the ", "proceedings of ", "proceedings ", "the ", "annual "]
    where key.hasPrefix(prefix) {
      key.removeFirst(prefix.count)
    }
    return key
  }

  private static let lookup: [String: String] = {
    var result = [String: String]()
    for (name, forms) in names {
      let abbreviation = words(name)
      for form in [name] + forms {
        let key = words(form)
        result[key] = name
        result[key + " " + abbreviation] = name
      }
    }
    return result
  }()

  package static func automatic(_ raw: String) -> String {
    let name = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return lookup[words(name)] ?? name
  }
}

extension Catalog {
  package func venueName(_ raw: String) -> String {
    let name = raw.clean
    guard !name.isEmpty else { return "" }
    if let chosen = venueAliases?[name]?.clean, !chosen.isEmpty { return chosen }
    return VenueNames.automatic(name)
  }

  package mutating func setVenueName(_ raw: String, display: String) {
    let key = raw.clean
    guard !key.isEmpty else { return }
    var aliases = venueAliases ?? [:]
    aliases[key] =
      display.clean.isEmpty || display.clean == VenueNames.automatic(key) ? nil : display.clean
    venueAliases = aliases.isEmpty ? nil : aliases
  }
}

package struct VenueGroup: Identifiable, Equatable {
  package let id: String
  package let name: String
  package let count: Int
  package let years: [String]
  package let yearCounts: [String: Int]
  package var label: String { name.isEmpty ? "No venue" : name }
  package static func yearLabel(_ year: String) -> String { year.isEmpty ? "Unknown year" : year }
}

/// Reuse the same membership sets for browsing and counts. They describe
/// the entire active library, independent of temporary filters and searches.
package struct LibraryOverview {
  package private(set) var tags = [String]()
  package private(set) var tagMembers = [String: Set<UUID>]()
  package private(set) var collectionMembers = [UUID: Set<UUID>]()
  package private(set) var untagged = Set<UUID>()
  package private(set) var activeCount = 0
  package private(set) var venues = [VenueGroup]()
  package private(set) var rawVenues = [String: Int]()
  private var venueKeys = [UUID: String]()
  private var labels = [String: String]()

  package init(papers: [UUID: Paper], catalog: Catalog) {
    var tagNames = [String: String]()
    var years = [String: [String: Int]]()
    var names = [String: [String: Int]]()
    var normalized = [String: String]()
    var parents = [UUID: UUID]()
    for folder in catalog.folders where folder.rule == nil {
      collectionMembers[folder.id] = []
      parents[folder.id] = folder.parent
    }
    for paper in papers.values where !paper.trashed {
      activeCount += 1
      // Stop at an ancestor already counted for this paper, even when it
      // belongs directly to both a parent and several of its children.
      for id in paper.collections {
        var current: UUID? = id
        while let folder = current, collectionMembers[folder]?.insert(paper.id).inserted == true {
          current = parents[folder]
        }
      }
      var ancestors = Set<String>()
      for tag in paper.tags where !tag.clean.isEmpty {
        var key = tag.canonical
        tagNames[key] = min(tagNames[key] ?? tag.clean, tag.clean)
        while ancestors.insert(key).inserted {
          tagMembers[key, default: []].insert(paper.id)
          guard let parent = catalog.tagNodes?[key]?.parent else { break }
          key = parent
        }
      }
      if ancestors.isEmpty { untagged.insert(paper.id) }
      let raw = paper.venue.clean
      if !raw.isEmpty { rawVenues[raw, default: 0] += 1 }
      let label = normalized[raw] ?? catalog.venueName(raw)
      normalized[raw] = label
      let key = label.canonical
      venueKeys[paper.id] = key
      names[key, default: [:]][label, default: 0] += 1
      years[key, default: [:]][paper.year.clean, default: 0] += 1
    }
    for (key, node) in catalog.tagNodes ?? [:] { tagNames[key] = node.name }
    tags = Array(tagNames.values).alphabetizedTags
    for (key, counts) in years {
      let variants = names[key] ?? [:]
      let label =
        variants.keys.sorted {
          let a = variants[$0, default: 0]
          let b = variants[$1, default: 0]
          return a == b ? $0 < $1 : a > b
        }.first ?? ""
      labels[key] = label
      let sorted = counts.keys.sorted {
        if $0.isEmpty || $1.isEmpty { return !$0.isEmpty }
        return $0.localizedStandardCompare($1) == .orderedDescending
      }
      venues.append(
        VenueGroup(
          id: key, name: label, count: counts.values.reduce(0, +), years: sorted, yearCounts: counts
        ))
    }
    venues.sort {
      if $0.id.isEmpty || $1.id.isEmpty { return !$0.id.isEmpty }
      return $0.name.localizedStandardCompare($1.name) == .orderedAscending
    }
  }

  package func venue(for paper: Paper) -> String {
    guard let key = venueKeys[paper.id] else { return paper.venue }
    return labels[key] ?? paper.venue
  }

  package func matches(_ paper: Paper, venue: String, year: String?) -> Bool {
    venueKeys[paper.id] == venue && (year == nil || paper.year.clean == year)
  }
}
