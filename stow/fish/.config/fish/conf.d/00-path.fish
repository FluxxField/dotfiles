# Where our own programs are. CachyOS adds these itself; mise's come from `mise activate` there.
if not test -d /usr/share/cachyos-fish-config
    fish_add_path -gP ~/.local/share/mise/shims ~/.cargo/bin ~/.local/bin
end
