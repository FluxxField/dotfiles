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
  config = function(_, opts)
    require("smart-motion").setup(opts)
    -- Keys for visual mode ("v") also work in select mode, where a letter must replace what is selected: a snippet
    -- field, or the new name after <Leader>lr or an extract. There, `b` jumped instead of typing a b.
    for _, map in ipairs(vim.api.nvim_get_keymap "s") do
      if map.lhs:sub(1, 1) ~= "<" then pcall(vim.keymap.del, "s", map.lhs) end
    end
  end,
}
