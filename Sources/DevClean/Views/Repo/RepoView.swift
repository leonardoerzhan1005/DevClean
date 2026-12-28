import SwiftUI

/// The client screen: changed files and the commit box on the left, the diff on the right;
/// the second tab holds history with the graph.
///
/// The layout repeats what Tower and Fork have taught people, because it is
/// the only order in which the eye follows the work:
/// what changed → what exactly changed → what to write in the commit.
struct RepoView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        // The client's state lives in AppModel and survives leaving for another
        // section: a typed commit message must not be lost just because
        // the user glanced at "Projects".
        RepoScreen(repo: model.repoModel, history: model.repoModel.history)
    }
}

private struct RepoScreen: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var repo: RepoModel
    @ObservedObject var history: RepoHistoryModel

    @State private var newBranchName = ""
    @State private var creatingBranch = false
    @State private var publishTarget: DevProject? = nil
    @State private var branchToDelete: GitBranch? = nil

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, Theme.Space.xl)
                .padding(.top, Theme.Space.xl)
                .padding(.bottom, Theme.Space.l)

            if repo.url == nil {
                picker
            } else {
                content
                    .padding(.horizontal, Theme.Space.xl)
                    .padding(.bottom, Theme.Space.xl)
            }
        }
        .sheet(item: $repo.log) { log in
            GitLogSheet(log: log, onSwitchToSSH: { repo.switchToSSHAndPush($0) })
        }
        .sheet(item: $publishTarget) { PublishSheet(project: $0) }
        .sheet(item: $model.gitLog) { GitLogSheet(log: $0) }
        // Publishing goes through the shared model: when it finishes, reread the repository.
        .onChange(of: model.gitBusyProject) { busy in
            if busy == nil { repo.reload(silently: true) }
        }
        .sheet(isPresented: $creatingBranch) {
            NewBranchSheet(name: $newBranchName) { checkout in
                repo.createBranch(newBranchName, checkout: checkout)
                newBranchName = ""
            }
        }
        .confirmationDialog("Delete branch “\(branchToDelete?.name ?? "")”?",
                            isPresented: Binding(get: { branchToDelete != nil },
                                                 set: { if !$0 { branchToDelete = nil } })) {
            Button("Delete", role: .destructive) {
                if let branch = branchToDelete { repo.deleteBranch(branch, force: false) }
                branchToDelete = nil
            }
            Button("Delete even if not merged", role: .destructive) {
                if let branch = branchToDelete { repo.deleteBranch(branch, force: true) }
                branchToDelete = nil
            }
            Button("Cancel", role: .cancel) { branchToDelete = nil }
        } message: {
            Text("Git refuses a regular delete if the branch still has commits that exist nowhere else.")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch repo.tab {
        case .changes:
            HStack(spacing: Theme.Space.l) {
                VStack(spacing: Theme.Space.m) {
                    AdaptiveScrollView {
                        ChangesPanel(repo: repo)
                            .padding(.bottom, Theme.Space.s)
                    }
                    .scrollIndicators(.never)
                    CommitBox(repo: repo)
                }
                .frame(width: 330)

                DiffView(repo: repo)
            }
        case .history:
            HistoryView(repo: repo, history: history)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Theme.Space.s) {
                    Text(repo.url == nil ? "Repository" : repo.name)
                        .font(Theme.Typo.title)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if !model.repositories.isEmpty {
                        switcher
                    }
                }
                Text(subtitle)
                    .font(Theme.Typo.secondary)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: Theme.Space.s)

            if repo.url != nil {
                tabs
                branchMenu
                statusPills
                networkButtons
            }
        }
    }

    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach(RepoModel.Tab.allCases) { tab in
                Button(tab.title) {
                    withAnimation(Theme.Motion.snappy) { repo.tab = tab }
                }
                .buttonStyle(.plain)
                .font(Theme.Typo.secondary.weight(repo.tab == tab ? .semibold : .regular))
                .foregroundStyle(repo.tab == tab ? Theme.textPrimary : Theme.textSecondary)
                .padding(.horizontal, Theme.Space.s + 2)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                        .fill(repo.tab == tab ? Theme.cardHover : .clear)
                )
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.s, style: .continuous)
            .fill(Theme.card.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.s, style: .continuous)
            .strokeBorder(Theme.stroke, lineWidth: 1))
        .fixedSize()
    }

    /// Branches, creating, deleting and restoring stashes — all in one
    /// menu: these are rare actions and do not need a permanent panel.
    private var branchMenu: some View {
        Menu {
            if !repo.localBranches.isEmpty {
                Section("Local") {
                    ForEach(repo.localBranches) { branch in
                        Button {
                            if !branch.isCurrent { repo.checkout(branch) }
                        } label: {
                            Label(branch.isCurrent ? "\(branch.name) — current" : branch.name,
                                  systemImage: branch.isCurrent ? "checkmark" : "arrow.triangle.branch")
                        }
                    }
                }
            }
            if !repo.remoteBranches.isEmpty {
                Section("Remote") {
                    ForEach(repo.remoteBranches.prefix(20)) { branch in
                        Button(branch.name) { repo.checkout(branch) }
                    }
                }
            }

            Divider()
            Button("Create branch…") { creatingBranch = true }
            if repo.localBranches.contains(where: { !$0.isCurrent }) {
                Menu("Delete branch") {
                    ForEach(repo.localBranches.filter { !$0.isCurrent }) { branch in
                        Button(branch.name) { branchToDelete = branch }
                    }
                }
            }

            if !repo.stashes.isEmpty {
                Divider()
                Menu("Stashes") {
                    ForEach(repo.stashes) { entry in
                        Menu(entry.message.isEmpty ? entry.name : entry.message) {
                            Button("Restore to working copy") { repo.popStash(entry) }
                            Button("Delete", role: .destructive) { repo.dropStash(entry) }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.triangle.branch").font(.system(size: 11))
                Text(repo.copy.branchTitle)
                    .font(Theme.Typo.secondary.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(Theme.textPrimary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .padding(.horizontal, Theme.Space.s)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
            .fill(Theme.card.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
            .strokeBorder(Theme.stroke, lineWidth: 1))
        .disabled(repo.busy != nil)
        .help("Branches, stashes and creating a new branch")
    }

    @ViewBuilder
    private var networkButtons: some View {
        if let busy = repo.busy {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                VStack(alignment: .leading, spacing: 0) {
                    Text(busy)
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    if let detail = repo.busyDetail {
                        Text(detail)
                            .font(Theme.Typo.caption)
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(width: 210, alignment: .leading)
        } else if model.gitBusyProject != nil {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Publishing…")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(width: 210, alignment: .leading)
        } else if !repo.hasRemote {
            // No server — nowhere to push. Instead of push, offer to choose where to publish.
            Button("Publish…") { publishTarget = currentProject }
                .buttonStyle(PrimaryButtonStyle())
                .fixedSize()
                .help("The project is only on this Mac. Choose GitHub, GitLab or a custom address.")
        } else {
            Button {
                repo.fetch()
            } label: {
                Image(systemName: "arrow.down.circle").font(.system(size: 13))
            }
            .buttonStyle(SoftButtonStyle())
            .help("git fetch --prune: see what is new on the server")

            if repo.copy.behind > 0 {
                Button("Pull") { repo.pull() }
                    .buttonStyle(SoftButtonStyle(tint: Theme.warn))
                    .fixedSize()
                    .help("git pull --ff-only")
            }

            Button(repo.copy.hasUpstream ? "Push" : "Push and set upstream") {
                repo.push()
            }
            .buttonStyle(PrimaryButtonStyle())
            .fixedSize()
            .disabled(repo.copy.isEmptyRepo)
            .contextMenu {
                Button("Force push and overwrite (--force-with-lease)", role: .destructive) {
                    repo.push(force: true)
                }
            }
        }
    }

    /// The open repository as a project — for the publish sheet.
    private var currentProject: DevProject? {
        guard let url = repo.url else { return nil }
        if let known = model.projects.first(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) {
            var fresh = known
            fresh.git = GitInspector.inspect(url)
            return fresh
        }
        var project = DevProject(url: url, name: repo.name)
        project.git = GitInspector.inspect(url)
        return project
    }

    private var subtitle: String {
        guard repo.url != nil else {
            return model.repositories.isEmpty
                ? "Scan your folders first — the client opens the repositories it finds"
                : "Select a repository"
        }
        if repo.copy.isEmptyRepo { return "No commits · \(repo.copy.branchTitle)" }
        var parts: [String] = []
        if let upstream = repo.copy.upstream { parts.append("→ \(upstream)") }
        else if !repo.hasRemote { parts.append("only on this Mac") }
        else { parts.append("branch not pushed yet") }
        if !repo.stashes.isEmpty {
            parts.append(plural(repo.stashes.count, "stash",
                                "stashes"))
        }
        return parts.joined(separator: " · ")
    }

    private var switcher: some View {
        Menu {
            ForEach(model.repositories) { project in
                Button(project.name) { model.openRepo(project) }
            }
        } label: {
            Image(systemName: "chevron.down.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textTertiary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Switch repository")
    }

    @ViewBuilder
    private var statusPills: some View {
        if repo.copy.ahead > 0 {
            Pill(text: "↑\(repo.copy.ahead)", color: Theme.violet)
                .help("Commits not pushed to the server")
        }
        if repo.copy.behind > 0 {
            Pill(text: "↓\(repo.copy.behind)", color: Theme.warn)
                .help("Commits on the server that are not here")
        }
        if repo.copy.isClean && repo.busy == nil && repo.tab == .changes {
            Pill(text: "Clean", color: Theme.good, symbol: "checkmark")
        }
    }

    // MARK: Repository picker

    @ViewBuilder
    private var picker: some View {
        if model.repositories.isEmpty {
            EmptyStateView(
                symbol: "arrow.triangle.pull",
                title: "No repositories found",
                message: "The client works with projects the scanner has found. Click “Scan” on the left and all your repositories will appear here.",
                actionTitle: "Scan",
                action: { model.scan() })
        } else {
            AdaptiveScrollView {
                VStack(spacing: 0) {
                    ForEach(model.repositories) { project in
                        PanelRow(action: { model.openRepo(project) }) {
                            HStack(spacing: Theme.Space.m) {
                                StackIcon(ecosystem: project.ecosystems.first ?? .other, size: 18)
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(project.name)
                                        .font(Theme.Typo.body.weight(.medium))
                                        .foregroundStyle(Theme.textPrimary)
                                    Text(project.displayPath)
                                        .font(Theme.Typo.caption)
                                        .foregroundStyle(Theme.textTertiary)
                                        .lineLimit(1).truncationMode(.middle)
                                }
                                Spacer()
                                if project.git.dirtyFiles > 0 {
                                    Pill(text: plural(project.git.dirtyFiles, "change", "changes"), color: Theme.accent)
                                }
                                if project.git.ahead > 0 {
                                    Pill(text: "↑\(project.git.ahead)", color: Theme.violet)
                                }
                                if let branch = project.git.branch {
                                    Pill(text: branch, color: Theme.teal, symbol: "arrow.triangle.branch")
                                }
                            }
                            .padding(.vertical, 3)
                        }
                        .padding(.horizontal, Theme.Space.m)
                        .padding(.vertical, Theme.Space.s)
                        if project.id != model.repositories.last?.id {
                            Rectangle().fill(Theme.separator).frame(height: 1)
                                .padding(.leading, Theme.Space.m)
                        }
                    }
                }
                .background(GlassPanel(radius: Theme.Radius.m))
                .padding(.horizontal, Theme.Space.xl)
                .padding(.bottom, Theme.Space.xl)
            }
        }
    }
}

// MARK: - New branch

struct NewBranchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var name: String
    var create: (_ checkout: Bool) -> Void

    @State private var checkout = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New branch")
                .font(Theme.Typo.section)
                .foregroundStyle(Theme.textPrimary)

            Text("The branch is created from the current HEAD. Uncommitted changes stay in place — they do not belong to a branch and come along with you.")
                .font(Theme.Typo.secondary)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            TextField("feature/name", text: $name)
                .textFieldStyle(.roundedBorder)
                .font(Theme.Typo.body)

            Toggle("Switch to it right away", isOn: $checkout)
                .toggleStyle(.checkbox)
                .font(Theme.Typo.secondary)

            HStack {
                Button("Cancel") { dismiss() }
                    .buttonStyle(SoftButtonStyle())
                Spacer()
                Button("Create") {
                    create(checkout)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(Theme.Space.xl)
        .frame(width: 420)
        .background(Theme.sheet)
    }
}
