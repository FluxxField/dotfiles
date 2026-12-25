# altkeys

Zellij is locked in Neovim and Claude Code panes, so its Ctrl keys don't steal theirs. This
plugin keeps Alt+h/j/k/l working there: Neovim (and ssh) gets the key and moves between its own
splits first; anywhere else it changes the zellij pane. `config.kdl` sends the keys here in
locked mode.

Build and test:

    rustup target add wasm32-wasip1
    rustc --test src/pane.rs -o /tmp/pane-test && /tmp/pane-test
    CARGO_TARGET_DIR=~/.cache/altkeys-target cargo build --release --target wasm32-wasip1
    cp ~/.cache/altkeys-target/wasm32-wasip1/release/alt-keys.wasm \
       ../stow/zellij/.config/zellij/plugins/altkeys.wasm

`zellij-tile` and `zellij-utils` must be the same version. Cargo.lock pins both to 0.46.1.
