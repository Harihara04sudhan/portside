import Foundation

/// What a `portside` command line asks for. Parsing is a rule like any other, kept here so it can
/// be tested with plain values. A mistyped flag or port has to be a usage error: `portside --exposd`
/// in a pre-push hook would otherwise search for a word, find nothing and pass.
public struct Invocation: Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        case help
        /// `port` is set when the query is one port number, so an empty result can say the port is free.
        case list(query: String, port: UInt16?)
        case stop(port: UInt16)
    }

    public struct UsageError: Error, Equatable, Sendable {
        public var message: String
    }

    public var action: Action
    public var exposedOnly = false
    public var json = false
    public var force = false
    public var noColor = false

    public static func parse(_ arguments: [String]) throws(UsageError) -> Invocation {
        var invocation = Invocation(action: .help)
        var words: [String] = []
        var help = false
        for argument in arguments {
            switch argument {
            case "--help", "-h": help = true
            case "--exposed": invocation.exposedOnly = true
            case "--json": invocation.json = true
            case "--force": invocation.force = true
            case "--no-color": invocation.noColor = true
            default:
                // Nothing Portside lists starts with a dash, so this is a mistyped option, not a search.
                if argument.hasPrefix("-") {
                    throw UsageError(message: "unknown option \(argument). Run `portside --help` for the options.")
                }
                words.append(argument)
            }
        }
        if help { return invocation }

        if words.first == "stop" {
            guard words.count == 2, let port = try port(words[1]) else {
                throw UsageError(message: "stop needs one port number, as in `portside stop 3000`")
            }
            invocation.action = .stop(port: port)
            return invocation
        }

        let query = words.joined(separator: " ")
        invocation.action = .list(query: query, port: try port(query))
        return invocation
    }

    /// A port typed as `3000` or `:3000`. Nil when the text is not a number at all. A number that
    /// no port can have is an error, not a search that quietly finds nothing.
    static func port(_ text: String) throws(UsageError) -> UInt16? {
        let digits = text.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: ":"))
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber) else { return nil }
        guard let port = UInt16(digits), port > 0 else {
            throw UsageError(message: "\(digits) is not a port number. Ports run from 1 to 65535.")
        }
        return port
    }
}
