-- Tell the language servers about renamed, moved, created and deleted files, so that imports are updated.
--
-- The TypeScript pack hands this to nvim-lsp-file-operations, which only covers the file tree and misses the
-- first rename there. AstroNvim can do it by itself, for the tree and for <Leader>R. Oil has its own.
---@type LazySpec
return {
  { "antosha417/nvim-lsp-file-operations", enabled = false },
}
