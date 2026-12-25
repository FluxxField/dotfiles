//! Alt+h/j/k/l while zellij is locked.
//!
//! Zellij is locked in Neovim and Claude Code panes so its Ctrl keys don't steal theirs.
//! Alt+h/j/k/l should still move between panes there, but Neovim has to see the key first,
//! because it moves between its own splits before it leaves. A zellij keybinding can't tell
//! the two apart, so config.kdl sends the key here.

mod pane;

use pane::{is_neovim, is_remote};
use std::collections::BTreeMap;
use zellij_tile::prelude::*;

#[derive(Default)]
struct AltKeys;

register_plugin!(AltKeys);

fn focused_pane_wants_the_key() -> Option<PaneId> {
    let (_tab, pane) = get_focused_pane_info().ok()?;
    let title = get_pane_info(pane).map(|p| p.title).unwrap_or_default();
    let command = get_pane_running_command(pane).unwrap_or_default();
    (is_neovim(&title, &command) || is_remote(&command)).then_some(pane)
}

impl ZellijPlugin for AltKeys {
    fn load(&mut self, _configuration: BTreeMap<String, String>) {
        request_permission(&[
            PermissionType::ReadApplicationState,
            PermissionType::ChangeApplicationState,
            PermissionType::WriteToStdin,
        ]);
        subscribe(&[EventType::PermissionRequestResult]);
    }

    fn update(&mut self, event: Event) -> bool {
        if let Event::PermissionRequestResult(PermissionStatus::Granted) = event {
            hide_self();
        }
        false
    }

    fn pipe(&mut self, message: PipeMessage) -> bool {
        let key = message.name.as_str();
        if !matches!(key, "h" | "j" | "k" | "l") {
            return false;
        }
        if let Some(pane) = focused_pane_wants_the_key() {
            write_to_pane_id(vec![0x1b, key.as_bytes()[0]], pane);
            return false;
        }
        match key {
            "h" => move_focus_or_tab(Direction::Left),
            "l" => move_focus_or_tab(Direction::Right),
            "j" => move_focus(Direction::Down),
            _ => move_focus(Direction::Up),
        }
        false
    }
}
