hl.config({
    general = {
        layout = "master",
    },
    master = {
        orientation = "center",
        mfact = 0.34,
        slave_count_for_center_master = 0, -- 0 = always center the master, so a lone window opens at mfact width instead of full-width
    },
    misc = {
        col = {
            splash = CACHYLGREEN,
        },
        middle_click_paste = false,
        enable_swallow = true,
        swallow_regex = "(kitty|ghostty|[Kk]onsole|Alacritty|gnome-terminal|xfce[0-9]?-terminal)",
        vrr = 3,
    },
    render = {
        -- Let a fullscreen game's buffer go straight to the display controller
        -- instead of through composition: less GPU work and lower latency, which
        -- is exactly the Windrose case (it runs exclusive fullscreen, FullscreenMode=0).
        -- 0=disable 1=enable 2=auto; `auto` only fires for surfaces that tag their
        -- content type as "game", which XWayland/Proton titles generally do not,
        -- so `auto` would silently do nothing here. Hyprland falls back to
        -- composition on its own whenever a frame cannot actually be scanned out.
        -- 2026-10-14: OFF. On the 2080 Ti it intermittently blacked out the G9 in
        -- BALLxPIT: aquamarine logged ~110 "KMS buffer is dead?!" + DP-1 modeset
        -- retries (the game's scanned-out buffer died under it), and the screen
        -- stayed dark until a workspace switch forced composition back.
        direct_scanout = 0,
    },
    xwayland = {
        force_zero_scaling = true
    },
    ecosystem = {
        no_update_news = true,
        no_donation_nag = true,
    },
})