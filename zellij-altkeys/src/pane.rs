//! What is running in a pane. No zellij in here, so `rustc --test src/pane.rs` can test it.

fn program(command: &[String]) -> Option<&str> {
    command.first().and_then(|c| c.rsplit('/').next())
}

/// Neovim sets the title to "<file> (<folder>) - Nvim", which also covers a Neovim that
/// `git commit` opened. A pane with a fixed name hides that title, so look at the command too.
pub fn is_neovim(title: &str, command: &[String]) -> bool {
    title.trim_end().ends_with("- Nvim") || program(command) == Some("nvim")
}

/// Over ssh there may be another zellij or Neovim at the far end.
pub fn is_remote(command: &[String]) -> bool {
    matches!(program(command), Some("ssh" | "mosh" | "mosh-client"))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn cmd(s: &str) -> Vec<String> {
        s.split_whitespace().map(String::from).collect()
    }

    #[test]
    fn neovim_is_found_by_title_or_command() {
        assert!(is_neovim(
            "COMMIT_EDITMSG (~/repo/.git) - Nvim",
            &cmd("git commit")
        ));
        assert!(is_neovim("code", &cmd("/usr/bin/nvim .")));
        assert!(!is_neovim("* Claude Code", &cmd("claude")));
        assert!(!is_neovim(
            "fix - Nvim keys",
            &cmd("bash /home/me/.local/bin/cca")
        ));
        assert!(!is_neovim("", &[]));
    }

    #[test]
    fn ssh_gets_the_key() {
        assert!(is_remote(&cmd("ssh desktop")));
        assert!(!is_remote(&cmd("claude")));
    }
}
