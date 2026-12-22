# Changelog

User-facing changes to the Magnetar distribution: the ISO, the installer, the
distribution packages (`magnetar-*`, `cutecosmic`) and the repository
configuration. The applications keep their own changelogs.

## [Unreleased]

### Fixed

- The installer starts. Every Calamares CachyOS publishes is linked against an
  older kpmcore than the one Arch now ships, so "Install Magnetar" exited without
  opening a window. Magnetar now builds CachyOS's Calamares itself
  (`magnetar-calamares-engine`), and an ISO whose installer cannot load its
  libraries no longer builds.
- The installer says when it is preparing and why it could not start, in a
  notification. It also no longer replaces Calamares from the repositories
  before running, which could put a build made for newer libraries on an older
  ISO.
- The installer opens under COSMIC and in its colours. It runs as root, and
  neither the Wayland socket nor the Qt theme setting reached it, so it aborted;
  with only the first fixed, near-white headings sat on a light background.
- An installed system boots. On btrfs, the default, the installer left the
  subvolume out of `fstab` and the kernel command line, reported success, and
  the first boot stopped at "Failed to start Switch Root". kpmcore 26.12 renamed
  its filesystems and Calamares no longer recognised btrfs.
- An installed system has a web browser (Firefox, which can be deselected), the
  on-screen keyboard and the Orca screen reader. The dock's browser icon and the
  login screen's accessibility switches had nothing behind them.
- The installer window keeps its size on the summary page instead of growing
  under the dock, and the bootloader page shows its previews.
- "Install Magnetar" is the first icon in the live session's dock. It was only
  in the application library's System folder.

### Added

- Space in the file manager previews PDFs, video, audio and archives. COSMIC
  Files' own viewer only opens images and text, and space did nothing on
  anything else. `magnetar-cosmic-files` is COSMIC Files 1.12.0 with a patch
  that hands those files to the desktop previewer (Peek), and
  `magnetar-desktop` and the installer now install it in place of
  `cosmic-files`. On an existing install, `pacman -Syu` asks to remove
  `cosmic-files` for it: answer yes. The question defaults to no, so an
  unattended `--noconfirm` upgrade stops there.

- An installed system has Bluetooth, a firewall, a full font set and audio
  firmware. Magnetar's installer list replaced CachyOS's entirely and left out
  what CachyOS's common group brought, so an install had no `bluez`, no `ufw`,
  only the fonts COSMIC depends on, and no `sof-firmware` or `alsa-firmware`
  for laptops whose sound needs them. A hidden "Magnetar system" group now
  installs CachyOS's Bluetooth, firewall and font selections and the audio
  firmware. The installer's existing steps then enable `bluetooth.service` and
  turn `ufw` on, denying incoming and allowing outgoing connections.

### Changed

- `repo.magnetaros.com` is served from object storage instead of GitHub Pages.
  The address, the signing key and `pacman.conf` stay the same. The previous
  version of each package stays available after an update.
- The wallpaper collection is its own package, `magnetar-wallpapers`, which
  `magnetar-desktop` installs. `magnetar-settings` drops from 36 MB to 0.5 MB,
  so a change to a keybinding no longer downloads every wallpaper again.
- The ISO is built from CachyOS-Live-ISO as of 2026-12-08 (it was pinned to
  2026-09-30). From upstream: GRUB menus synced with archiso 92, the memtest86+
  boot entries fixed, a reworked display-manager check, `ghostty-terminfo` and
  `kmscon-terminfo` added, `linux-atm` and the leftover broadcom-wl modprobe
  file dropped, and a GRUB entry for the command line on the LTS kernel.
- `cutecosmic` is rebuilt for Qt 6.12.1, so it no longer holds `qt6-base` back
  at 6.12.0.
- Magnetar has a new logo: an M drawn as one stroke, with the star held in
  its middle. It replaces the dipole-field mark as the system logo
  (`magnetar-branding`, which COSMIC Settings' About page and fastfetch read
  through `LOGO=magnetar`), in the installer's sidebar and welcome screen
  (`magnetar-calamares`), on the live ISO's GRUB and BIOS boot menus, and in
  fastfetch and the ASCII logos under `/usr/share/magnetar/` (`magnetar-settings`).
- The live ISO follows CachyOS-Live-ISO to `3215497`, which replaces its
  NVIDIA module loader script with the `cachyos-drm-awaiter` package: the live
  session's greeter now waits for the GPU drivers to load, and loads NVIDIA's
  after an integrated GPU's.
- The rich text editor is installed as `magnetar-pencil`. `pencil` is also the
  name of an unrelated program (Evolus Pencil) in `[andontie-aur]`, one of
  the repositories `magnetar-repo enable` offers, so which one a machine got
  depended on its repository order and `magnetar-repo-audit` failed for as
  long as that repository was enabled. The installer's application group,
  the live ISO and `magnetar-desktop`'s optional dependencies name the new
  package; it replaces `pencil` 1.2.0 and older on upgrade.
- `[magnetar]` no longer keeps a renamed package's old name. When a package
  there is replaced by another one (`replaces=`), publishing removes the old
  name from the database and the repository, in both architectures. The old
  name otherwise stayed installable for good, and kept colliding with the
  other repository that made the rename necessary.
- The artwork the distribution ships — the wallpapers and ASCII logo in
  `magnetar-settings`, the logo in `magnetar-branding`, the installer's images
  in `magnetar-calamares`, the ISO's boot splashes — is licensed CC-BY-SA-4.0,
  and those packages declare it beside GPL-3.0-or-later.
- The canonical `/usr/share/magnetar/pacman.conf` no longer enables the
  CachyOS znver4 repositories for every machine: all three optimised sets
  (znver4, v4, v3) ship commented out, and the new `magnetar-pacman-conf`
  renders the file with the set this CPU can run, using CachyOS's own
  detection. Adopting the old file on a CPU without AVX-512 installed
  packages that crash with SIGILL.

### Fixed

- `magnetar-repo-audit` no longer fails on what `[cachyos]` took from Arch
  between 2026-11-01 and 2026-11-07: `python-pathvalidate`,
  `python-tcolorpy`, `pahole` and `ostra-cg`, each a CachyOS rebuild of the
  release Arch carries; and, on CPUs below x86-64-v3, on `sentencepiece`,
  `python-sentencepiece` and `noctalia-greeter`, where `[cachyos]` carries an
  older build than Arch. `magnetar-repos` 0.1.0-10 ships the updated list.
- `cutecosmic` 0.2.0-4 is built against `qt6-base` 6.12.0-3, so `pacman -Syu`
  can take that rebuild. 0.2.0-3 was pinned below it, and on every machine
  with `magnetar-desktop` the upgrade stopped on that dependency.
- `cutecosmic` 0.2.0-3 is built against Qt 6.12, so `pacman -Syu` can take
  `qt6-base` 6.12.0. The previous build was pinned to Qt 6.11.2, and on every
  machine with `magnetar-desktop` the upgrade stopped on that dependency. Upstream cutecosmic 0.2.0
  builds unchanged against 6.12; the pin accepts Arch's 6.12.0-2 and CachyOS's
  6.12.0-2.1 rebuilds of it.
- Installing `magnetar-branding` on a CachyOS machine that boots with limine no
  longer cuts limine's tools off from their boot entries. `limine-entry-tool`
  and `limine-snapper-sync` find their group in `limine.conf` by the OS name,
  CachyOS's installer names it `CachyOS`, and the package renames the OS: new
  kernels went into a second group and snapshot entries stopped, with no
  error. The package now sets `TARGET_OS_NAME="CachyOS"` in
  `/etc/default/limine` when that is the group the machine boots from and
  nothing else is set; `limine.conf` itself is not touched. Machines that
  already ran into this are repaired by the upgrade, unless limine's tools
  have started a Magnetar group of their own, which is then left in use.
- A fresh install with limine has one boot-entry group, named Magnetar.
  CachyOS's installer writes the group as `CachyOS` whatever the system is
  called, so an install ended up with an empty CachyOS group and a second one
  limine's tools created; the installer now names the group before it is
  filled.
- `magnetar-repo-audit` is clean on a correct machine at every CPU level. Its
  list of what CachyOS deliberately takes over from Arch was recorded on one
  Zen 4 machine, where the znver4 repositories carry everything; on an
  x86-64-v3 or -v4 machine, where `mesa` comes from `[cachyos]` itself, it
  reported 33 violations, and 54 on a baseline CPU. The list now covers all
  four.
- The installer installs Magnetar. Calamares read CachyOS's package list
  (fetched from CachyOS's GitHub, falling back to CachyOS's own file) instead
  of Magnetar's, so an install got no COSMIC, no `magnetar-*` packages and no
  suite; it now reads only Magnetar's list.
- The installed system's `/etc/pacman.conf` carries `[magnetar]`, between the
  CPU's optimised CachyOS repositories and `[cachyos]`, with the Magnetar key
  trusted. The installer used CachyOS's file, which has no `[magnetar]`, so
  the Magnetar packages could not be found during the install and would never
  have been updated after it. The installed file is the canonical one,
  rendered for the machine's CPU by `magnetar-pacman-conf`.

- A CI-built ISO carries the distribution packages of the commit it was built
  from. The ISO workflow used to start on the same push as the workflow that
  publishes those packages and could finish first, shipping the previous
  installer; it now runs after a successful publish and waits until
  `[magnetar]` serves the new versions.

- `magnetar-settings` lists `fastfetch` and `cutecosmic` as optional
  dependencies again; a later `optdepends=` reassignment had dropped them.
- `magnetar-repo enable arch4edu` works on a machine that does not have
  `arch4edu-keyring` yet. It used to demand that package, which only exists
  inside the repository being enabled, and exit before enabling it.
- The `IgnorePkg` example in `/etc/pacman.d/magnetar-repos.d/99-local.conf`
  carries an `[options]` header. Without it pacman read the line as part of
  the last repository section and ignored it with a warning.
- The canonical `/usr/share/magnetar/pacman.conf` no longer sets `HoldDir`,
  which is not a pacman option; every pacman command on a machine that
  adopted the file printed a warning about it.
- `magnetar-repo-audit` recognises ALHP by its real repository names
  (`[core-x86-64-v3]` and so on) and the CachyOS v4 set, so ALHP enabled
  alongside CachyOS's optimised repositories fails the audit as documented.
- `magnetar-desktop` installs on x86-64-v3 and -v4 machines. `cutecosmic`
  required exactly `qt6-base=6.11.2-3`, which CachyOS's optimised repositories
  replace with their `6.11.2-3.1` rebuild, so nothing could satisfy it there.
  The pin now accepts sub-rebuilds of the same Qt build and still refuses any
  other.
- `magnetar-desktop` lists Pencil and Pocket among its optional dependencies,
  with the other seven suite apps.
- An installed system shows the Magnetar logo wherever `os-release`'s
  `LOGO=magnetar` is read (COSMIC Settings' About page, fastfetch): the icon
  moved from the installer package, which an installed system does not have,
  to `magnetar-branding`. The live ISO's `os-release` uses Magnetar's colour,
  as the installed one does.
