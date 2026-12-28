import SwiftUI

/// Section start screen: a large 3D icon on the left, on the right —
/// a title, one line about what the section does, and three bullets.
/// Bottom center — a round scan button. Shown on the first visit to
/// the section per launch, until "Scan" is clicked.
struct SectionIntro: View {
    @EnvironmentObject private var model: AppModel
    var section: AppSection
    var start: () -> Void
    var skip: (() -> Void)?

    @ViewBuilder
    var body: some View {
        if section == .diskMap {
            LensIntro(start: start, skip: skip)
        } else {
            standard
        }
    }

    private var standard: some View {
        let c = IntroContent.of(section)
        return ZStack(alignment: .bottom) {
            HStack(spacing: 56) {
                // Overview shows the DevClean mark, other sections — their own
                // flat icon. No glow under it: the screen is calm.
                Group {
                    if section == .dashboard {
                        BrandMark(size: 220)
                    } else {
                        Orb3D(symbol: c.symbol, color: c.color, shape: c.shape, size: 150)
                    }
                }
                .frame(width: 320)

                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    Text(section.title)
                        .font(.system(size: 40, weight: .regular))
                        .foregroundStyle(.white)
                    Text(c.subtitle)
                        .font(.system(size: 15))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 360, alignment: .leading)
                    VStack(alignment: .leading, spacing: Theme.Space.m + 2) {
                        ForEach(c.features, id: \.title) { f in
                            HStack(spacing: Theme.Space.m) {
                                Image(systemName: f.symbol)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.accentSoft)
                                    .frame(width: 26, height: 26)
                                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(Color.white.opacity(0.06)))
                                Text(f.title)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                        }
                    }
                    .padding(.top, Theme.Space.s)
                    if let skip {
                        Button("Show previous results", action: skip)
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.6))
                            .padding(.top, Theme.Space.s)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 80)

            RoundActionButton(title: c.action, symbol: "magnifyingglass", action: start)
                .padding(.bottom, Theme.Space.xl)
        }
    }
}

struct IntroContent {
    struct Feature { var symbol: String; var title: String }

    var subtitle: String
    var features: [Feature]
    var symbol: String
    var color: Color
    var shape: OrbShape
    var action: String = "Scan"

    static func of(_ section: AppSection) -> IntroContent {
        switch section {
        case .projects:
            return .init(subtitle: "Dependencies and build artifacts across all work folders — weighed against when each project was last touched.",
                         features: [.init(symbol: "shippingbox.fill", title: "node_modules, target, .build and fifty more rules"),
                                    .init(symbol: "clock.fill", title: "How long each project has been idle"),
                                    .init(symbol: "moon.zzz.fill", title: "Bolder cleanup of dormant projects")],
                         symbol: "cube.box.fill", color: .hex(0x7F8AFA), shape: .disc)
        case .findings:
            return .init(subtitle: "What only shows when you look at all projects at once.",
                         features: [.init(symbol: "doc.zipper", title: "Unpacked GitHub archives"),
                                    .init(symbol: "doc.on.doc.fill", title: "Copies of the same project"),
                                    .init(symbol: "archivebox.fill", title: "Abandoned heavyweights")],
                         symbol: "lightbulb.fill", color: .hex(0x8E9AAF), shape: .chevron)
        case .caches:
            return .init(subtitle: "Global tool caches — each with a risk level and an equivalent command.",
                         features: [.init(symbol: "hammer.fill", title: "Xcode: DerivedData and DeviceSupport"),
                                    .init(symbol: "shippingbox.fill", title: "npm, pip, Gradle, Cargo and more"),
                                    .init(symbol: "cube.transparent.fill", title: "Docker images and volumes")],
                         symbol: "shippingbox.fill", color: .hex(0x22C3EE), shape: .blob)
        case .simulators:
            return .init(subtitle: "iOS simulators and Android emulators with their real size on disk.",
                         features: [.init(symbol: "exclamationmark.triangle.fill", title: "Leftovers from removed iOS versions"),
                                    .init(symbol: "zzz", title: "Never launched"),
                                    .init(symbol: "smartphone", title: "Android AVD")],
                         symbol: "iphone.gen3", color: .hex(0x2F7BFF), shape: .hexagon)
        case .git:
            return .init(subtitle: "Where code lives only on this Mac and what isn't committed yet.",
                         features: [.init(symbol: "xmark.octagon.fill", title: "Projects without git"),
                                    .init(symbol: "icloud.slash.fill", title: "Repositories without a remote"),
                                    .init(symbol: "pencil", title: "Uncommitted and unpushed changes")],
                         symbol: "arrow.triangle.branch", color: .hex(0x22C3EE), shape: .octagon)
        case .diskMap:
            return .init(subtitle: "Bubbles instead of lists: you see at a glance where the space went.",
                         features: [.init(symbol: "circle.hexagongrid.fill", title: "A map of any folder"),
                                    .init(symbol: "arrow.down.right.and.arrow.up.left", title: "The biggest items get the biggest bubbles"),
                                    .init(symbol: "trash.fill", title: "Delete to the Trash")],
                         symbol: "magnifyingglass", color: .hex(0x7F8AFA), shape: .disc, action: "Build map")
        case .bigFiles:
            return .init(subtitle: "Heavy files in your home folder that are easy to forget.",
                         features: [.init(symbol: "film.fill", title: "Videos and disk images"),
                                    .init(symbol: "doc.zipper", title: "Archives and installers"),
                                    .init(symbol: "arrow.down.circle.fill", title: "Forgotten downloads")],
                         symbol: "doc.viewfinder.fill", color: .hex(0x8E9AAF), shape: .chevron)
        case .apps:
            return .init(subtitle: "Remove apps completely — and the leftovers of ones already deleted.",
                         features: [.init(symbol: "xmark.bin.fill", title: "Uninstaller"),
                                    .init(symbol: "moon.zzz.fill", title: "Unused apps"),
                                    .init(symbol: "doc.on.doc.fill", title: "Leftovers of deleted apps")],
                         symbol: "square.stack.3d.down.right.fill", color: .hex(0x2F7BFF), shape: .hexagon)
        case .system:
            return .init(subtitle: "Caches, logs and other things macOS and apps pile up for years.",
                         features: [.init(symbol: "internaldrive.fill", title: "App and service caches"),
                                    .init(symbol: "doc.text.fill", title: "Logs and crash reports"),
                                    .init(symbol: "externaldrive.fill", title: "Installers and backups")],
                         symbol: "trash.fill", color: .hex(0x22C3EE), shape: .octagon)
        case .dashboard, .activity, .repo, .settings:
            return .init(subtitle: "", features: [], symbol: "sparkles", color: .hex(0x2F7BFF), shape: .squircle)
        }
    }
}

extension AppModel {
    /// Sections that have a start screen.
    static let introSections: Set<AppSection> = [.projects, .findings, .caches, .simulators, .git,
                                                  .diskMap, .bigFiles, .apps, .system]

    /// Whether the section already has something to show — then the start
    /// screen gets a "Show previous results" link.
    func hasResults(for section: AppSection) -> Bool {
        switch section {
        case .projects, .findings, .caches, .simulators, .git: return hasScannedOnce
        case .diskMap: return diskMapRoot != nil
        case .bigFiles: return !bigFiles.isEmpty
        case .apps: return !appsSnapshot.apps.isEmpty
        case .system: return !systemJunk.groups.isEmpty
        default: return true
        }
    }

    /// Whether a scan that fills the section is running: then the start
    /// screen isn't needed — the section shows progress itself.
    func isBusy(for section: AppSection) -> Bool {
        switch section {
        case .projects, .findings, .caches, .simulators, .git: return isScanning
        case .diskMap: return isLoadingMap
        case .bigFiles: return isScanningBigFiles
        case .apps: return isScanningApps
        case .system: return isScanningSystem
        default: return false
        }
    }

    /// The "Scan" button on the start screen.
    func startScan(for section: AppSection) {
        switch section {
        case .projects, .findings, .caches, .simulators, .git: scan()
        case .diskMap: loadDiskMap(at: diskMapTarget)
        case .bigFiles: scanBigFiles()
        case .apps: scanApps()
        case .system: scanSystemJunk()
        default: break
        }
    }
}
