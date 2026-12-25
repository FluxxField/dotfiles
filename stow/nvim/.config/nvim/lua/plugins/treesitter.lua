vim.treesitter.language.register("markdown", "mdx")

---@type LazySpec
return {
  "AstroNvim/astrocore",
  ---@type AstroCoreOpts
  opts = {
    filetypes = { extension = { mdx = "mdx" } },
    treesitter = {
      -- languages that no pack in lua/community.lua installs
      ensure_installed = {
        "git_config",
        "gitattributes",
        "gitcommit",
        "gitignore",
        "graphql",
        "http",
        "ini",
        "json5",
        "kdl",
        "luadoc",
        "regex",
        "sql",
      },
    },
  },
}
