-- Window rules wiki https://wiki.hypr.land/Configuring/Basics/Window-Rules/

-- Generic floating position
hl.window_rule({ match = { float = true }, center = true, persistent_size = true })

-- Picture-in-Picture
hl.window_rule({
    match             = { title = "^([Pp]icture[-\\s]?[Ii]n[-\\s]?[Pp]icture)(.*)$" },
    float             = true,
    keep_aspect_ratio = true,
    size              = { "max(monitor_w, monitor_h)*0.25", "min(monitor_w, monitor_h)*0.25" },
    pin               = true,
})

-- Gaming
local gamingApps = "^(steam_app.*|gamescope)$"
local gamingWorkspace = "name:gaming"

hl.window_rule({ match = { content = "game" }, workspace = gamingWorkspace })
hl.window_rule({ match = { xdg_tag = "^(.*game.*)$" }, workspace = gamingWorkspace, fullscreen_state = 2, content = "game", sync_fullscreen = true })
hl.window_rule({ match = { class = gamingApps }, workspace = gamingWorkspace })
-- RimWorld ships a NATIVE Linux build, so Steam never wraps it: its class is
-- "RimWorldLinux", not "steam_app_<id>", and the gamingApps rule above therefore
-- never matches it. Match it explicitly so it lands on the gaming workspace and
-- SUPER+4 reaches it. The game sets its own borderless fullscreen at the monitor's
-- native resolution, so we deliberately do NOT force fullscreen_state here: letting
-- the app and the compositor both drive sizing is what produced the mismatched
-- render/surface size that broke mouse input in the first place.
hl.window_rule({ match = { class = "^(RimWorldLinux)$" }, workspace = gamingWorkspace, content = "game" })

hl.window_rule({ match = { class = "^(steam)$", title = "^(Friends List)$" }, float = true })
hl.window_rule({ match = { class = "^(steam)$", title = "^(Launching\\.{3})$" }, float = true, center = true, workspace = gamingWorkspace })
hl.window_rule({
    match = {
        class         = gamingApps,
        title         = "^(.+)$",
        initial_title = "negative:^(.*\\\\home\\\\.*)$",
    },
    content          = "game",
    decorate         = false,
    fullscreen_state = 2,
    size             = { "monitor_w", "monitor_h" },
    sync_fullscreen  = true,
})
hl.window_rule({
    match = {
        class         = "^(steam_app.*)$",
        initial_title = "^$",
    },
    center           = true,
    float            = true,
    fullscreen       = false,
    fullscreen_state = 0,
    workspace        = gamingWorkspace,
})

-- RuneLite: keep every client on workspace 3 (multiboxing grid, see SUPER+R).
-- RuneLite runs under XWayland and maps its tooltips / right-click menus as
-- separate top-level windows sharing the same WM_CLASS. Any rule matching the
-- bare class therefore fires on every hover popup, so guard on the title.
-- Re-enable this when multiboxing; "silent" moves without yanking you along.
-- hl.window_rule({ match = { class = "^(net-runelite-launcher-Launcher)$", title = "^(RuneLite).*$" }, workspace = "3 silent" })

-- Apps
hl.window_rule({ match = { class = "^(.*\\.exe)$", float = true }, monitor = PRIMARY_MONITOR, center = true, fullscreen_state = 0 })
hl.window_rule({ match = { class = "^(.*[Ll]auncher.*)$" }, float = true, monitor = PRIMARY_MONITOR })
-- ...but RuneLite should tile, not float. Must follow the generic rule above to win.
hl.window_rule({ match = { class = "^(net-runelite-launcher-Launcher)$", title = "^(RuneLite).*$" }, float = false })

-- RuneLite popups (tooltips, right-click menus) are separate XWayland windows
-- with the same class but NOT the "RuneLite - <RSN>" title. Float them at the
-- cursor instead of letting the generic float rule centre them on the monitor.
hl.window_rule({
    match = {
        class = "^(net-runelite-launcher-Launcher)$",
        title = "negative:^(RuneLite).*$",
    },
    float = true,
    move  = {
        "max(0, min(cursor_x, monitor_w - window_w))", -- X axis clamping
        "max(0, min(cursor_y, monitor_h - window_h))", -- Y axis clamping
    },
})
-- Unity Editor floating windows (Preferences, Project/Build Settings, Package
-- Manager, object pickers, progress dialogs) are separate XWayland top-levels. The
-- generic float rule at the top of this file centres EVERY floating window on the
-- monitor, which throws away the position Unity asked for and puts every dialog in
-- the middle of the screen no matter where you clicked. Place them at the cursor.
--
-- Matched by class PREFIX, because the class carries the editor version
-- ("Unityhub-unity-editor-6000.6.0f1"). Pinning the version would silently stop
-- matching on the next Unity upgrade, and a rule that quietly stops matching looks
-- exactly like a rule that never worked.
--
-- `float = true` is in the MATCH, not the effects: the main editor window is tiled
-- and must stay tiled, so this only reaches windows that are already floating.
hl.window_rule({
    match = {
        class = "^(Unityhub-unity-editor-.*|unityhub)$",
        float = true,
    },
    move = {
        -- Top-left just up-and-left of the pointer, so the cursor lands inside the
        -- window near its title bar rather than on top of one of its buttons. Clamped
        -- so a dialog opened near a screen edge slides fully back on screen instead of
        -- hanging off it.
        --
        -- Fixed offsets rather than centring on window_w, and that is a MEASURED choice
        -- rather than a stylistic one: window_w in these expressions is the size the
        -- window ASKED for, evaluated before any size rule applies. Verified by giving a
        -- probe window a size rule and watching the placement ignore it. So centring on
        -- window_w drifts by half the difference for anything resized after mapping,
        -- while a constant offset behaves identically at every dialog size. window_w in
        -- the CLAMP is fine — being slightly off there only moves where the edge-slide
        -- starts, and the clamp was measured working: a window too large to fit landed
        -- exactly at (monitor_w - window_w, monitor_h - window_h).
        "max(0, min(cursor_x - 60, monitor_w - window_w))", -- X axis clamping
        "max(0, min(cursor_y - 40, monitor_h - window_h))", -- Y axis clamping
    },
})

-- Zoom maps every toolbar, preview and menu as its own top-level window with
-- class "zoom". Only the main window and the meeting itself should tile; the rest
-- float where Zoom put them. center = false undoes the generic float rule at the
-- top of this file, which otherwise drags the screen-share toolbar into the middle
-- of the monitor. no_initial_focus stops popups stealing focus mid-call.
-- The main window OPENS as a bare "Zoom Workplace" and only later becomes
-- "Zoom Workplace - <account type>", and rules match the opening title. The AI
-- note-taking notice shares that bare title, so it lands in the scratchpad too.
local zoomMain = "^(Zoom Workplace.*|.*Zoom Meeting|Meeting)$"
-- Share toolbars: float where Zoom put it, and pin, because Zoom parents them to
-- the meeting window and they would otherwise open inside the hidden scratchpad.
-- Clicks only work when Zoom runs native Wayland (Flatpak override, 2026-10-16);
-- under XWayland the toolbar is click-through whatever the rules say.
local zoomToolbars = "^(as_toolbar|as_preview|annotate_toolbar)$"
hl.window_rule({ match = { class = "^([Zz]oom)$", title = zoomToolbars }, float = true, center = false })
hl.window_rule({ match = { class = "^([Zz]oom)$", title = "^(as_toolbar|annotate_toolbar)$" }, pin = true })
hl.window_rule({ match = { class = "^([Zz]oom)$", title = "^(as_toolbar)$" }, move = { "(monitor_w - window_w)*0.5", "45" } })
hl.window_rule({ match = { class = "^([Zz]oom)$", title = "negative:(" .. zoomMain .. "|" .. zoomToolbars .. ")" }, float = true, center = false, no_initial_focus = true })
-- While sharing, Zoom hides the meeting and shows this small camera window
-- instead. Pin it top-right so it follows you to whatever workspace you present.
hl.window_rule({
    match = { class = "^([Zz]oom)$", title = "^(zoom_linux_float_video_window)$" },
    pin   = true,
    move  = { "monitor_w - window_w - 10", "45" },
})
-- The main window and the meeting live on the "meeting" scratchpad, floating.
-- SUPER+M (binds.lua) shows it to watch, hides it to just listen.
-- Only the meeting is resized; the main window and notices keep Zoom's own size.
hl.window_rule({ match = { class = "^([Zz]oom)$", title = zoomMain }, workspace = "special:meeting", float = true, center = true })
hl.window_rule({ match = { class = "^([Zz]oom)$", title = "^(.*Zoom Meeting|Meeting)$" }, size = { "monitor_w*0.5", "monitor_h*0.85" } })

-- While sharing, Zoom maps a fully transparent monitor-sized window titled "zoom"
-- (its share frame). It opens on the meeting scratchpad, and blur.special turns
-- the whole scratchpad into frosted glass behind it. Keep it clear.
hl.window_rule({ match = { class = "^([Zz]oom)$", title = "^(zoom)$" }, no_blur = true })

-- Screen sharing: hypr-share-track tags the window you picked in the share picker
-- with "shared" for as long as the share runs (see ~/.config/hypr/xdph.conf).
hl.window_rule({ match = { tag = "shared" }, border_color = "rgb(ff3b30)", border_size = 4 })

hl.window_rule({ match = { class = "^(vesktop|discord)$" }, monitor = PRIMARY_MONITOR })
hl.window_rule({ match = { class = "^(.*[Cc]alc.*)$" }, float = true, size = { "max(monitor_w, monitor_h)*0.17", "min(monitor_w, monitor_h)*0.43" } })
hl.window_rule({ match = { class = "^(org\\.kde\\.keditfiletype)$" }, float = true })
hl.window_rule({ match = { class = "^(org\\.kde\\.ark)$" }, size = { "max(monitor_w, monitor_h)*0.40", "min(monitor_w, monitor_h)*0.40" } })
hl.window_rule({ match = { class = "^(.*satty.*)$", title = "^(Satty)$" }, min_size = { "max(monitor_w, monitor_h)*0.35", "min(monitor_w, monitor_h)*0.35" }, float = true })
hl.window_rule({ match = { class = "^(dev\\.)?(noctalia\\.Noctalia(\\.Settings)?)$" }, float = true, size = { "monitor_w*0.70", "monitor_h*0.70" } })
hl.window_rule({
    match = {
        class = "^(org\\.kde\\.dolphin)$",
        title = "negative:^(Moving.*|Create New.*|Extract.*|Compress.*|Copying.*|Progress.*|Configure.*|Properties.*|Choose\\sApplication.*)$",
    },
    float = true,
    size = { "max(monitor_w, monitor_h)*0.50", "min(monitor_w, monitor_h)*0.55" },
    move = {
        "max(20, min(cursor_x - (window_w*0.50), monitor_w - window_w + 20))", -- X axis clamping
        "max(20, min(cursor_y - 50, monitor_h - window_h + 20))" -- Y axis clamping
    },
})

-- Opacity Overrides
local terminals = "^(kitty|ghostty|[Kk]onsole|Alacritty|gnome-terminal|xfce[0-9]?-terminal)$"

hl.window_rule({ match = { class = "^(firefox|zen)$" }, opacity = "1.0 override" })
hl.window_rule({ match = { class = terminals }, opacity = "1.0 override" }) -- Override opacity in favor of terminal settings for opacity. If your terminal doesn't support transparency, you can remove this rule.
hl.window_rule({ match = { class = "^(mpv|org.kde.haruna|.*plex.*|org\\.kde\\.gwenview|.*vlc.*)$" }, opacity = "1.0 override" })

-- Float Utility Windows
local floatApps = {
    { class = "^(kvantummanager|qt[56]ct|nwg-look)$" },
    { class = "^(org.pulseaudio.pavucontrol|blueman-manager|nm-applet|nm-connection-editor)$" },
    { title = "^(Winetricks.*|Protontricks.*)$" },
}
for _, m in ipairs(floatApps) do hl.window_rule({ match = m, float = true }) end

-- Float Common Modals
local modalMatches = {
    { title = "^(Open|Authentication Required|Add Folder to Workspace|Choose Files|Save As|Confirm to replace files|File Operation Progress)$" },
    { initial_title = "^(Open File)$" },
    { class = "^([Xx]dg-desktop-portal-gtk)$" },
    { title = "^(File Upload|Choose wallpaper|Library)(.*)$" },
    { class = "^(.*dialog.*)$" },
    { title = "^(.*dialog.*)$" },
    { class = "^(hyprland-share-picker)$"},
}
for _, m in ipairs(modalMatches) do hl.window_rule({ match = m, float = true }) end

-- Ignore maximize requests from all apps. You'll probably like this.
hl.window_rule({
    name  = "suppress-maximize-events",
    match = { class = ".*" },
    suppress_event = "maximize",
})

-- Fix some dragging issues with XWayland
hl.window_rule({
    name  = "fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },
    no_focus = true,
})
