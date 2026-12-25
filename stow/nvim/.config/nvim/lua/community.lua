-- AstroCommunity: import any community modules here
-- We import this file in `lazy_setup.lua` before the `plugins/` folder.
-- This guarantees that the specs are processed before any user plugins.

---@type LazySpec
return {
  "AstroNvim/astrocommunity",

  -- Language Packs
  { import = "astrocommunity.pack.lua" },
  { import = "astrocommunity.pack.tailwindcss" },
  { import = "astrocommunity.pack.typescript" },
  { import = "astrocommunity.pack.rust" },
  { import = "astrocommunity.pack.go" },
  { import = "astrocommunity.pack.docker" },
  { import = "astrocommunity.pack.bash" },
  { import = "astrocommunity.pack.html-css" },
  { import = "astrocommunity.pack.json" },
  { import = "astrocommunity.pack.markdown" },
  { import = "astrocommunity.pack.toml" },
  { import = "astrocommunity.pack.yaml" },

  -- LSP
  { import = "astrocommunity.lsp.ts-error-translator-nvim" },
  { import = "astrocommunity.lsp.lspsaga-nvim" },

  -- Tests (see lua/plugins/neotest.lua)
  { import = "astrocommunity.test.neotest" },

  -- Keep the function you are in visible at the top (see lua/plugins/context.lua)
  { import = "astrocommunity.editing-support.nvim-treesitter-context" },

  -- See everything a branch changed (see lua/plugins/review.lua)
  { import = "astrocommunity.git.codediff-nvim" },

  -- Files (see lua/plugins/oil.lua)
  { import = "astrocommunity.file-explorer.oil-nvim" },

  -- Formatting (see lua/plugins/conform.lua)
  { import = "astrocommunity.editing-support.conform-nvim" },
}
