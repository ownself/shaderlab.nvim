---@class ShaderlabConfig
---@field bin_path string|nil Path to shaderlab-ls binary
---@field engine_type string "auto"|"unity"|"unreal"
---@field debug boolean Enable LSP debug logging
---@field completion table
---@field analysis table
---@field engine table
---@field search table
---@field index table

local Config = require("shaderlab.config")
local Project = require("shaderlab.project")
local Lsp = require("shaderlab.lsp")

local M = {}

---Setup shaderlab.nvim with user configuration.
---
---```lua
---require('shaderlab').setup({
---   bin_path = nil,              -- auto-detect
---   engine_type = 'auto',        -- 'auto' | 'unity' | 'unreal'
---   debug = false,
---   completion = { basic = true, unity = true, urp = true, word = false },
---   analysis  = { semantic = true },
---   engine    = { unityEditorPath = nil },
---})
---```
---@param user_opts ShaderlabConfig|nil
function M.setup(user_opts)
  -- Mark as initialized before anything else (guards against duplicate setup)
  M._initialized = true

  -- Merge user config with defaults
  local config = vim.tbl_deep_extend("force", vim.deepcopy(Config.defaults), user_opts or {})

  -- Store config for later access
  M.config = config

  -- Detect project environment
  local project = Project.detect()

  -- Override engine type if user explicitly set one
  if config.engine_type ~= "auto" and project then
    project.engine = config.engine_type
  elseif config.engine_type ~= "auto" and not project then
    -- User forced an engine type even though no project was detected
    project = {
      engine = config.engine_type,
      root = vim.fn.getcwd(),
    }
  end

  M.project = project

  -- Register filetype detection (so .shader etc. get recognized)
  M.setup_filetypes()

  -- Register health check
  -- NOTE: health.lua auto-registers via the naming convention.
  -- The files are found based on being in lua/ and matching the pattern.

  -- Create user commands
  M.create_commands()

  -- Auto-start LSP when a shaderlab file is opened
  M.setup_autocmds(config, project)
end

---Register shaderlab filetypes so .shader/.cginc/etc. are recognized.
function M.setup_filetypes()
  -- Neovim >= 0.10: use the modern API
  local ok, _ = pcall(function()
    vim.filetype.add({
      extension = {
        shader = "shaderlab",
        cginc = "shaderlab",
        cg = "shaderlab",
        hlsl = "shaderlab",
        hlsli = "shaderlab",
        compute = "shaderlab",
        usf = "shaderlab",
        ush = "shaderlab",
      },
    })
  end)

  -- Fallback: autocmds for Neovim < 0.10
  if not ok then
    vim.api.nvim_create_autocmd({ "BufNewFile", "BufRead" }, {
      pattern = {
        "*.shader", "*.cginc", "*.cg", "*.hlsl",
        "*.hlsli", "*.compute", "*.usf", "*.ush",
      },
      callback = function()
        vim.bo.filetype = "shaderlab"
      end,
      group = vim.api.nvim_create_augroup("ShaderlabFtdetect", { clear = true }),
    })
  end
end

---Create Neovim autocommands that start the LSP when a shaderlab file is opened.
---@param config ShaderlabConfig
---@param project ShaderlabProjectInfo|nil
function M.setup_autocmds(config, project)
  vim.api.nvim_create_autocmd("FileType", {
    pattern = "shaderlab",
    callback = function()
      Lsp.start(config, project)
    end,
    group = vim.api.nvim_create_augroup("ShaderlabFileType", { clear = true }),
  })

  -- Also try to start immediately if current buffer is already a shader file
  if vim.bo.filetype == "shaderlab" then
    Lsp.start(config, project)
  end
end

---Create user commands.
function M.create_commands()
  vim.api.nvim_create_user_command("ShaderlabInfo", function()
    local project = M.project
    local config = M.config or Config.defaults
    local client_id = Lsp.client_id
    local status = "not running"

    if client_id then
      local client = vim.lsp.get_client_by_id(client_id)
      status = client and not client.is_stopped() and "running" or "stopped"
    end

    local lines = {
      "=== shaderlab.nvim ===",
      string.format("  LSP client: %s (id: %s)", status, client_id or "nil"),
      string.format("  Binary:     %s", Project.find_binary(config) or "NOT FOUND"),
    }

    if project then
      vim.list_extend(lines, {
        string.format("  Engine:     %s", project.engine),
        string.format("  Root:       %s", project.root or "?"),
        string.format("  Version:    %s", project.unity_version or "N/A"),
        string.format("  Editor:     %s", project.unity_editor_path or "N/A"),
      })
    else
      table.insert(lines, "  Project:    not detected")
    end

    -- Print each line separately for clean output
    for _, line in ipairs(lines) do
      vim.print(line)
    end
  end, {})

  vim.api.nvim_create_user_command("ShaderlabStart", function()
    local config = M.config or Config.defaults
    local project = M.project
    Lsp.start(config, project)
  end, {})

  vim.api.nvim_create_user_command("ShaderlabRestart", function()
    local config = M.config or Config.defaults
    local project = M.project
    Lsp.restart(config, project)
  end, {})

  vim.api.nvim_create_user_command("ShaderlabStop", function()
    Lsp.stop()
  end, {})
end

return M