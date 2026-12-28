# Nova

**Nova** is a distro-agnostic CLI wrapper that unifies command-line syntax across native Linux package managers while installing and updating prebuilt binaries, AppImages, and native packages directly from Git repositories.

It gives you a single, consistent syntax across `apt`, `dnf`, `pacman`, `zypper`, and `apk`. For software not available in your distro's official repositories, Nova fetches releases straight from GitHub, automatically detecting your system architecture, selecting the right asset, and tracking versions for easy updates.

## Installation

### Debian / Ubuntu

Download the `.deb` file from the [releases page](https://github.com/BigMacTaylor/nova/releases) and run:

```bash
sudo apt install ./nova*.deb
```

### Fedora

Download the `.rpm` file from the [releases page](https://github.com/BigMacTaylor/nova/releases) and run:

```bash
sudo dnf install ./nova*.rpm
```

### Arch Linux

Download the `.pkg.tar.zst` file from the [releases page](https://github.com/BigMacTaylor/nova/releases) and run:

```bash
sudo pacman -U ./nova*.pkg.tar.zst
```

### Alpine Linux

Download the `.apk` file from the [releases page](https://github.com/BigMacTaylor/nova/releases) and run:

```bash
doas apk add --allow-untrusted ./nova*.apk
```

### Other Distros

For other Linux distributions, download the standalone `glibc` or `musl` archive from the [releases page](https://github.com/BigMacTaylor/nova/releases), extract the binary, and move it into your `PATH`:

```bash
# Extract the binary (replace with nova-linux-glibc-amd64.tar.gz if using glibc)
tar -xzf ./nova-linux-musl-amd64.tar.gz

# Move it to /usr/local/bin/ (system-wide) or ~/.local/bin/ (user-only)
sudo mv ./nova /usr/local/bin/nova
rm ./nova-linux-musl-amd64.tar.gz
```

## Quick Start

Use the same commands across `apt`, `dnf`, `pacman`, `zypper`, and `apk`.

### Native Packages

```bash
# Search and install from your distro's repositories
nova search ripgrep
nova install ripgrep

# Update package lists and upgrade all installed packages (native + Git)
nova update
nova upgrade

# Remove a package and clean up unused dependencies
nova remove ripgrep
nova autoremove
```

### Git Releases

Install binaries, AppImages, or native packages (`.deb`, `.rpm`, `.pkg.tar.zst`, `.apk`) straight from a repository using `<owner>/<repo>`.

```bash
# Automatically detect architecture and install the best asset
nova install sharkdp/bat

# Prefer musl builds over glibc (useful on Alpine or static setups)
nova install --musl BurntSushi/ripgrep

# Include beta, RC, or nightly pre-releases
nova install --prerelease BigMacTaylor/nova

# Track a repository without installing immediately, or list tracked repos
nova add-repo eza-community/eza
nova list-repos
```

### Inspecting Packages

```bash
# Check installed packages and available updates
nova list-installed
nova list-updates

# View detailed package info, status, or install history
nova show bat
nova status bat
nova history
```

## CLI Reference

### Options & Flags

| Flag | Description |
| :--- | :--- |
| `--musl` | Prefer `musl` over `glibc` builds when fetching binaries |
| `--prerelease` | Allow beta, release candidate (RC), and nightly builds over stable releases |
| `--help` | Show the help message and exit |
| `--help-full` | Show the complete help output including aliases and advanced flags |
| `--version` | Show the installed version number and exit |

### Commands

| Command | Description |
| :--- | :--- |
| `search <query>` | Search for a package in native repositories |
| `install <target>` | Install a native package `<name>` or Git release `<owner>/<repo>` |
| `reinstall <target>` | Reinstall one or more packages |
| `remove <target>` | Remove one or more installed packages |
| `autoremove` | Automatically clean up unused dependencies |
| `refresh` | Refresh the package cache and tracked Git repos |
| `update` | Update (same as `refresh`) |
| `upgrade` | Upgrade all installed native and Git packages |
| `add-repo <repo>` | Add a system or Git repository `<owner>/<repo>` |
| `remove-repo <repo>` | Remove repo from the repo manifest |
| `list-repos` | List all tracked repositories |
| `list-installed` | List all installed packages |
| `list-updates` | List available updates for native and Git packages |
| `show <package>` | Display detailed information about a package |
| `status <package>` | Display install status, version, and disk size |
| `history` | Show package installation and update history |
