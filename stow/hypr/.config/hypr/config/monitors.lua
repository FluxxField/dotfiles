-- Monitor wiki https://wiki.hypr.land/Configuring/Basics/Monitors/
-- A rule only counts when its screen is there, so every machine shares this file.
-- `hyprctl monitors` shows the names.

-- Any screen without a rule of its own: its best mode, placed automatically.
hl.monitor({
    output    = "",
    mode      = "preferred",
    position  = "auto",
    scale     = "1",
})

-- Desktop: 49" ultrawide
hl.monitor({
    output    = "DP-1",
    mode      = "5120x1440@120",
    position  = "0x0",
    scale     = "1",
})

-- ProArt P16 laptop panel: scale 2 gives 1920x1200 of space. Try 1.6 for more room.
hl.monitor({
    output    = "eDP-1",
    mode      = "3840x2400@60",
    position  = "0x0",
    scale     = "2",
})
