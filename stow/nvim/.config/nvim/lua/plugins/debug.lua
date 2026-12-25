-- Debug TypeScript and JavaScript. Go, Rust and Bash come from their language packs.
-- F9 sets a breakpoint, F5 starts. A `.vscode/launch.json` in the project is offered as well.

local filetypes = { "typescript", "typescriptreact", "javascript", "javascriptreact" }

--- `tsx` of the project if it has one, because it understands path aliases. Node can run plain TypeScript.
local function runtime()
  local tsx = vim.fs.find("node_modules/.bin/tsx", { path = vim.fn.expand "%:p:h", upward = true })[1]
  return tsx or "node"
end

local function read(path)
  local file = path and io.open(path)
  local text = file and file:read "*a" or ""
  if file then file:close() end
  return text
end

--- The address of the dev server. Suggests the port from the `dev` script or the Vite config, or else the usual one.
local function ask_url()
  return coroutine.create(function(run)
    local root = vim.fs.root(0, "package.json") or vim.fn.getcwd()
    local dev = read(vim.fs.joinpath(root, "package.json")):match '"dev"%s*:%s*"([^\n]*)"' or ""
    local port = dev:match "%-%-port[ =](%d+)" or dev:match "%-p (%d+)"
    if not port and dev:find "next" then port = "3000" end
    port = port or read(vim.fn.glob(root .. "/vite.config.*", true, true)[1]):match "port:%s*(%d+)" or "5173"
    vim.ui.input(
      { prompt = "Address of the dev server: ", default = "http://localhost:" .. port },
      function(url) coroutine.resume(run, url or require("dap").ABORT) end
    )
  end)
end

---@type LazySpec
return {
  "mfussenegger/nvim-dap",
  optional = true,
  opts = function()
    local dap = require "dap"

    for _, kind in ipairs { "node", "chrome" } do
      dap.adapters["pwa-" .. kind] = {
        type = "server",
        host = "localhost",
        port = "${port}",
        executable = { command = "js-debug-adapter", args = { "${port}" } },
      }
      -- the names that VS Code uses in launch.json
      dap.adapters[kind] = function(callback, config)
        config.type = "pwa-" .. kind
        callback(dap.adapters["pwa-" .. kind])
      end
      require("dap.ext.vscode").type_to_filetypes[kind] = filetypes
      require("dap.ext.vscode").type_to_filetypes["pwa-" .. kind] = filetypes
    end

    -- A breakpoint in a component is reached in the browser, not in Node
    local has_firefox = vim.fn.executable "firefox" == 1
    if has_firefox then dap.adapters.firefox = { type = "executable", command = "firefox-debug-adapter" } end

    local skip = { "<node_internals>/**", "**/node_modules/**" }
    for _, filetype in ipairs(filetypes) do
      dap.configurations[filetype] = {
        {
          name = "Run this file",
          type = "pwa-node",
          request = "launch",
          program = "${file}",
          cwd = "${workspaceFolder}",
          runtimeExecutable = runtime,
          console = "integratedTerminal",
          skipFiles = skip,
        },
        {
          name = "Attach to a running Node (started with --inspect)",
          type = "pwa-node",
          request = "attach",
          port = 9229,
          cwd = "${workspaceFolder}",
          skipFiles = skip,
        },
      }
      if has_firefox then
        -- first for files with components, last for the others
        local position = filetype:find "react" and 1 or #dap.configurations[filetype] + 1
        table.insert(dap.configurations[filetype], position, {
          name = "Open the app in Firefox (start the dev server first)",
          type = "firefox",
          request = "launch",
          url = ask_url,
          webRoot = "${workspaceFolder}",
          firefoxExecutable = vim.fn.exepath "firefox",
          skipFiles = { "**/node_modules/**" },
        })
      end
    end
  end,
}
