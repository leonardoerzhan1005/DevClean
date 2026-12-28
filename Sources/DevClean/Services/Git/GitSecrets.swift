import Foundation

/// Files that have no business being in a repository: keys, tokens, environment.
/// The check goes by name — we don't read the contents, that's not our job.
enum GitSecrets {

    private static let rules: [(String) -> Bool] = [
        { $0 == ".env" || ($0.hasPrefix(".env.") && !$0.hasSuffix(".example") && !$0.hasSuffix(".sample")) },
        { $0.hasSuffix(".pem") || $0.hasSuffix(".p12") || $0.hasSuffix(".keystore") || $0.hasSuffix(".jks") },
        { $0.hasSuffix("id_rsa") || $0.hasSuffix("id_ed25519") },
        { $0 == ".npmrc" || $0 == ".netrc" || $0 == ".pypirc" },
        { $0.hasSuffix("serviceAccount.json") || $0.hasSuffix("credentials.json") },
        { $0.hasSuffix(".mobileprovision") }
    ]

    /// Suspicious paths from the given list, twenty at most:
    /// nobody reads a long list, and the warning loses its point.
    static func suspicious(_ paths: [String]) -> [String] {
        paths.filter { path in
            let name = (path as NSString).lastPathComponent
            return rules.contains { $0(name) }
        }
        .prefix(20)
        .map { $0 }
    }
}

/// Translates typical git refusals into plain language. The raw stderr
/// is always shown, but a hint on top saves a trip to the search engine.
enum GitErrorHint {

    /// A refusal at sign-in specifically: wrong password, expired token, or nobody to ask.
    static func isAuthFailure(_ output: String) -> Bool {
        let text = output.lowercased()
        return ["authentication failed", "invalid username or password", "access denied",
                "could not read username", "terminal prompts disabled", "http basic"]
            .contains { text.contains($0) }
    }

    static func explain(_ output: String) -> String? {
        let text = output.lowercased()

        if text.contains("could not read username") || text.contains("terminal prompts disabled") {
            return "The server asked for a username and password, and none are saved. The project address starts with https — it needs a token."
                + (text.contains("github.com") ? " For GitHub the easiest way is: gh auth login." : "")
        }
        if isAuthFailure(output) {
            return "The server rejected the saved username or token — most likely the token in Keychain has expired."
                + (text.contains("github.com") ? " For GitHub the easiest way is: gh auth login." : "")
        }
        if text.contains("permission denied (publickey)") {
            return "The server rejected this Mac's SSH key. Add the public key in your account settings on the server."
        }
        if text.contains("does not appear to be a git repository") || text.contains("repository not found") {
            return "Remote repository not found: check the origin address and your access rights to it."
        }
        if text.contains("non-fast-forward") || text.contains("fetch first")
            || text.contains("updates were rejected") {
            return "The server has commits you don't have. Pull them first (git pull --rebase), then push."
        }
        if text.contains("pre-commit hook") || text.contains("hook declined") {
            return "The commit was stopped by a project hook — see its output above."
        }
        if text.contains("please tell me who you are") {
            return "Git has no name and email set: git config --global user.name \"…\" and user.email."
        }
        if text.contains("patch does not apply") || text.contains("corrupt patch") {
            return "The file changed while the hunk was being prepared for staging. Refresh the state and try again."
        }
        return nil
    }
}
