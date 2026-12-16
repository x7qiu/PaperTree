import Foundation

package enum NoteImage {
  package static func save(_ png: Data, in directory: URL) throws -> String {
    let relative = "Images/" + UUID().uuidString + ".png"
    let target = directory.resolvingSymlinksInPath().appendingPathComponent(relative)
    let folder = target.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    guard folder.resolvingSymlinksInPath().path == folder.path else {
      throw Issue("The Images folder links outside this paper.")
    }
    try png.write(to: target, options: .atomic)
    return relative
  }

  /// A Markdown file may have come from another device. Only serve PNGs
  /// directly inside this paper's Images folder, never arbitrary paths.
  package static func read(_ path: String, in directory: URL) -> Data? {
    let parts = path.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count == 2, parts[0] == "Images", parts[1].lowercased().hasSuffix(".png"),
      !parts[1].contains("\\")
    else { return nil }
    let folder = directory.resolvingSymlinksInPath().appendingPathComponent("Images")
    let file = folder.appendingPathComponent(String(parts[1]))
    guard file.resolvingSymlinksInPath().path == file.path,
      (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    else { return nil }
    return try? Data(contentsOf: file)
  }
}
