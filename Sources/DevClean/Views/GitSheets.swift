import SwiftUI

// Sheets and buttons for git actions. Both "Git Health" and "Projects" use them,
// so they live apart from the screens.

// MARK: - A button that fixes one problem

struct GitIssueButton: View {
    @EnvironmentObject private var model: AppModel
    var project: DevProject
    var issue: GitIssue
    var commit: () -> Void
    var publish: () -> Void

    var body: some View {
        if model.gitBusyProject == project.id {
            ProgressView().controlSize(.small).frame(width: 118)
        } else {
            Group {
                switch issue {
                case .noRepo, .noCommits:
                    Button("Create repository") { model.perform(.initialize, on: project) }
                        .disabled(!model.gitIdentityConfigured)
                case .uncommitted:
                    Button("Commit…", action: commit)
                        .disabled(!model.gitIdentityConfigured)
                case .noRemote:
                    Button("Publish…", action: publish)
                case .unpushed:
                    Button("Push") { model.perform(.push, on: project) }
                }
            }
            .buttonStyle(SoftButtonStyle(tint: Theme.accent))
            .fixedSize()
            .disabled(model.gitBusyProject != nil)
        }
    }
}

/// The commit, publish and log sheets — the same on every screen.
private struct GitSheets: ViewModifier {
    @EnvironmentObject private var model: AppModel
    @Binding var publish: DevProject?
    @Binding var commit: DevProject?
    @Binding var log: GitActionLog?

    func body(content: Content) -> some View {
        content
            .sheet(item: $publish) { PublishSheet(project: $0) }
            .sheet(item: $commit) { CommitSheet(project: $0) }
            .sheet(item: $log) { shown in
                GitLogSheet(log: shown, onSwitchToSSH: { address in
                    guard let project = model.projects.first(where: { $0.url.path == shown.projectPath }) else { return }
                    model.perform(.switchToSSHAndPush(address), on: project)
                })
            }
    }
}

extension View {
    func gitSheets(publish: Binding<DevProject?>, commit: Binding<DevProject?>, log: Binding<GitActionLog?>) -> some View {
        modifier(GitSheets(publish: publish, commit: commit, log: log))
    }
}

// MARK: - Account and its connection

/// A "server — account — how it is connected" row. A disconnected one gets a button
/// that finishes connecting in the browser.
struct GitAccountRow: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var login: GitHubLogin
    var account: GitAccount
    @State private var hint: String? = nil

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.s) {
            Circle()
                .fill(account.isConnected ? Theme.accent : Theme.textTertiary)
                .frame(width: 8, height: 8)
            ServerMark(kind: account.kind, size: 14)
                .foregroundStyle(account.isConnected ? Theme.textPrimary : Theme.textTertiary)
            Text(account.title)
                .font(Theme.Typo.body.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize()
            Text(status)
                .font(Theme.Typo.secondary)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: Theme.Space.s)
            if !account.isConnected { actions }
        }
        .onChange(of: login.phase) { phase in
            if account.kind == .github, phase == .done { model.refreshGitEnvironment() }
        }
    }

    private var status: String {
        if account.kind == .github, !account.isConnected {
            switch login.phase {
            case .starting: return "Requesting a sign-in code…"
            case .waiting(let code):
                return "Code \(code) copied. Paste it on the GitHub page that just opened and confirm the sign-in."
            case .failed(let message): return message
            case .done: return "Signed in, checking…"
            case .idle: break
            }
        }
        return hint ?? account.note
    }

    @ViewBuilder
    private var actions: some View {
        if account.kind == .github, login.isRunning {
            Button("Cancel") { login.cancel() }
                .buttonStyle(SoftButtonStyle())
                .fixedSize()
        } else if account.kind != .other {
            if account.kind == .gitlab, hint != nil {
                Button("Check") { model.refreshGitEnvironment() }
                    .buttonStyle(SoftButtonStyle())
                    .fixedSize()
            }
            Button("Connect in browser") { hint = model.bindInBrowser(account) }
                .buttonStyle(SoftButtonStyle(tint: Theme.accent))
                .fixedSize()
                .help(account.kind == .github
                      ? "Opens the GitHub sign-in page. Your password is never entered in DevClean."
                      : "Opens the GitLab keys page; this Mac's key will already be on the clipboard.")
        }
    }
}

// MARK: - Shared sheet parts

/// Input field. A snapshot does not draw the system field, so plain text goes there instead.
private struct SheetField: View {
    @Environment(\.isSnapshotRendering) private var isSnapshot
    var placeholder: String
    @Binding var text: String
    var mono = false

    var body: some View {
        if isSnapshot {
            Text(text.isEmpty ? placeholder : text)
                .font(mono ? Theme.Typo.mono : Theme.Typo.body)
                .foregroundStyle(text.isEmpty ? Theme.textTertiary : Theme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.06)))
        } else {
            TextField(placeholder, text: $text)
                .textFieldStyle(.roundedBorder)
                .font(mono ? Theme.Typo.mono : Theme.Typo.body)
        }
    }
}

private struct ChoiceChip: View {
    var title: String
    var isOn: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.Typo.body.weight(.semibold))
                .foregroundStyle(isOn ? Color.white : Theme.textSecondary)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(isOn ? Theme.accent : Color.white.opacity(0.06)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Warning about files that look like keys and passwords.
private struct SecretsNotice: View {
    var checking: Bool
    var secrets: [String]
    var isPublic: Bool

    var body: some View {
        if checking {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Checking whether secrets would end up in the repository…")
                    .font(Theme.Typo.secondary)
                    .foregroundStyle(Theme.textSecondary)
            }
        } else if !secrets.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.octagon.fill").foregroundStyle(Theme.danger)
                    Text("These files will go into the repository — check that they contain no keys:")
                        .font(Theme.Typo.secondary.weight(.semibold))
                        .foregroundStyle(Theme.danger)
                }
                ForEach(secrets.prefix(8), id: \.self) { file in
                    Text("  \(file)")
                        .font(Theme.Typo.mono)
                        .foregroundStyle(Theme.danger)
                        .lineLimit(1).truncationMode(.middle)
                }
                if secrets.count > 8 {
                    Text("  and \(secrets.count - 8) more")
                        .font(Theme.Typo.secondary)
                        .foregroundStyle(Theme.danger)
                }
                if isPublic {
                    Text("The repository is public — everyone will see its contents.")
                        .font(Theme.Typo.caption.weight(.semibold))
                        .foregroundStyle(Theme.danger)
                }
            }
            .padding(Theme.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous).fill(Theme.danger.opacity(0.1)))
        } else {
            HStack(spacing: 7) {
                Image(systemName: "checkmark.shield.fill").foregroundStyle(Theme.good)
                Text("No suspicious files with secrets found.")
                    .font(Theme.Typo.secondary)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }
}

// MARK: - Publishing

struct PublishSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var project: DevProject
    @State private var repoName: String
    @State private var isPrivate = true
    /// The user's choice. Until they touch anything, take the account
    /// that already holds most of their projects.
    @State private var picked: String? = nil
    @State private var address = ""
    @State private var secrets: [String] = []
    @State private var checking = true

    private static let custom = "custom address"

    init(project: DevProject) {
        self.project = project
        _repoName = State(initialValue: GitHosting.repoName(from: project.name))
        // A snapshot is drawn at once and will not wait for the background check — run it in place.
        if CommandLine.arguments.contains(where: { $0.hasPrefix("--snapshot=") }) {
            _secrets = State(initialValue: GitActions.secretsAboutToBeCommitted(in: project))
            _checking = State(initialValue: false)
        }
    }

    /// GitHub and GitLab are always shown so they can be connected;
    /// other servers only if there is already access to them.
    private var choices: [GitAccount] {
        model.gitAccounts.filter { $0.canCreate || ["github.com", "gitlab.com"].contains($0.host) }
    }

    private var selection: String {
        picked ?? model.preferredGitAccount?.id ?? choices.first?.id ?? Self.custom
    }

    private var account: GitAccount? { choices.first { $0.id == selection } }
    private var cleanName: String { GitHosting.repoName(from: repoName) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Publish “\(project.name)”")
                .font(Theme.Typo.section)
                .foregroundStyle(Theme.textPrimary)

            FlowRow(spacing: 8) {
                ForEach(choices) { choice in
                    ChoiceChip(title: choice.title, isOn: selection == choice.id) { picked = choice.id }
                }
                ChoiceChip(title: "Custom address", isOn: selection == Self.custom) { picked = Self.custom }
            }

            if let account {
                accountBlock(account)
            } else if model.gitAccounts.isEmpty && selection != Self.custom {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Checking what this Mac is connected to…")
                        .font(Theme.Typo.secondary)
                        .foregroundStyle(Theme.textSecondary)
                }
            } else {
                customBlock
            }

            Text("If the project has no .gitignore, one is created for your stack — otherwise dependencies would end up in the repository.")
                .font(Theme.Typo.secondary)
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)

            SecretsNotice(checking: checking, secrets: secrets,
                          isPublic: account?.kind == .github && !isPrivate)

            HStack {
                Button("Cancel") { dismiss() }
                    .buttonStyle(SoftButtonStyle())
                Spacer()
                Button(confirmTitle) {
                    if let account {
                        model.perform(.publish(account: account, name: cleanName, isPrivate: isPrivate), on: project)
                    } else {
                        model.perform(.attach(address), on: project)
                    }
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle(tint: account?.kind == .github && !isPrivate ? Theme.warn : Theme.accent))
                .disabled(!canConfirm)
            }
        }
        .padding(Theme.Space.xl)
        .frame(width: 520)
        .background(Theme.sheet)
        .onAppear { if model.gitAccounts.isEmpty { model.refreshGitEnvironment() } }
        .task {
            let found = await Task.detached(priority: .userInitiated) {
                GitActions.secretsAboutToBeCommitted(in: project)
            }.value
            secrets = found
            checking = false
        }
    }

    @ViewBuilder
    private func accountBlock(_ account: GitAccount) -> some View {
        GitAccountRow(login: model.githubLogin, account: account)

        if account.canCreate {
            Text(account.kind == .github
                 ? "DevClean will create a repository on GitHub and push the project to it."
                 : "GitLab creates a private project itself on the first push. You can give others access later in its settings.")
                .font(Theme.Typo.secondary)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 5) {
                Text("Repository name")
                    .font(Theme.Typo.secondary)
                    .foregroundStyle(Theme.textSecondary)
                SheetField(placeholder: "name in Latin letters", text: $repoName)
                Text(cleanName.isEmpty ? "The name must use Latin letters." : account.remote(for: cleanName))
                    .font(Theme.Typo.mono)
                    .foregroundStyle(cleanName.isEmpty ? Theme.danger : Theme.textTertiary)
                    .lineLimit(1).truncationMode(.middle)
                    .textSelection(.enabled)
            }

            if account.kind == .github {
                HStack(spacing: 8) {
                    ChoiceChip(title: "Private", isOn: isPrivate) { isPrivate = true }
                    ChoiceChip(title: "Public", isOn: !isPrivate) { isPrivate = false }
                }
            }
        } else if account.isConnected {
            Text("DevClean cannot create repositories on this server. Create an empty repository there and choose “Custom address”.")
                .font(Theme.Typo.secondary)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var customBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("The project will be connected to this address and pushed there. The repository at that address must already exist and be empty.")
                .font(Theme.Typo.secondary)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            SheetField(placeholder: "git@gitlab.com:name/project.git", text: $address, mono: true)
            if !address.trimmingCharacters(in: .whitespaces).isEmpty, !GitHosting.isSafeRemote(address) {
                Text("This does not look like a repository address.")
                    .font(Theme.Typo.secondary)
                    .foregroundStyle(Theme.danger)
            }
        }
    }

    private var confirmTitle: String {
        guard let account else { return "Connect and push" }
        if account.kind == .github { return isPrivate ? "Create private and push" : "Create public and push" }
        return "Create and push"
    }

    private var canConfirm: Bool {
        guard !checking else { return false }
        if let account { return account.canCreate && !cleanName.isEmpty }
        return selection == Self.custom && GitHosting.isSafeRemote(address)
    }
}

// MARK: - Commit

struct CommitSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("commitAlsoPushes") private var alsoPush = false

    var project: DevProject
    @State private var message = "Save current state"
    @State private var files: [String] = []
    @State private var secrets: [String] = []
    @State private var checking = true

    init(project: DevProject) {
        self.project = project
        if CommandLine.arguments.contains(where: { $0.hasPrefix("--snapshot=") }) {
            _files = State(initialValue: GitActions.changedFiles(in: project))
            _checking = State(initialValue: false)
        }
    }

    private var remote: RemoteAddress? { project.git.remoteURL.flatMap(GitHosting.parse) }
    private var willPush: Bool { alsoPush && project.git.hasRemote }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Commit “\(project.name)”")
                .font(Theme.Typo.section)
                .foregroundStyle(Theme.textPrimary)

            Text("\(plural(project.git.dirtyFiles, "changed file", "changed files")) will go into one commit. Files in .gitignore are not touched.")
                .font(Theme.Typo.secondary)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if !files.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(files.prefix(8), id: \.self) { line in
                        Text(line)
                            .font(Theme.Typo.mono)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    if files.count > 8 {
                        Text("and \(files.count - 8) more")
                            .font(Theme.Typo.secondary)
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .padding(Theme.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous).fill(Color.white.opacity(0.04)))
            }

            SheetField(placeholder: "Commit message", text: $message)

            if project.git.hasRemote {
                HStack(alignment: .top, spacing: Theme.Space.s) {
                    SelectBox(isOn: alsoPush) { alsoPush.toggle() }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Push to the server right away")
                            .font(Theme.Typo.body)
                            .foregroundStyle(Theme.textPrimary)
                        HStack(spacing: Theme.Space.xs + 1) {
                            if let remote {
                                ServerMark(kind: GitHosting.kind(ofHost: remote.host, accounts: model.gitAccounts), size: 11)
                            }
                            Text(remote.map { "\($0.host)/\($0.owner)/\($0.name)" } ?? (project.git.remoteURL ?? ""))
                                .font(Theme.Typo.mono)
                                .lineLimit(1).truncationMode(.middle)
                        }
                        .foregroundStyle(Theme.textTertiary)
                    }
                }
            } else {
                Text("The project is not published anywhere yet — the commit will stay only on this Mac.")
                    .font(Theme.Typo.secondary)
                    .foregroundStyle(Theme.textTertiary)
            }

            if checking || !secrets.isEmpty {
                SecretsNotice(checking: checking, secrets: secrets, isPublic: false)
            }

            HStack {
                Button("Cancel") { dismiss() }
                    .buttonStyle(SoftButtonStyle())
                Spacer()
                Button(willPush ? "Commit and push" : "Commit") {
                    model.perform(.commitAll(message, push: willPush), on: project)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(message.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(Theme.Space.xl)
        .frame(width: 480)
        .background(Theme.sheet)
        .task {
            let found = await Task.detached(priority: .userInitiated) {
                (GitActions.changedFiles(in: project), GitActions.secretsAboutToBeCommitted(in: project))
            }.value
            files = found.0
            // Only secrets among the changed files matter: the rest is already in history.
            let changed = Set(found.0.map { String($0.dropFirst(3)) })
            secrets = found.1.filter { changed.contains($0) }
            checking = false
        }
    }
}

// MARK: - Log

struct GitLogSheet: View {
    @Environment(\.dismiss) private var dismiss
    var log: GitActionLog
    /// Retry the push over SSH. The button is there only when it would help.
    var onSwitchToSSH: ((String) -> Void)? = nil

    private var sshRemote: String? {
        guard !log.success, onSwitchToSSH != nil else { return nil }
        return log.sshRemote
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: log.success ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .font(Theme.Typo.section.weight(.regular))
                    .foregroundStyle(log.success ? Theme.good : Theme.danger)
                VStack(alignment: .leading, spacing: 1) {
                    Text(log.title)
                        .font(Theme.Typo.section)
                        .foregroundStyle(Theme.textPrimary)
                    Text(log.project)
                        .font(Theme.Typo.secondary)
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            if let text = log.url, let url = URL(string: text.hasPrefix("http") ? text : "https://\(text)"),
               text.hasPrefix("http") || text.contains(".") {
                Link(text, destination: url)
                    .font(Theme.Typo.secondary)
            }

            ScrollView {
                Text(log.log.isEmpty ? "The command finished with no output." : log.log)
                    .font(Theme.Typo.mono)
                    .foregroundStyle(Theme.textSecondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 180)
            .card(padding: Theme.Space.m)

            if let sshRemote {
                VStack(alignment: .leading, spacing: 4) {
                    Text("This Mac is already connected to the server over SSH. You can switch the project's address to SSH and push again — no token needed.")
                        .font(Theme.Typo.secondary)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(sshRemote)
                        .font(Theme.Typo.mono)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1).truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }

            if !log.success, log.fallback != nil {
                Text("That did not work automatically. You can create an empty project on the website, then publish again with “Custom address”.")
                    .font(Theme.Typo.secondary)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                if !log.success, let page = log.fallback {
                    Button("Open in browser") { NSWorkspace.shared.open(page) }
                        .buttonStyle(SoftButtonStyle(tint: Theme.accent))
                }
                Spacer()
                if let sshRemote {
                    Button("Close") { dismiss() }
                        .buttonStyle(SoftButtonStyle())
                    Button("Switch to SSH and push") {
                        dismiss()
                        // The sheet needs time to close: the next one shows the result.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onSwitchToSSH?(sshRemote) }
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: Theme.accent))
                } else {
                    Button("Close") { dismiss() }
                        .buttonStyle(PrimaryButtonStyle())
                }
            }
        }
        .padding(Theme.Space.xl)
        .frame(width: 520)
        .background(Theme.sheet)
    }
}
