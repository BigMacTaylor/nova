_nova_completions() {
    local cur prev actions opts
    COMPREPLY=()
    cur="${COMP_WORDS[COMP_CWORD]}"
    prev="${COMP_WORDS[COMP_CWORD-1]}"

    actions="search install reinstall remove rm autoremove refresh update upgrade repo-add add-repo add repo-remove remove-repo list list-repos list-installed list-updates list-upgrades status stat show info history"
    opts="-h --help --help-all -v --version --musl --prerelease --no-verify"

    # Complete global options if typing a flag
    if [[ "$cur" == -* ]]; then
        COMPREPLY=( $(compgen -W "$opts" -- "$cur") )
        return 0
    fi

    # Complete subcommands on the first positional argument
    if [[ $COMP_CWORD -eq 1 ]]; then
        COMPREPLY=( $(compgen -W "$actions" -- "$cur") )
        return 0
    fi

    # For install/reinstall, complete directories and local package files
    case "${COMP_WORDS[1]}" in
        install|reinstall)
            compopt -o filenames 2>/dev/null
            # Complete directories so users can traverse paths
            local dirs=( $(compgen -d -- "$cur") )
            # Complete matching package archive extensions
            local pkgs=( $(compgen -f -X '!*.@(deb|rpm|pkg.tar.zst|pkg.tar.xz|pkg.tar|apk|AppImage|appimage)' -- "$cur") )
            COMPREPLY=( "${dirs[@]}" "${pkgs[@]}" )
            return 0
            ;;
    esac
}

complete -F _nova_completions nova
