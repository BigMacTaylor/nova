# Disable file completion by default
complete -c nova -f

# Flags
complete -c nova -s h -l help -d "Show help message"
complete -c nova -l help-all -d "Show detailed help message"
complete -c nova -s v -l version -d "Show version"
complete -c nova -l musl -d "Prefer musl builds"
complete -c nova -l prerelease -d "Include prerelease versions"
complete -c nova -l no-verify -d "Disable SSL verification"

# Subcommands
set -l actions search install reinstall remove rm autoremove refresh update upgrade repo-add add-repo add repo-remove remove-repo list list-repos list-installed list-updates list-upgrades status stat show info history
complete -c nova -n "not __fish_seen_subcommand_from $actions" -a "$actions"

# Enable local file completion for install and reinstall
complete -c nova -n "__fish_seen_subcommand_from install reinstall" -F
