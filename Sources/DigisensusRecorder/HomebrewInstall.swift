import Foundation

enum HomebrewInstall {
    static let cask = "digisensus-recorder"

    static let caskrooms = [
        URL(fileURLWithPath: "/opt/homebrew/Caskroom"),
        URL(fileURLWithPath: "/usr/local/Caskroom"),
    ]

    static func owns(_ app: URL, caskrooms: [URL] = caskrooms, files: FileManager = .default) -> Bool {
        let installed = path(app)
        return caskrooms.contains { caskroom in
            let versions = (try? files.contentsOfDirectory(at: caskroom.appendingPathComponent(cask), includingPropertiesForKeys: nil)) ?? []
            return versions.contains { version in
                let link = version.appendingPathComponent(app.lastPathComponent).path
                guard let target = try? files.destinationOfSymbolicLink(atPath: link) else { return false }
                return path(URL(fileURLWithPath: target, relativeTo: version)) == installed
            }
        }
    }

    private static func path(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }
}
