# Command-line tools. Each one is skipped on a machine that does not have it.
status is-interactive; or exit

# atuin: searchable history on Ctrl+r.
command -q atuin; and atuin init fish | source

# yazi: `y` opens it, and quitting with q leaves the shell in the folder you ended up in.
if command -q yazi
    function y --description "File manager"
        set -l file (mktemp -t yazi-cwd.XXXXXX)
        command yazi $argv --cwd-file=$file
        set -l folder (command cat -- $file)
        if test -n "$folder"; and test "$folder" != "$PWD"
            builtin cd -- $folder
        end
        command rm -- $file
    end
end
