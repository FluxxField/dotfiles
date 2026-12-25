-- The lines at the top that show which function, component or test you are inside.
-- `<Leader>uT` turns it on and off, `[x` jumps up to it.

---@type LazySpec
return {
  "nvim-treesitter/nvim-treesitter-context",
  opts = {
    max_lines = 4,
    multiline_threshold = 1, -- a long signature takes one line, not all of them
    min_window_height = 20, -- not in small splits
  },
  specs = {
    {
      "AstroNvim/astrocore",
      ---@type AstroCoreOpts
      opts = {
        mappings = {
          n = {
            ["[x"] = {
              function() require("treesitter-context").go_to_context(vim.v.count1) end,
              desc = "Go up to the enclosing function",
            },
          },
        },
      },
    },
  },
}
