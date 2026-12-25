-- Auto-start config
-- if you dont use UWSM add your auto start programs here, otherwise use XDG autostart https://wiki.archlinux.org/title/XDG_Autostart

hl.on("hyprland.start", function ()
    -- Chained so the router only starts once HYPRLAND_INSTANCE_SIGNATURE is in systemd's env.
    hl.exec_cmd("sh -c 'dbus-update-activation-environment --systemd --all && systemctl --user restart hypr-steam-game-router.service'")
    hl.exec_cmd("noctalia")
    hl.exec_cmd("xhost +SI:localuser:root")
end)
