import Foundation

/// Finding the project a server was started from.
public enum ProjectFinder {
    /// Files that mark the root of a project, nearest first wins.
    static let markers = [
        "package.json", "deno.json", "deno.jsonc", "Cargo.toml", "go.mod", "pyproject.toml",
        "requirements.txt", "Pipfile", "Gemfile", "composer.json", "mix.exs", "Package.swift",
        "pom.xml", "build.gradle", "build.gradle.kts", "manage.py", ".git",
    ]

    /// Walks up from `directory` to the first folder holding a project marker. Stops below
    /// `home` and never treats `/` or the home folder itself as a project.
    public static func find(
        from directory: String,
        home: String,
        exists: (String) -> Bool,
        read: (String) -> String?
    ) -> Project? {
        var current = standardize(directory)
        let home = standardize(home)
        guard current != "/", current != home else { return nil }
        while current != "/" && current != home && !current.isEmpty {
            for marker in markers where exists(current + "/" + marker) {
                return Project(name: name(of: current, marker: marker, read: read), path: current)
            }
            current = parent(of: current)
        }
        // No marker: the folder it runs in is the best name there is, if it is under home.
        let start = standardize(directory)
        if start.hasPrefix(home + "/") {
            return Project(name: lastComponent(start), path: start)
        }
        return nil
    }

    static func name(of folder: String, marker: String, read: (String) -> String?) -> String {
        if marker == "package.json",
           let text = read(folder + "/package.json"),
           let data = text.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let name = object["name"] as? String,
           !name.trimmingCharacters(in: .whitespaces).isEmpty {
            return name
        }
        return lastComponent(folder)
    }

    static func standardize(_ path: String) -> String {
        var p = path
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }

    static func parent(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "/" }
        let up = String(path[..<slash])
        return up.isEmpty ? "/" : up
    }

    static func lastComponent(_ path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return path }
        return String(path[path.index(after: slash)...])
    }
}
