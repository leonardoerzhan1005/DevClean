import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        AdaptiveScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                SectionHeader(title: "Settings",
                              subtitle: "Where to look for projects and how to delete what's found")

                rootsCard.appear()
                scanCard.appear(index: 1)
                deleteCard.appear(index: 2)
                aboutCard.appear(index: 3)
            }
            // Cards stretch to the full column width, but the column is capped:
            // a settings row a screen and a half long is unreadable.
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Space.xl)
        }
    }

    private var rootsCard: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack {
                Text("Work folders")
                    .font(Theme.Typo.row)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Button("Add folder") {
                    withAnimation(Theme.Motion.gentle) { model.addRoot() }
                }
                    .buttonStyle(SoftButtonStyle(tint: Theme.accent))
            }
            Text("DevClean only walks these folders. The more precise the list, the faster the scan.")
                .font(Theme.Typo.secondary)
                .foregroundStyle(Theme.textSecondary)

            VStack(spacing: Theme.Space.xs) {
                ForEach(model.settings.rootPaths, id: \.self) { path in
                    HStack(spacing: Theme.Space.m) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 20)
                        Text(path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            .font(Theme.Typo.mono)
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        RowIconButton(symbol: "eye", tint: Theme.textTertiary,
                                      help: "Show in Finder") {
                            Cleaner.revealInFinder(URL(fileURLWithPath: path))
                        }
                        RowIconButton(symbol: "minus.circle", tint: Theme.danger,
                                      help: "Remove folder from the list") {
                            withAnimation(Theme.Motion.gentle) { model.removeRoot(path) }
                        }
                    }
                    .padding(.vertical, Theme.Space.s - 2)
                    .padding(.horizontal, Theme.Space.s)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                        .fill(Theme.textTertiary.opacity(0.12)))
                    .transition(.opacity.combined(with: .offset(y: -4)))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var scanCard: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("Scanning")
                .font(Theme.Typo.row)
                .foregroundStyle(Theme.textPrimary)

            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Scan depth: \(model.settings.maxDepth)")
                        .font(Theme.Typo.body)
                        .foregroundStyle(Theme.textPrimary)
                    Text("How many levels deep to look for projects inside work folders")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Stepper("", value: Binding(
                    get: { model.settings.maxDepth },
                    set: { model.settings.maxDepth = $0 }
                ), in: 1...8)
                .labelsHidden()
            }

            Divider().overlay(Theme.stroke)

            VStack(alignment: .leading, spacing: Theme.Space.s - 2) {
                Text("Skip folders named")
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.textPrimary)
                TextField("comma-separated", text: Binding(
                    get: { model.settings.excludedNames.joined(separator: ", ") },
                    set: { model.settings.excludedNames = $0
                        .split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty } }
                ))
                .textFieldStyle(.roundedBorder)
                .font(Theme.Typo.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var deleteCard: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text("Deletion")
                .font(Theme.Typo.row)
                .foregroundStyle(Theme.textPrimary)

            Toggle(isOn: Binding(
                get: { model.settings.moveToTrash },
                set: { model.settings.moveToTrash = $0 }
            )) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Move to Trash")
                        .font(Theme.Typo.body)
                        .foregroundStyle(Theme.textPrimary)
                    Text("Slower, but everything can be restored. Turn it off and files are deleted immediately.")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .toggleStyle(.switch)

            Toggle(isOn: Binding(
                get: { model.settings.includeActiveProjectsInQuickClean },
                set: { model.settings.includeActiveProjectsInQuickClean = $0 }
            )) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Quick cleanup also touches active projects")
                        .font(Theme.Typo.body)
                        .foregroundStyle(Theme.textPrimary)
                    Text("By default, projects you opened in the last two months are left alone.")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .toggleStyle(.switch)

            Toggle(isOn: Binding(
                get: { model.settings.showMenuBarIcon },
                set: { model.settings.showMenuBarIcon = $0 }
            )) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Show icon in the menu bar")
                        .font(Theme.Typo.body)
                        .foregroundStyle(Theme.textPrimary)
                    Text("Free space and accumulated junk without opening the window.")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .toggleStyle(.switch)

            // The warning appears together with the toggle instead of
            // popping into the finished layout.
            if !model.settings.moveToTrash {
                HStack(spacing: Theme.Space.s) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.danger)
                    Text("Permanent deletion is on — the action can't be undone.")
                        .font(Theme.Typo.secondary)
                        .foregroundStyle(Theme.danger)
                }
                .padding(Theme.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                    .fill(Theme.danger.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                    .strokeBorder(Theme.danger.opacity(0.3), lineWidth: 1))
                .transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .animation(Theme.Motion.gentle, value: model.settings.moveToTrash)
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("What DevClean doesn't do")
                .font(Theme.Typo.row)
                .foregroundStyle(Theme.textPrimary)
            ForEach([
                "Doesn't delete anything without confirmation — not during a scan, not in the background.",
                "Doesn't touch source code: only directories from the list of known rules get removed.",
                "Doesn't reach into Docker or Colima — it only shows their size and suggests their own commands for cleanup.",
                "Doesn't send data anywhere: everything happens locally."
            ], id: \.self) { line in
                HStack(alignment: .top, spacing: Theme.Space.s) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.good)
                        .padding(.top, 2)
                    Text(line)
                        .font(Theme.Typo.secondary)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
