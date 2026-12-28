import Foundation

/// A parsed remote repository address.
struct RemoteAddress: Equatable {
    /// The server. For an https address, with the port if one is given.
    var host: String
    /// A user or group; on GitLab it may include subgroups: `team/mobile`.
    var owner: String
    var name: String
    var isSSH: Bool
    var scheme: String = "https"

    /// The repository page in the browser.
    var webURL: String { "\(isSSH ? "https" : scheme)://\(host)/\(owner)/\(name)" }
}

/// A place DevClean can publish a project to: a server and an account on it.
struct GitAccount: Identifiable, Hashable {
    enum Kind: String { case github, gitlab, other }

    /// How DevClean reaches the server.
    enum Access: Hashable {
        /// Through the `gh` program, which also creates the repository.
        case gh
        /// With this Mac's SSH key.
        case ssh
        /// Not connected. The string says why, in plain words.
        case none(String)
    }

    var kind: Kind
    var host: String
    var owner: String
    var access: Access
    /// `http` for home servers without a certificate.
    var scheme: String = "https"

    var id: String { host }

    var isConnected: Bool {
        if case .none = access { return false }
        return true
    }

    var title: String {
        switch kind {
        case .github: return "GitHub"
        case .gitlab: return host == "gitlab.com" ? "GitLab" : "GitLab · \(host)"
        case .other: return host
        }
    }

    /// How exactly it is connected — in one line.
    var note: String {
        switch access {
        case .gh: return "\(owner) · connected automatically, signed in through gh"
        case .ssh: return "\(owner) · connected automatically with this Mac's SSH key"
        case .none(let reason): return reason
        }
    }

    /// Whether a repository can be created here right from DevClean.
    /// GitLab creates the project itself on the first push, GitHub does it through `gh`.
    var canCreate: Bool {
        switch access {
        case .gh: return true
        case .ssh: return kind == .gitlab
        case .none: return false
        }
    }

    /// The address of the future repository.
    func remote(for name: String) -> String {
        switch access {
        case .gh, .none: return "https://\(host)/\(owner)/\(name).git"
        case .ssh: return "git@\(GitHosting.bareHost(host)):\(owner)/\(name).git"
        }
    }

    /// The page where an empty repository is created by hand if the automatic way failed.
    func newProjectPage(name: String) -> URL? {
        switch kind {
        case .github:
            var parts = URLComponents(string: "https://github.com/new")
            parts?.queryItems = [URLQueryItem(name: "name", value: name),
                                 URLQueryItem(name: "visibility", value: "private")]
            return parts?.url
        case .gitlab: return URL(string: "\(scheme)://\(host)/projects/new")
        case .other: return URL(string: "\(scheme)://\(host)")
        }
    }

    /// The page where connecting is finished in the browser: signing in with a code
    /// on GitHub, adding this Mac's key on GitLab.
    var bindPage: URL? {
        switch kind {
        case .github: return URL(string: "https://github.com/login/device")
        case .gitlab:
            // On gitlab.com the keys page has moved; older servers only know the previous address.
            let path = host == "gitlab.com" ? "/-/user_settings/ssh_keys" : "/-/profile/keys"
            return URL(string: "\(scheme)://\(host)\(path)")
        case .other: return nil
        }
    }
}

/// Parsing of addresses and server replies. Pure functions only:
/// nothing touches the network or the disk, so everything is covered by tests.
enum GitHosting {

    private static let hostCharacters = CharacterSet(charactersIn:
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-")
    private static let pathCharacters = CharacterSet(charactersIn:
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-~/")

    /// `git@host:owner/repo.git`, `https://host/owner/repo`, `ssh://git@host:22/owner/repo.git`.
    /// Local paths and anything that doesn't look like a server address give `nil`.
    static func parse(_ remote: String) -> RemoteAddress? {
        let text = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.hasPrefix("-"), !text.hasPrefix("/") else { return nil }

        var host: String
        var path: String
        var isSSH = false
        var scheme = "https"

        if let separator = text.range(of: "://") {
            scheme = text[..<separator.lowerBound].lowercased()
            guard ["https", "http", "ssh", "git"].contains(scheme) else { return nil }
            isSSH = scheme == "ssh"
            var rest = String(text[separator.upperBound...])
            guard let slash = rest.firstIndex(of: "/") else { return nil }
            if let at = rest.firstIndex(of: "@"), at < slash {
                rest = String(rest[rest.index(after: at)...])
            }
            guard let slash = rest.firstIndex(of: "/") else { return nil }
            host = String(rest[..<slash])
            path = String(rest[rest.index(after: slash)...])
            if isSSH { host = bareHost(host) }
        } else if let colon = text.firstIndex(of: ":") {
            isSSH = true
            host = String(text[..<colon])
            if let at = host.lastIndex(of: "@") { host = String(host[host.index(after: at)...]) }
            path = String(text[text.index(after: colon)...])
        } else {
            return nil
        }

        path = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if path.lowercased().hasSuffix(".git") { path = String(path.dropLast(4)) }
        let parts = path.split(separator: "/").map(String.init)
        guard isValidHost(host), parts.count >= 2,
              path.unicodeScalars.allSatisfy(pathCharacters.contains),
              !parts.contains(where: { $0.hasPrefix("-") || $0 == "." || $0 == ".." }) else { return nil }

        return RemoteAddress(host: host.lowercased(),
                             owner: parts.dropLast().joined(separator: "/"),
                             name: parts[parts.count - 1],
                             isSSH: isSSH,
                             scheme: isSSH ? "https" : scheme)
    }

    /// An address that is safe to pass to `git remote add`:
    /// a server over a known protocol or a folder on disk.
    static func isSafeRemote(_ remote: String) -> Bool {
        let text = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("/") { return !text.contains("\n") }
        return parse(text) != nil
    }

    /// The server name without the port, made only of letters, digits, dots and hyphens.
    static func isValidHost(_ host: String) -> Bool {
        let bare = bareHost(host)
        return !bare.isEmpty && !bare.hasPrefix("-") && bare.unicodeScalars.allSatisfy(hostCharacters.contains)
    }

    static func bareHost(_ host: String) -> String {
        guard let colon = host.lastIndex(of: ":") else { return host }
        return String(host[..<colon])
    }

    /// The same repository, but over SSH: `https://gitlab.com/anna/notes.git` → `git@gitlab.com:anna/notes.git`.
    /// `nil` if the address already uses SSH or is not a server address.
    static func sshForm(of remote: String) -> String? {
        guard let address = parse(remote), !address.isSSH else { return nil }
        return "git@\(bareHost(address.host)):\(address.owner)/\(address.name).git"
    }

    /// What kind of server this is. Only github.com and addresses containing the word gitlab are recognized by name;
    /// a home server is identified if it has already replied and made it into the account list.
    static func kind(ofHost host: String, accounts: [GitAccount] = []) -> GitAccount.Kind {
        let bare = bareHost(host).lowercased()
        if bare == "github.com" { return .github }
        if bare.contains("gitlab") { return .gitlab }
        return accounts.first { bareHost($0.host).lowercased() == bare && $0.isConnected }?.kind ?? .other
    }

    /// Servers that already hold the user's projects: the more frequent, the higher.
    static func hosts(in remotes: [String]) -> [(host: String, scheme: String)] {
        var count: [String: Int] = [:]
        var scheme: [String: String] = [:]
        for address in remotes.compactMap(parse) {
            count[address.host, default: 0] += 1
            // A single http address settles it: a server without a certificate won't open over https.
            if scheme[address.host] != "http" { scheme[address.host] = address.scheme == "http" ? "http" : "https" }
        }
        return count.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .map { (host: $0.key, scheme: scheme[$0.key] ?? "https") }
    }

    /// How many of the user's projects live under this account.
    static func projectCount(of account: GitAccount, in remotes: [String]) -> Int {
        remotes.compactMap(parse).filter {
            bareHost($0.host) == bareHost(account.host)
                && $0.owner.split(separator: "/").first.map(String.init)?.lowercased() == account.owner.lowercased()
        }.count
    }

    /// The account the user already uses most often — it is offered first.
    static func preferred(_ accounts: [GitAccount], remotes: [String]) -> GitAccount? {
        accounts.filter(\.canCreate).enumerated().max { a, b in
            let left = projectCount(of: a.element, in: remotes), right = projectCount(of: b.element, in: remotes)
            return left == right ? a.offset > b.offset : left < right
        }?.element
    }

    /// The server's reply to `ssh -T git@host`: it shows both what kind of server it is and whose key it is.
    static func parseGreeting(_ text: String) -> (kind: GitAccount.Kind, user: String)? {
        if let user = firstMatch(#"Welcome to GitLab, @([^!\s]+)!"#, in: text) {
            return (.gitlab, user)
        }
        if let user = firstMatch(#"Hi (?:there, )?([^!\s]+)! You've successfully authenticated"#, in: text) {
            return (text.contains("GitHub") ? .github : .other, user)
        }
        return nil
    }

    /// The one-time sign-in code printed by `gh auth login --web`.
    static func deviceCode(in text: String) -> String? {
        firstMatch(#"\b([A-Z0-9]{4}-[A-Z0-9]{4})\b"#, in: text)
    }

    /// A name both GitHub and GitLab accept: Latin letters, digits, dot, hyphen, underscore.
    static func repoName(from raw: String) -> String {
        var result = ""
        for scalar in raw.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars {
            if CharacterSet.whitespaces.contains(scalar) {
                if !result.hasSuffix("-") { result.append("-") }
            } else if scalar.isASCII, CharacterSet.alphanumerics.contains(scalar) || "._-".unicodeScalars.contains(scalar) {
                result.unicodeScalars.append(scalar)
            }
        }
        if result.lowercased().hasSuffix(".git") { result = String(result.dropLast(4)) }
        result = result.trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        return result
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
}
