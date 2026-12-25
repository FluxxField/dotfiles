-- LANGUAGE SUPPORT: WHERE EACH PART LIVES
--
--   lua/community.lua           one line per language. Each pack brings its language server,
--                               debugger, highlighting and the tools it needs.
--   lua/plugins/astrolsp.lua    (this file) changes to those language servers, and which to turn off.
--   lua/plugins/conform.lua     all formatting, on save and with <Leader>lf. Nothing else formats.
--   lua/plugins/none-ls.lua     extra linters that are not language servers.
--   lua/plugins/mason.lua       tools to install that no pack installs.
--   lua/plugins/autocmds.lua    things that happen by themselves (cursor, error lines, zellij).
--
-- To see what runs in the current file: :checkhealth vim.lsp, :ConformInfo, :NullLsInfo

---@type LazySpec
return {
  "AstroNvim/astrolsp",
  ---@type AstroLSPOpts
  opts = {
    features = {
      codelens = true,
      inlay_hints = false, -- <Leader>uh turns them on for one file
      semantic_tokens = true,
    },
    mappings = {
      n = {
        -- These four hide SmartMotion keys: select from word to word, and the global pins I, K and D.
        gs = false, -- now <Leader>lg
        gI = false, -- `gri` does the same
        gK = false, -- <Leader>lh does the same
        gD = false,
        -- Rename while you type (lua/live_rename.lua). Editing a name where it is declared does it by itself.
        ["<Leader>lr"] = {
          function() require("live_rename").start() end,
          desc = "Rename here and everywhere",
          cond = "textDocument/rename",
        },
        ["<Leader>uR"] = {
          function() require("live_rename").toggle() end,
          desc = "Toggle renaming by editing a declaration",
          cond = "textDocument/rename",
        },
        ["<Leader>lg"] = {
          function() require("vtsls").commands.goto_source_definition() end,
          desc = "Go to the source, not the types",
          cond = function(client) return client.name == "vtsls" end,
        },
        -- Refactoring (lua/refactor.lua). The other two work on a selection.
        ["<Leader>r"] = { desc = "Refactor", cond = "textDocument/codeAction" },
        ["<Leader>ri"] = {
          function() require("refactor").run "inline" end,
          desc = "Inline this variable",
          cond = "textDocument/codeAction",
        },
      },
      v = { ["<Leader>r"] = { desc = "Refactor", cond = "textDocument/codeAction" } }, -- the name in the key menu
      x = {
        ["<Leader>rv"] = {
          function() require("refactor").run "variable" end,
          desc = "Extract to a variable, and name it",
          cond = "textDocument/codeAction",
        },
        ["<Leader>rf"] = {
          function() require("refactor").run "function" end,
          desc = "Extract to a function, and name it",
          cond = "textDocument/codeAction",
        },
      },
    },
    ---@diagnostic disable: missing-fields
    config = {
      lua_ls = {
        settings = { Lua = { diagnostics = { enable = false } } },
      },
      tailwindcss = {
        -- It asks Neovim to watch all folders of the project, worktrees and node_modules included. In a large
        -- project that froze Neovim for seconds, so say yes and do not watch. (Saying no up front makes it watch
        -- by itself, and then it never gets ready.) After a change to the Tailwind config: :LspRestart
        handlers = {
          ["client/registerCapability"] = function(err, result, ctx)
            result.registrations = vim.tbl_filter(
              function(registration) return registration.method ~= "workspace/didChangeWatchedFiles" end,
              result.registrations
            )
            return vim.lsp.handlers["client/registerCapability"](err, result, ctx)
          end,
        },
        -- It also loads every Tailwind project it finds, so a copy per git worktree, and gives no classes until it
        -- has them all. The first four are its defaults.
        settings = {
          tailwindCSS = {
            classFunctions = { "cn", "cva", "clsx", "cx", "twMerge" }, -- not only className="..."
            files = {
              exclude = {
                "**/.git/**",
                "**/node_modules/**",
                "**/.hg/**",
                "**/.svn/**",
                "**/.worktrees/**",
                "**/.claude/worktrees/**",
              },
            },
          },
        },
      },
      vtsls = {
        -- After an extract, also one from <Leader>la, TypeScript asks for a name.
        commands = {
          ["editor.action.rename"] = function(command, ctx) require("refactor").on_vtsls_rename(command, ctx) end,
        },
        -- use the TypeScript version of the project, not the one that comes with vtsls
        settings = { vtsls = { autoUseWorkspaceTsdk = true } },
        handlers = {
          ["textDocument/publishDiagnostics"] = function(err, result, ctx)
            vim.lsp.handlers["textDocument/publishDiagnostics"](err, result, ctx)
            if result then require("ts_imports").on_new_errors(vim.uri_to_bufnr(result.uri)) end
          end,
        },
        -- TypeScript watches every folder of the project. Git worktrees are full copies of it, with their
        -- own node_modules, and watching those kept it loading for minutes. This is the full path, so that
        -- a worktree itself is still watched when Neovim is opened in it.
        before_init = function(_, config)
          if not config.root_dir then return end
          config.settings = vim.tbl_deep_extend("force", config.settings or {}, {
            typescript = {
              tsserver = { watchOptions = { excludeDirectories = { vim.fs.joinpath(config.root_dir, ".worktrees") } } },
            },
          })
        end,
      },
    },
    -- Every server that Mason has installed starts by itself. `false` keeps one off.
    handlers = {
      eslint = false, -- remove this line to get ESLint in projects that have an ESLint config
      dockerls = false, -- docker_language_server does this
      docker_compose_language_service = false, -- docker_language_server does this
      stylua = false, -- conform runs stylua
    },
  },
}
