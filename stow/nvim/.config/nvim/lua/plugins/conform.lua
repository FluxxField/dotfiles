-- All formatting happens here: on save, and with <Leader>lf or :Format.
-- <Leader>uf turns on-save changes off for one file, <Leader>uF for all files.

-- Biome, unless the project uses Prettier
local function web(bufnr)
  local function has_config(formatter) return require("conform").get_formatter_info(formatter, bufnr).cwd ~= nil end
  if has_config "prettierd" and not has_config "biome" then return { "prettierd" } end
  return { "biome", "biome-organize-imports" }
end

-- Prettier, unless the project uses Biome
local function css(bufnr)
  return require("conform").get_formatter_info("biome", bufnr).cwd and { "biome" } or { "prettierd" }
end

-- The file types that are formatted on save. The others only with <Leader>lf.
local on_save = {
  javascript = true,
  javascriptreact = true,
  typescript = true,
  typescriptreact = true,
  json = true,
  jsonc = true,
  go = true,
  rust = true,
  lua = true,
  sh = true,
  bash = true,
  zsh = true,
}

local function enabled(bufnr) return vim.F.if_nil(vim.b[bufnr].autoformat, vim.g.autoformat, true) end

---@type LazySpec
return {
  "stevearc/conform.nvim",
  opts = function(_, opts)
    -- This replaces the lists of the language packs, so that this is the whole list.
    -- A type that is not here is formatted by its language server.
    opts.formatters_by_ft = {
      javascript = web,
      javascriptreact = web,
      typescript = web,
      typescriptreact = web,
      json = web,
      jsonc = web,
      css = css,
      scss = { "prettierd" },
      html = { "prettierd" },
      markdown = { "prettierd" },
      yaml = { "prettierd" },
      go = { "goimports", "gofmt" },
      rust = { "rustfmt" },
      lua = { "stylua" },
      sh = { "shfmt" },
      bash = { "shfmt" },
      zsh = { "shfmt" },
    }

    opts.format_on_save = function(bufnr)
      if not enabled(bufnr) or not on_save[vim.bo[bufnr].filetype] then return end
      return { timeout_ms = 1000, lsp_format = "never" }
    end
  end,
  specs = {
    {
      "AstroNvim/astrocore",
      opts = {
        mappings = { x = { ["<Leader>lf"] = { ":Format<CR>", desc = "Format selection" } } },
        autocmds = {
          ts_imports = {
            {
              event = "BufWritePost",
              pattern = { "*.ts", "*.tsx", "*.mts", "*.cts", "*.js", "*.jsx", "*.mjs", "*.cjs" },
              desc = "Add missing imports and remove unused ones",
              callback = function(args)
                if enabled(args.buf) then require("ts_imports").on_save(args.buf) end
              end,
            },
          },
        },
      },
    },
  },
}
