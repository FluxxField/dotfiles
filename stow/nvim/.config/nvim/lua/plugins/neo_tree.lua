return {
  "nvim-neo-tree/neo-tree.nvim",
  opts = {
    window = {
      position = "right",
      width = 40,
    },
    -- `nvim <dir>` opens the tree as the right sidebar instead of taking the
    -- whole window, so `P` (preview) works there too.
    filesystem = {
      hijack_netrw_behavior = "open_default",
    },
    -- close the tree once a file is opened from it
    event_handlers = {
      {
        event = "file_opened",
        handler = function() require("neo-tree.command").execute { action = "close" } end,
      },
    },
  },
}
