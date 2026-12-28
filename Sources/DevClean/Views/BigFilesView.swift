import SwiftUI

struct BigFilesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var categoryFilter: DiskCategory? = nil
    @State private var search = ""

    private var files: [BigFile] {
        var list = model.filteredBigFiles
        if let categoryFilter { list = list.filter { $0.category == categoryFilter } }
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        if !query.isEmpty {
            list = list.filter { $0.name.lowercased().contains(query) || $0.displayPath.lowercased().contains(query) }
        }
        return list
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, Theme.Space.xl).padding(.top, Theme.Space.xl).padding(.bottom, Theme.Space.m)

            if model.isScanningBigFiles {
                LoadingPanel(
                    title: "Looking for large files",
                    detail: model.sideProgress.detail.isEmpty ? "scanning dev folders" : "checking \(model.sideProgress.detail)",
                    hint: "Only dev folders are scanned and dependencies are skipped, so the search takes seconds, not minutes.",
                    symbol: "doc.viewfinder.fill")
            } else if model.bigFiles.isEmpty {
                EmptyStateView(
                    symbol: "doc.viewfinder",
                    title: "No large files found",
                    message: "No files larger than \(model.bigFilesMinimumMB) MB in your dev folders. Try lowering the threshold or adding folders in Settings.",
                    actionTitle: "Search again",
                    action: { model.scanBigFiles() })
            } else if files.isEmpty {
                NoMatchesView(
                    message: "Files were found, but none of them match the current filters: type, search, age and showing build contents.") {
                    withAnimation(Theme.Motion.gentle) {
                        categoryFilter = nil
                        search = ""
                        model.bigFilesShowBuildOutput = true
                        model.bigFilesOlderThanMonths = 0
                    }
                }
            } else {
                AdaptiveScrollView {
                    LazyVStack(spacing: Theme.Space.xs + 1) {
                        ForEach(Array(files.enumerated()), id: \.element.id) { index, file in
                            row(file).appear(index: min(index, 9))
                        }
                    }
                    .padding(.horizontal, Theme.Space.xl)
                    .padding(.bottom, model.selectedCount > 0 ? 80 : Theme.Space.xl)
                    // The size threshold and the type filter change what is in the list.
                    .animation(Theme.Motion.gentle, value: files.map(\.id))
                }
            }
        }
        .onAppear { model.scanBigFilesIfNeeded() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionHeader(
                title: "Large Files",
                subtitle: "\(plural(files.count, "file", "files")) · \(files.reduce(0) { $0 + $1.size }.formattedBytes)",
                trailing: AnyView(
                    HStack(spacing: 8) {
                        Picker("", selection: Binding(
                            get: { model.bigFilesMinimumMB },
                            set: { model.bigFilesMinimumMB = $0; model.scanBigFiles() })) {
                            Text("50 MB+").tag(50)
                            Text("100 MB+").tag(100)
                            Text("500 MB+").tag(500)
                            Text("1 GB+").tag(1024)
                        }
                        .labelsHidden()
                        .frame(width: 110)
                        Button("Refresh") { model.scanBigFiles() }
                            .buttonStyle(SoftButtonStyle(tint: Theme.accent))
                    })
            )

            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(Theme.Typo.secondary).foregroundStyle(Theme.textTertiary)
                    TextField("Search", text: $search)
                        .textFieldStyle(.plain).font(Theme.Typo.body)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(Theme.card))
                .overlay(Capsule().strokeBorder(Theme.stroke, lineWidth: 1))
                .frame(width: 200)

                chip("All types", categoryFilter == nil, Theme.textSecondary) { categoryFilter = nil }
                ForEach(presentCategories, id: \.self) { category in
                    chip(category.title, categoryFilter == category, Theme.categoryColor(category)) {
                        categoryFilter = (categoryFilter == category) ? nil : category
                    }
                }

                Spacer()

                Toggle("Show build output", isOn: Binding(
                    get: { model.bigFilesShowBuildOutput },
                    set: { model.bigFilesShowBuildOutput = $0 }))
                    .toggleStyle(.checkbox)
                    .font(Theme.Typo.secondary)
                    .foregroundStyle(Theme.textSecondary)
                    .help("Files inside build, dist, node_modules — the Projects section already counts them")

                Picker("", selection: Binding(
                    get: { model.bigFilesOlderThanMonths },
                    set: { model.bigFilesOlderThanMonths = $0 })) {
                    Text("Any age").tag(0)
                    Text("Older than 6 months").tag(6)
                    Text("Older than a year").tag(12)
                }
                .labelsHidden()
                .frame(width: 140)
            }
        }
    }

    private var presentCategories: [DiskCategory] {
        let present = Set(model.filteredBigFiles.map(\.category))
        return DiskCategory.allCases.filter { present.contains($0) }
    }

    private func chip(_ title: String, _ isOn: Bool, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Theme.Typo.secondary.weight(isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? .white : color)
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(Capsule().fill(isOn ? color : color.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }

    private func row(_ file: BigFile) -> some View {
        HStack(spacing: 11) {
            SelectBox(isOn: model.isSelected(file.id)) { model.toggle(file.id) }

            RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                .fill(Theme.categoryColor(file.category).opacity(0.18))
                .frame(width: 30, height: 30)
                .overlay(
                    Text(file.url.pathExtension.uppercased().prefix(4))
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.categoryColor(file.category))
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(file.name)
                    .font(Theme.Typo.body.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1).truncationMode(.middle)
                Text(file.folder)
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1).truncationMode(.middle)
            }

            Spacer()

            Pill(text: file.category.title, color: Theme.categoryColor(file.category))

            Text("modified \(file.modified.relativeText)")
                .font(Theme.Typo.caption)
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 128, alignment: .trailing)

            Text(file.size.formattedBytes)
                .font(Theme.Typo.metric(13))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 80, alignment: .trailing)

            Button { Cleaner.revealInFinder(file.url) } label: {
                Image(systemName: "folder").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.textTertiary)
            }
            .buttonStyle(.plain)
            .help("Show in Finder")
        }
        .card(padding: Theme.Space.m, highlighted: model.isSelected(file.id), hoverable: true)
        .contentShape(Rectangle())
        .onTapGesture { model.toggle(file.id) }
    }
}
