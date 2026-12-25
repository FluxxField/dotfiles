-- Linters that are not language servers. Formatting is in conform.lua.
-- Mason tools that none-ls knows (hadolint, markdownlint, selene) are added by themselves.

local stylelint_configs = {
  ".stylelintrc",
  ".stylelintrc.json",
  ".stylelintrc.yaml",
  ".stylelintrc.yml",
  ".stylelintrc.js",
  ".stylelintrc.cjs",
  ".stylelintrc.mjs",
  "stylelint.config.js",
  "stylelint.config.cjs",
  "stylelint.config.mjs",
}

---@type LazySpec
return {
  {
    "nvimtools/none-ls.nvim",
    opts = function(_, opts)
      local diagnostics = require("null-ls").builtins.diagnostics
      opts.sources = require("astrocore").list_insert_unique(opts.sources, {
        diagnostics.trail_space.with {
          disabled_filetypes = { "javascript", "javascriptreact", "typescript", "typescriptreact" },
        },
        diagnostics.stylelint.with {
          -- without a config stylelint reports an error in every file
          runtime_condition = function(params)
            return vim.fs.find(stylelint_configs, { path = params.bufname, upward = true })[1] ~= nil
          end,
        },
      })
    end,
  },
  {
    "jay-babu/mason-null-ls.nvim",
    opts = {
      methods = { formatting = false, completion = false },
      handlers = { stylelint = function() end }, -- set up above
    },
  },
}
