---@type LazySpec
return {
  "ckolkey/ts-node-action",
  keys = {
    {
      "<Leader>M",
      function() require("ts-node-action").node_action() end,
      desc = "Change this piece of code (ts-node-action)",
    },
  },
  dependencies = { "nvim-treesitter/nvim-treesitter" },
  opts = {},
}
