---@type LazySpec
return {
  "swaits/zellij-nav.nvim",
  cond = vim.fn.executable "zellij" == 1,
  lazy = true,
  event = "VeryLazy",
  keys = {
    { "<c-h>", "<cmd>ZellijNavigateLeftTab<cr>", { silent = true, desc = "navigate left or tab" } },
    { "<c-j>", "<cmd>ZellijNavigateDown<cr>", { silent = true, desc = "navigate down" } },
    { "<c-k>", "<cmd>ZellijNavigateUp<cr>", { silent = true, desc = "navigate up" } },
    { "<c-l>", "<cmd>ZellijNavigateRightTab<cr>", { silent = true, desc = "navigate right or tab" } },
    -- The keys zellij itself uses, so they work the same inside and outside Neovim.
    {
      "<a-h>",
      "<cmd>stopinsert<cr><cmd>ZellijNavigateLeftTab<cr>",
      mode = { "n", "i", "t" },
      desc = "navigate left or tab",
    },
    { "<a-j>", "<cmd>stopinsert<cr><cmd>ZellijNavigateDown<cr>", mode = { "n", "i", "t" }, desc = "navigate down" },
    { "<a-k>", "<cmd>stopinsert<cr><cmd>ZellijNavigateUp<cr>", mode = { "n", "i", "t" }, desc = "navigate up" },
    {
      "<a-l>",
      "<cmd>stopinsert<cr><cmd>ZellijNavigateRightTab<cr>",
      mode = { "n", "i", "t" },
      desc = "navigate right or tab",
    },
  },
  opts = {},
}
