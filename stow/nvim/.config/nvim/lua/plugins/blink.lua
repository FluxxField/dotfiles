-- What the menu shows where: lua/completion_context.lua
---@type LazySpec
return {
  "saghen/blink.cmp",
  dependencies = {
    "xzbdmw/colorful-menu.nvim",
  },
  init = function() require("completion_context").setup() end,
  ---@module 'blink.cmp'
  ---@type blink.cmp.Config
  opts = {
    cmdline = { enabled = true },
    completion = {
      menu = {
        auto_show = true,
        draw = {
          columns = { { "kind_icon" }, { "label", gap = 1 } },
          components = {
            label = {
              text = function(ctx) return require("colorful-menu").blink_components_text(ctx) end,
              highlight = function(ctx) return require("colorful-menu").blink_components_highlight(ctx) end,
            },
          },
        },
      },
      trigger = {
        prefetch_on_insert = true,
        show_on_insert_on_trigger_character = true,
        show_on_trigger_character = true,
        show_on_keyword = true,
        show_on_blocked_trigger_characters = {},
      },
    },
    fuzzy = {
      implementation = "prefer_rust_with_warning",
    },
    sources = {
      min_keyword_length = 0,
      providers = {
        lsp = {
          override = {
            get_completions = function(...) return require("completion_context").get_completions(...) end,
            get_trigger_characters = function(...) return require("completion_context").get_trigger_characters(...) end,
          },
        },
        -- nothing typed yet: no snippets and no words from open files
        snippets = {
          min_keyword_length = 1,
          should_show_items = function() return require("completion_context").free_text() end,
        },
        buffer = {
          min_keyword_length = 1,
          should_show_items = function() return require("completion_context").free_text() end,
        },
      },
    },
  },
}
