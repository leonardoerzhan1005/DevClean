import SwiftUI

struct GitHealthView: View {
    @EnvironmentObject private var model: AppModel

    @State private var summaryWidth: CGFloat = 1000
    @State private var publishTarget: DevProject? = nil
    @State private var commitTarget: DevProject? = nil

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(
                title: "Git Health",
                subtitle: model.projects.isEmpty
                    ? "Scan your folders first"
                    : "\(model.projectsAtRisk.count) of \(model.projects.count) projects need attention"
            )
            .padding(.horizontal, Theme.Space.xl).padding(.top, Theme.Space.xl).padding(.bottom, Theme.Space.l)

            if model.isScanning && model.projects.isEmpty {
                LoadingPanel(title: "Checking repositories",
                             detail: model.progress.detail,
                             hint: "Looking for projects without git, repositories without a remote, and uncommitted changes.",
                             symbol: "arrow.triangle.branch")
            } else if model.projects.isEmpty {
                EmptyStateView(
                    symbol: "arrow.triangle.branch",
                    title: "No data",
                    message: "Click “Scan” on the left — DevClean checks every project: whether it has a repository, whether a remote is set up, and whether everything is committed and pushed.",
                    actionTitle: "Scan",
                    action: { model.scan() }
                )
            } else if model.projectsAtRisk.isEmpty {
                EmptyStateView(
                    symbol: "checkmark.seal.fill",
                    title: "Everything is under control",
                    message: "Every project found has a repository with a remote address, and there are no uncommitted changes."
                )
            } else {
                GeometryReader { geo in
                    let density = RowDensity(contentWidth: geo.size.width)
                    AdaptiveScrollView {
                    VStack(alignment: .leading, spacing: Theme.Space.l) {
                        environmentBanner.appear()
                        summaryRow.appear(index: 1)
                        group(.noRepo, model.projectsWithoutGit,
                              "The code exists in a single copy. If such a project gets cleaned up or hit by `rm -rf`, there will be nothing to restore.", density)
                        group(.noCommits, model.projects.filter { $0.git.isEmptyRepo },
                              "The repository exists but has no commits — in effect, no protection either.", density)
                        group(.uncommitted, model.projectsDirty,
                              "There are changes that are not in any commit. Commit before deleting anything.", density)
                        group(.noRemote, model.projectsWithoutRemote,
                              "The repository lives only on this Mac. Worth publishing — even privately.", density)
                        group(.unpushed, model.projectsUnpushed,
                              "The commits exist, but not on the server.", density)
                    }
                    .padding(.horizontal, Theme.Space.xl)
                    .padding(.bottom, Theme.Space.xl)
                    // A fixed repository leaves its group at once,
                    // and that should read as the result of the action.
                    .animation(Theme.Motion.gentle, value: model.projectsAtRisk.count)
                    }
                }
            }
        }
        .onAppear { model.refreshGitEnvironment() }
        .gitSheets(publish: $publishTarget, commit: $commitTarget, log: $model.gitLog)
    }

    // MARK: Environment state

    /// Where this Mac can publish. The connection is detected on its own:
    /// there is nothing to ask while it exists. If it is missing, a button finishes it in the browser.
    private var environmentBanner: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s + 2) {
            if !model.gitIdentityConfigured {
                HStack(spacing: Theme.Space.s) {
                    Image(systemName: "person.crop.circle.badge.exclamationmark")
                        .font(Theme.Typo.body)
                        .foregroundStyle(Theme.danger)
                    Text("Git has no name and email set — commits cannot be created.")
                        .font(Theme.Typo.secondary)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Text("git config --global user.name \"…\"")
                        .font(Theme.Typo.mono)
                        .foregroundStyle(Theme.textTertiary)
                        .textSelection(.enabled)
                }
            }
            if model.gitAccounts.isEmpty {
                Text("Checking which servers this Mac is connected to…")
                    .font(Theme.Typo.secondary)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(model.gitAccounts) { account in
                    GitAccountRow(login: model.githubLogin, account: account)
                }
            }
        }
        .card(padding: Theme.Space.m)
    }

    private var summaryRow: some View {
        // Four tiles fit in a row only in a wide window. Narrower —
        // two rows of two: otherwise titles broke into "Not pushe / d".
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Space.m),
                                 count: summaryColumns),
                  spacing: Theme.Space.m) {
            StatTile(title: "No git", value: "\(model.projectsWithoutGit.count)",
                     caption: "not committed anywhere", symbol: "xmark.seal.fill", color: Theme.danger)
            StatTile(title: "No remote", value: "\(model.projectsWithoutRemote.count)",
                     caption: "only on this Mac", symbol: "icloud.slash.fill", color: Theme.warn)
            StatTile(title: "Has changes", value: "\(model.projectsDirty.count)",
                     caption: "not committed", symbol: "pencil.circle.fill", color: Theme.accent)
            StatTile(title: "Not pushed", value: "\(model.projectsUnpushed.count)",
                     caption: "commits are local only", symbol: "arrow.up.circle.fill", color: Theme.violet)
        }
        .background(
            GeometryReader { geo in
                Color.clear.onAppear { summaryWidth = geo.size.width }
                    .onChange(of: geo.size.width) { summaryWidth = $0 }
            }
        )
    }

    private var summaryColumns: Int { summaryWidth >= 780 ? 4 : 2 }

    // MARK: Groups

    @ViewBuilder
    private func group(_ issue: GitIssue, _ projects: [DevProject], _ explanation: String,
                       _ density: RowDensity = .full) -> some View {
        if !projects.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 9) {
                    Image(systemName: issue.symbol)
                        .font(Theme.Typo.body.weight(.semibold))
                        .foregroundStyle(issue.severity == 2 ? Theme.danger : Theme.warn)
                    Text(issue.title)
                        .font(Theme.Typo.row)
                        .foregroundStyle(Theme.textPrimary)
                    Text("· \(projects.count)")
                        .font(Theme.Typo.secondary)
                        .foregroundStyle(Theme.textTertiary)
                    Spacer()
                    Text(issue.advice)
                        .font(Theme.Typo.mono)
                        .foregroundStyle(Theme.textSecondary)
                        .textSelection(.enabled)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(Theme.stroke.opacity(1.2)))
                }
                Text(explanation)
                    .font(Theme.Typo.secondary)
                    .foregroundStyle(Theme.textSecondary)

                // Density is computed from the card width once per group,
                // so neighboring rows do not end up with different column sets.
                VStack(spacing: Theme.Space.xs) {
                    ForEach(projects.sorted { $0.totalSize > $1.totalSize }.prefix(30)) { project in
                        gitRow(project, issue: issue, density: density)
                    }
                }
            }
            .card()
        }
    }

    private func gitRow(_ project: DevProject, issue: GitIssue, density: RowDensity = .full) -> some View {
        HStack(spacing: Theme.Space.m - 2) {
            StackIcon(ecosystem: project.ecosystems.first ?? .other, size: 18)
                .frame(width: 22)
                .help(project.ecosystems.map(\.title).joined(separator: ", "))

            VStack(alignment: .leading, spacing: 1) {
                // The project name is what the row is recognized by. It does not wrap
                // and does not shrink below the minimum; everything else yields.
                Text(project.name)
                    .font(Theme.Typo.body.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                HStack(spacing: Theme.Space.xs) {
                    if let address = project.git.remoteURL.flatMap(GitHosting.parse) {
                        ServerMark(kind: GitHosting.kind(ofHost: address.host, accounts: model.gitAccounts), size: 10)
                    }
                    Text(project.displayPath)
                        .font(Theme.Typo.caption)
                        .lineLimit(1).truncationMode(.middle)
                }
                .foregroundStyle(Theme.textTertiary)
            }
            .frame(minWidth: 130, alignment: .leading)
            .layoutPriority(1)

            Spacer(minLength: Theme.Space.s)

            // When space is tight the detail and the activity label go: the action
            // and the size matter more, and a button reading "Creat…" is useless.
            if density == .full { detail(for: project, issue: issue) }

            if density.showsActivity {
                Pill(text: project.activity.title,
                     color: Theme.activityColor(project.activity),
                     symbol: project.activity.symbol)
            }

            Text(project.totalSize.formattedBytes)
                .font(Theme.Typo.metric(11.5))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                // 70pt did not fit "423.2 MB": the text pushed the column wide and
                // shifted the button, so in neighboring rows it was
                // clipped differently — "Create rep…", "Create repo…".
                .frame(width: 84, alignment: .trailing)

            GitIssueButton(project: project, issue: issue,
                           commit: { commitTarget = project }, publish: { publishTarget = project })

            if project.git.isRepo {
                Button {
                    model.openRepo(project)
                } label: {
                    Image(systemName: "arrow.triangle.pull")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
                .help("Open in the client: choose files and hunks to commit")
            }

            Button {
                Cleaner.openInTerminal(project.url)
            } label: {
                Image(systemName: "terminal")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textTertiary)
            }
            .buttonStyle(.plain)
            .help("Open in Terminal and do it by hand")
        }
        .padding(.vertical, 4).padding(.horizontal, 8)
    }

    @ViewBuilder
    private func detail(for project: DevProject, issue: GitIssue) -> some View {
        switch issue {
        case .uncommitted:
            Pill(text: "\(plural(project.git.dirtyFiles, "file", "files"))", color: Theme.accent)
        case .unpushed:
            Pill(text: "\(plural(project.git.ahead, "commit", "commits")) ahead", color: Theme.violet)
        case .noRemote:
            if let branch = project.git.branch {
                Pill(text: branch, color: Theme.teal, symbol: "arrow.triangle.branch")
            }
        case .noRepo:
            Pill(text: "\(plural(project.sourceFileCount, "file", "files"))", color: Theme.textTertiary)
        case .noCommits:
            Pill(text: "0 commits", color: Theme.danger)
        }
    }
}
