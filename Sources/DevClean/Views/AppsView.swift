import SwiftUI
/// The real app icon — without it the list looks like a table, not like apps.
struct AppIconView: View {
    var url: URL

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .interpolation(.high)
            .frame(width: 30, height: 30)
    }
}

struct UninstallSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var app: InstalledApp
    @State private var includeLeftovers = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 11) {
                AppIconView(url: app.url)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Uninstall “\(app.name)”")
                        .font(Theme.Typo.section)
                        .foregroundStyle(Theme.textPrimary)
                    Text(app.bundleID)
                        .font(Theme.Typo.mono)
                        .foregroundStyle(Theme.textTertiary)
                }
            }

            if AppsService.isRunning(app) {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn)
                    Text("The app is running right now — quit it before uninstalling.")
                        .font(Theme.Typo.secondary).foregroundStyle(Theme.warn)
                }
                .padding(9)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous).fill(Theme.warn.opacity(0.1)))
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("The app itself").font(Theme.Typo.secondary).foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Text(app.size.formattedBytes)
                        .font(Theme.Typo.metric(11.5))
                        .foregroundStyle(Theme.textPrimary)
                }
                HStack {
                    Text("Related files").font(Theme.Typo.secondary).foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Text(app.leftoversSize.formattedBytes)
                        .font(Theme.Typo.metric(11.5))
                        .foregroundStyle(Theme.textPrimary)
                }
            }
            .card(padding: Theme.Space.m)

            if !app.leftovers.isEmpty {
                Toggle(isOn: $includeLeftovers) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Also delete related files")
                            .font(Theme.Typo.body).foregroundStyle(Theme.textPrimary)
                        Text("Settings, cache and container. Keep them if you plan to reinstall the app.")
                            .font(Theme.Typo.caption).foregroundStyle(Theme.textSecondary)
                    }
                }
                .toggleStyle(.switch)

                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(app.leftovers) { leftover in
                            Text("\(leftover.kind): \(leftover.displayPath)")
                                .font(Theme.Typo.mono)
                                .foregroundStyle(Theme.textTertiary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: 110)
                .card(padding: Theme.Space.m)
            }

            HStack {
                Button("Cancel") { dismiss() }.buttonStyle(SoftButtonStyle())
                Spacer()
                Button("Move to Trash") {
                    model.uninstall(app, includingLeftovers: includeLeftovers)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle(tint: Theme.danger))
            }
        }
        .padding(Theme.Space.xl)
        .frame(width: 480)
        .background(Theme.sheet)
    }
}
