# DevClean

**Free up disk space from `node_modules`, DerivedData, build folders, simulators and Docker.**
A native macOS cleaner built for developers, written in SwiftUI.

[Download](https://github.com/leonardoerzhan1005/DevClean/releases/latest)

![DevClean](docs/demo.gif)

DevClean looks at what actually fills a developer's Mac, and sorts it by how long you have not
touched the project. The older the project, the safer it is to clean.

## Install

Download a disk image from [Releases](https://github.com/leonardoerzhan1005/DevClean/releases/latest)
and drag DevClean to Applications.

| Image | For |
|---|---|
| `DevClean-…-apple-silicon.dmg` | M1 and newer |
| `DevClean-…-intel.dmg` | Intel Macs |
| `DevClean-…-universal.dmg` | any Mac |

Requires macOS 14 or later.

**First launch.** The build is not notarized by Apple yet, so macOS will block it the first time.
Open *System Settings → Privacy & Security* and click *Open Anyway*. If you would rather not,
[build it from source](#build-from-source).

## Features

- **Projects**: weighs every project and, separately, its dependencies and build output:
  `node_modules`, `.build`, `target`, `Pods`, `.venv`, `.gradle` and dozens more.
- **Layers**: every project is split into build output, dependencies, source, assets, git history,
  ready-made builds and editor files, and DevClean says plainly how much it could not recognize.
  One click selects the rebuildable layers of projects you have not touched for two months.
- **Tool caches**: Xcode, npm, yarn, pnpm, pip, uv, Gradle, Maven, Go, Cargo, CocoaPods, Homebrew
  and others. Each one is marked: comes back by itself, has to be downloaded again, or check first.
- **Docker**: images, containers, volumes and build cache. Volumes are counted separately,
  because databases live there.
- **Simulators**: iOS simulators and Android emulators with their real size.
- **Findings**: unpacked archives, duplicate copies of a project, heavy abandoned projects.
- **Git health and repository**: projects without git or a remote, uncommitted work, plus a client
  with diffs, partial staging and a history graph.
- **GitHub and GitLab**: DevClean finds the accounts this Mac is already signed in to (GitHub through
  `gh`, GitLab and self-hosted servers by SSH key), then commits, pushes and publishes a project in a
  couple of clicks. A `.gitignore` for the project's stack is added if there is none. No tokens or
  passwords are stored by DevClean.
- **Disk map, large files, apps, system junk**: the usual cleaner tools.

![Projects](docs/projects.png)

## Safety

- Nothing is deleted without your confirmation.
- Files go to the Trash by default, so a cleanup can be undone. Docker clean-up and emptying
  the Trash cannot be undone, and DevClean says so first.
- Folders with ambiguous names such as `build` or `vendor` count as junk only next to a matching
  project file.
- The analysis runs on your Mac. DevClean has no analytics and no account of its own. It talks to
  GitHub or GitLab only to check which servers this Mac is signed in to and for the git actions you start.

## Build from source

```bash
./Scripts/build-app.sh
open build/DevClean.app
```

Needs Xcode 16 or later. `swift test` runs the tests, `./Scripts/make-dmg.sh` builds all disk images.

DevClean is deliberately not sandboxed: otherwise it could not read your project folders
and `~/Library`.

## Credits

Part of the colour palette comes from
[JetBrains/intellij-community](https://github.com/JetBrains/intellij-community) (Apache License 2.0).
Technology logos come from [Devicon](https://github.com/devicons/devicon) (MIT License); the GitHub and
GitLab marks come from [Octicons](https://github.com/primer/octicons) and
[GitLab SVGs](https://gitlab.com/gitlab-org/gitlab-svgs). All logos are trademarks of their owners and
are used only to show which technology or server a project belongs to.
The screenshots show made-up projects.
