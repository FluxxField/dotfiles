-- The copy I work on when it is there, otherwise the one on GitHub.
local own = vim.fn.expand "~/github/smart-motion.nvim"

---@type LazySpec
return {
  "FluxxField/smart-motion.nvim",
  event = { "VeryLazy" },
  dir = vim.uv.fs_stat(own) and own or nil,
  ---@module 'smart-motion.nvim'
  ---@type SmartMotionConfig
  opts = {
    use_background_highlights = false,
    auto_select_target = true,
    presets = {
      words = true,
      lines = true,
      search = true,
      delete = true,
      yank = true,
      change = true,
      misc = true,
      objects = true, -- ii id iu ik iv ig (a for around)
      subwords = true, -- ]w [w iS aS
      surround = true, -- ds cs ys yss gza gzp, S in visual mode, i( a" iq it
    },
  },
}
