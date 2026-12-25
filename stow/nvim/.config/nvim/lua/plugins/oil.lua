-- Edit a folder like a normal file: change a name, delete a line, add a line, then save.
---@type LazySpec
return {
  {
    "stevearc/oil.nvim",
    opts = {
      -- `nvim <folder>` keeps opening the file tree (see neo_tree.lua)
      default_file_explorer = false,
      -- These would replace saving and moving between windows while in Oil
      keymaps = {
        ["<C-s>"] = false,
        ["<C-h>"] = false,
        ["<C-l>"] = false,
      },
    },
  },
  {
    "AstroNvim/astrocore",
    ---@type AstroCoreOpts
    opts = {
      mappings = {
        n = {
          ["-"] = { "<Cmd>Oil<CR>", desc = "Open the folder of this file in Oil" },
        },
      },
    },
  },
}
