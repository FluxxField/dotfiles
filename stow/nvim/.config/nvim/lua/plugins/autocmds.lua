-- Things that happen by themselves.
--
-- These belong to AstroCore. The same option of AstroLSP only creates them after a language server starts,
-- and only for that one file, which is too late for opening a file and not reliable for closing Neovim.
-- What happens on save is in conform.lua, and the errors under the code are in error_lines.lua.

---@type LazySpec
return {
  "AstroNvim/astrocore",
  ---@type AstroCoreOpts
  opts = {
    autocmds = {
      -- AstroNvim puts the cursor back where it was. This centers it.
      center_on_file_open = {
        {
          event = "BufWinEnter",
          desc = "Center the cursor the first time a file is shown",
          callback = function(args)
            if vim.bo[args.buf].buftype ~= "" or vim.b[args.buf].centered_on_open then return end
            vim.b[args.buf].centered_on_open = true
            vim.cmd "normal! zz"
          end,
        },
      },

      even_splits = {
        {
          event = "VimResized",
          desc = "Even out the splits when the terminal pane changes size",
          callback = function()
            local tab = vim.api.nvim_get_current_tabpage()
            vim.cmd "tabdo wincmd ="
            vim.api.nvim_set_current_tabpage(tab)
          end,
        },
      },

      -- `]s` next mistake, `z=` suggestions, `zg` add the word to your own list.
      spelling = {
        {
          event = "FileType",
          pattern = { "markdown", "gitcommit", "text" },
          desc = "Check spelling where you write sentences",
          callback = function(args)
            -- Help popups are Markdown too, but they are not files.
            if vim.bo[args.buf].buftype == "" then vim.opt_local.spell = true end
          end,
        },
      },

      commit_message = {
        {
          event = "FileType",
          pattern = "gitcommit",
          desc = "Show what the project's own check says while you write a commit message",
          callback = function(args) require("commit_message").attach(args.buf) end,
        },
      },

      zellij_on_leave = {
        {
          event = "VimLeave",
          desc = "Put zellij back in normal mode",
          callback = function()
            if vim.env.ZELLIJ then vim.fn.system { "zellij", "action", "switch-mode", "normal" } end
          end,
        },
      },
    },
  },
}
