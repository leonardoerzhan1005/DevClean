import SwiftUI

struct SimulatorsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmUnavailable = false
    @State private var pendingDelete: [SimDevice] = []
    @State private var confirmDelete = false
    @State private var selectedSims: Set<String> = []

    private var devices: [SimDevice] { model.simulators.devices }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, Theme.Space.xl).padding(.top, Theme.Space.xl).padding(.bottom, Theme.Space.l)

            if devices.isEmpty && model.simulators.androidEmulators.isEmpty {
                EmptyStateView(
                    symbol: "iphone.slash",
                    title: model.hasScannedOnce ? "No simulators found" : "Not scanned yet",
                    message: model.hasScannedOnce
                        ? "No iOS simulators or Android emulators found. Xcode or Android Studio may not be installed."
                        : "Click “Scan” on the left.",
                    actionTitle: model.hasScannedOnce ? nil : "Scan",
                    action: model.hasScannedOnce ? nil : { model.scan() }
                )
            } else {
                AdaptiveScrollView {
                    VStack(alignment: .leading, spacing: Theme.Space.l) {
                        if !model.simulators.unavailable.isEmpty {
                            unavailableCard
                                .appear()
                                .transition(.opacity.combined(with: .offset(y: -8)))
                        }
                        iosSection.appear(index: 1)
                        if !model.simulators.androidEmulators.isEmpty { androidSection.appear(index: 2) }
                        runtimesSection.appear(index: 3)
                    }
                    .padding(.horizontal, Theme.Space.xl)
                    .padding(.bottom, Theme.Space.xl)
                    // Deleted simulators move out of the list instead of just vanishing.
                    .animation(Theme.Motion.gentle, value: model.simulators.unavailable.count)
                    .animation(Theme.Motion.gentle, value: model.simulators.devices.count)
                }
            }
        }
        .confirmationDialog("Delete unavailable simulators?", isPresented: $confirmUnavailable) {
            Button("Delete", role: .destructive) {
                model.deleteSimulators(model.simulators.unavailable)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("These devices belong to runtimes that are no longer on this Mac. This will free up \(model.unavailableSimTotal.formattedBytes).")
        }
        .confirmationDialog("Delete selected simulators?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                model.deleteSimulators(pendingDelete)
                selectedSims.removeAll()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("simctl will permanently delete \(plural(pendingDelete.count, "device", "devices")). This will free up \(pendingDelete.reduce(0) { $0 + $1.size }.formattedBytes). You can create them again in Xcode in a couple of seconds.")
        }
    }

    private var header: some View {
        SectionHeader(
            title: "Simulators and emulators",
            subtitle: "\(devices.count) iOS · \(model.simulators.androidEmulators.count) Android · \(model.simulatorsTotal.formattedBytes) total",
            trailing: AnyView(
                HStack(spacing: 8) {
                    if !selectedSims.isEmpty {
                        Button("Delete selected (\(selectedSims.count))") {
                            pendingDelete = devices.filter { selectedSims.contains($0.id) }
                            confirmDelete = true
                        }
                        .buttonStyle(PrimaryButtonStyle(tint: Theme.danger))
                    }
                    Button("Never launched") {
                        selectedSims = Set(model.simulators.neverBooted.map(\.id))
                    }
                    .buttonStyle(SoftButtonStyle(tint: Theme.accent))
                }
            )
        )
    }

    private var unavailableCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(Theme.Typo.section)
                .foregroundStyle(Theme.warn)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Theme.warn.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(plural(model.simulators.unavailable.count, "simulator", "simulators")) without a runtime")
                    .font(Theme.Typo.row)
                    .foregroundStyle(Theme.textPrimary)
                Text("Left over from removed iOS versions and just taking up \(model.unavailableSimTotal.formattedBytes). Safe to delete.")
                    .font(Theme.Typo.secondary)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Button("Delete all") { confirmUnavailable = true }
                .buttonStyle(PrimaryButtonStyle(tint: Theme.warn))
        }
        .card(padding: Theme.Space.m)
    }

    private var iosSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            let grouped = Dictionary(grouping: devices, by: \.runtimeName)
            let keys = grouped.keys.sorted { lhs, rhs in
                (grouped[lhs]?.reduce(0) { $0 + $1.size } ?? 0) > (grouped[rhs]?.reduce(0) { $0 + $1.size } ?? 0)
            }
            ForEach(keys, id: \.self) { runtime in
                let list = (grouped[runtime] ?? []).sorted { $0.size > $1.size }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "iphone.gen3")
                            .font(Theme.Typo.body.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                        Text(runtime)
                            .font(Theme.Typo.row)
                            .foregroundStyle(Theme.textPrimary)
                        Text("· \(list.count)")
                            .font(Theme.Typo.secondary)
                            .foregroundStyle(Theme.textTertiary)
                        Spacer()
                        Button(isRuntimeFullySelected(list) ? "Deselect" : "Select all") {
                            let ids = list.map(\.id)
                            if isRuntimeFullySelected(list) { selectedSims.subtract(ids) }
                            else { selectedSims.formUnion(ids) }
                        }
                        .buttonStyle(SoftButtonStyle())
                        Text(list.reduce(0) { $0 + $1.size }.formattedBytes)
                            .font(Theme.Typo.metric(12.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    VStack(spacing: Theme.Space.xs) {
                        ForEach(list) { device in
                            simRow(device)
                        }
                    }
                }
                .card()
            }
        }
    }

    private func isRuntimeFullySelected(_ list: [SimDevice]) -> Bool {
        !list.isEmpty && list.allSatisfy { selectedSims.contains($0.id) }
    }

    private func simRow(_ device: SimDevice) -> some View {
        HStack(spacing: 10) {
            SelectBox(isOn: selectedSims.contains(device.id), enabled: !device.isBooted) {
                if selectedSims.contains(device.id) { selectedSims.remove(device.id) }
                else { selectedSims.insert(device.id) }
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(device.name)
                        .font(Theme.Typo.body.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                    if !device.isAvailable { Pill(text: "unavailable", color: Theme.warn, symbol: "exclamationmark") }
                    if device.isBooted { Pill(text: "running", color: Theme.good, symbol: "play.fill") }
                    if device.lastBooted == nil && device.isAvailable {
                        Pill(text: "never launched", color: Theme.accent)
                    }
                }
                Text(device.lastBooted.map { "Last launched \($0.relativeText)" } ?? device.udid)
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer()
            Text(device.size.formattedBytes)
                .font(Theme.Typo.metric(12))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 76, alignment: .trailing)
            RowIconButton(symbol: "trash", tint: Theme.danger,
                          help: device.isBooted ? "Simulator is running" : "Delete simulator",
                          enabled: !device.isBooted) {
                pendingDelete = [device]
                confirmDelete = true
            }
            .opacity(device.isBooted ? 0.3 : 1)
            .help("Delete simulator")
        }
        .padding(.vertical, 4).padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                .fill(selectedSims.contains(device.id) ? Theme.accent.opacity(0.09) : Color.clear)
        )
    }

    private var androidSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "candybarphone")
                    .font(Theme.Typo.body.weight(.semibold))
                    .foregroundStyle(Theme.good)
                Text("Android AVD")
                    .font(Theme.Typo.row)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(model.simulators.androidSize.formattedBytes)
                    .font(Theme.Typo.metric(12.5))
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(model.simulators.androidEmulators) { emulator in
                HStack(spacing: 10) {
                    Image(systemName: "square.stack.3d.up")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.good)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(emulator.name)
                            .font(Theme.Typo.body.weight(.medium))
                            .foregroundStyle(Theme.textPrimary)
                        if !emulator.target.isEmpty {
                            Text(emulator.target)
                                .font(Theme.Typo.mono)
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                    Spacer()
                    Text(emulator.size.formattedBytes)
                        .font(Theme.Typo.metric(12))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 76, alignment: .trailing)
                    RowIconButton(symbol: "trash", tint: Theme.danger,
                                  help: "Move to Trash along with its disk image") {
                        model.deleteAndroidEmulators([emulator])
                    }
                }
                .padding(.vertical, 4).padding(.horizontal, 8)
            }
        }
        .card()
    }

    private var runtimesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "shippingbox.fill")
                    .font(Theme.Typo.body.weight(.semibold))
                    .foregroundStyle(Theme.violet)
                Text("Installed runtimes")
                    .font(Theme.Typo.row)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("removed through Xcode or simctl")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            ForEach(model.simulators.runtimes) { runtime in
                HStack(spacing: 10) {
                    Circle()
                        .fill(runtime.isAvailable ? Theme.good : Theme.warn)
                        .frame(width: 6, height: 6)
                    Text(runtime.name)
                        .font(Theme.Typo.body.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                    if !runtime.isAvailable { Pill(text: "unavailable", color: Theme.warn) }
                    Spacer()
                    Text("\(plural(runtime.deviceCount, "device", "devices")) · \(runtime.totalDeviceSize.formattedBytes)")
                        .font(Theme.Typo.secondary)
                        .foregroundStyle(Theme.textSecondary)
                    Text("xcrun simctl runtime delete \(runtime.buildVersion)")
                        .font(Theme.Typo.mono)
                        .foregroundStyle(Theme.textTertiary)
                        .textSelection(.enabled)
                }
                .padding(.vertical, 3).padding(.horizontal, 8)
            }
        }
        .card()
    }
}
