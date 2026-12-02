import Foundation

/// The newest published version of Kopi, as GitHub describes it.
public struct Release: Equatable, Sendable {
    public var version: String
    public var diskImage: URL
    /// SHA-256 of the disk image, in hexadecimal.
    public var checksum: String

    public static let repository = "amnotpopichu/kopi"

    public init(version: String, diskImage: URL, checksum: String) {
        self.version = version
        self.diskImage = diskImage
        self.checksum = checksum
    }

    private struct Answer: Decodable {
        struct Asset: Decodable {
            var name: String
            var browser_download_url: String
            var digest: String?
        }
        var tag_name: String
        var assets: [Asset]
    }

    /// Nil unless the release has a disk image from this repository with a published checksum.
    public static func read(_ data: Data) -> Release? {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data),
              answer.tag_name.hasPrefix("v"),
              let image = answer.assets.first(where: { $0.name.hasSuffix(".dmg") }),
              image.browser_download_url.hasPrefix("https://github.com/\(repository)/releases/download/"),
              let url = URL(string: image.browser_download_url),
              let digest = image.digest, digest.hasPrefix("sha256:"), digest.count == 71 else { return nil }
        let version = String(answer.tag_name.dropFirst())
        guard numbers(version) != nil else { return nil }
        return Release(version: version, diskImage: url, checksum: String(digest.dropFirst(7)))
    }

    private static func numbers(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false).map { part -> Int? in
            guard !part.isEmpty, part.allSatisfy({ ("0"..."9").contains($0) }) else { return nil }
            return Int(part)
        }
        return parts.count == 3 && parts.allSatisfy { $0 != nil } ? parts.compactMap { $0 } : nil
    }

    /// Compared number by number, so 1.10.0 comes after 1.9.0.
    public func isNewer(than installed: String) -> Bool {
        guard let mine = Self.numbers(installed), let theirs = Self.numbers(version) else { return false }
        return mine.lexicographicallyPrecedes(theirs)
    }

    /// Asks GitHub for the newest release.
    public static func latest() async throws -> Release? {
        let data = try await HTTP.data("https://api.github.com/repos/\(repository)/releases/latest",
                                       headers: ["Accept": "application/vnd.github+json"])
        return data.flatMap(read)
    }
}
