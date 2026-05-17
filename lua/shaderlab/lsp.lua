local Project = require("shaderlab.project")

local M = {}

---@type integer|nil
M.client_id = nil

---Build the LSP settings table to pass to the server.
---This maps the user-facing config keys to the shaderlab LSP settings schema.
---@param config ShaderlabConfig
---@param project ShaderlabProjectInfo|nil
---@return table
local function build_settings(config, project)
  local settings = {
    shaderlab = {
      completion = {
        basic = config.completion.basic,
        unity = config.completion.unity,
        urp = config.completion.urp,
        word = config.completion.word,
      },
      analysis = {
        semantic = config.analysis.semantic,
      },
      engine = {
        unityEditorPath = config.engine.unityEditorPath,
      },
      search = {
        rgPath = config.search.rgPath,
        timeoutSeconds = config.search.timeoutSeconds,
      },
      index = {
        maxFileSizeBytes = config.index.maxFileSizeBytes,
        maxParallelism = config.index.maxParallelism,
      },
    },
  }

  -- Override engine.unityEditorPath if project detection found one
  if project and project.unity_editor_path and not config.engine.unityEditorPath then
    settings.shaderlab.engine.unityEditorPath = project.unity_editor_path
  end

  return settings
end

---Shaderlab file types that trigger LSP attachment.
local SHADERLAB_FILETYPES = {
  "shaderlab",
}

---Start the shaderlab-ls LSP client.
---@param config ShaderlabConfig
---@param project ShaderlabProjectInfo|nil
---@return integer|nil client_id
function M.start(config, project)
  -- Check if already running for this buffer
  if M.client_id then
    local client = vim.lsp.get_client_by_id(M.client_id)
    if client and not client.is_stopped() then
      return M.client_id
    end
    M.client_id = nil
  end

  local bin = Project.find_binary(config)
  if not bin then
    vim.notify(
      "[shaderlab.nvim] shaderlab-ls binary not found. "
        .. "Set config.bin_path or install shaderlab-ls.",
      vim.log.levels.WARN
    )
    return nil
  end

  local root_dir = Project.get_root_dir(project)

  local settings = build_settings(config, project)

  -- Ensure workspace/configuration capability is explicitly advertised.
  -- OmniSharp uses workspace/configuration for per-document settings;
  -- without this the server blocks for 5 min on GetScopedConfiguration.
  local capabilities = vim.lsp.protocol.make_client_capabilities()
  capabilities.workspace = capabilities.workspace or {}
  capabilities.workspace.configuration = true

  M.client_id = vim.lsp.start({
    name = "shaderlab-ls",
    cmd = { bin },
    root_dir = root_dir,
    capabilities = capabilities,
    settings = settings,
    filetypes = SHADERLAB_FILETYPES,

    -- Register workspace/configuration handler explicitly.
    -- This responds to the server's GetScopedConfiguration() calls
    -- without blocking the LSP processing queue for 5 minutes.
    handlers = {
      ["workspace/configuration"] = function(err, result, ctx, cfg)
        if err then
          return vim.NIL
        end
        local items = result.items
        local response = {}
        for _, item in ipairs(items) do
          if item.section then
            -- Handle dotted section paths (e.g., "shaderlab" → settings.shablab)
            local keys = vim.split(item.section, ".", { plain = true })
            local value = settings
            local found = true
            for _, key in ipairs(keys) do
              if value == nil or type(value) ~= "table" then
                found = false
                break
              end
              value = value[key]
            end
            response[#response + 1] = found and value or vim.NIL
          else
            response[#response + 1] = vim.NIL
          end
        end
        return response
      end,
    },

    -- Logging: trace LSP protocol messages when debug is enabled
    on_init = function(client)
      if config.debug then
        vim.lsp.set_log_level("debug")
        vim.notify("[shaderlab.nvim] Debug logging enabled. See :LspLog", vim.log.levels.INFO)
      end
    end,

    on_exit = function(code, signal)
      M.client_id = nil
      if code and code ~= 0 then
        vim.notify(
          string.format("[shaderlab.nvim] shaderlab-ls exited with code %d", code),
          vim.log.levels.WARN
        )
      end
    end,
  })

  if M.client_id then
    vim.notify(
      string.format("[shaderlab.nvim] LSP started (engine: %s, root: %s)", 
        project and project.engine or "unknown",
        root_dir),
      vim.log.levels.INFO
    )
  end

  return M.client_id
end

---Stop the running shaderlab-ls LSP client.
function M.stop()
  if not M.client_id then
    return
  end

  local client = vim.lsp.get_client_by_id(M.client_id)
  if client then
    client.stop()
  end
  M.client_id = nil
end

---Restart the LSP client.
---@param config ShaderlabConfig
---@param project ShaderlabProjectInfo|nil
---@return integer|nil client_id
function M.restart(config, project)
  M.stop()
  return M.start(config, project)
end

---Get current project info for display.
---@return ShaderlabProjectInfo|nil
function M.get_project_info()
  if M.client_id then
    local client = vim.lsp.get_client_by_id(M.client_id)
    if client and not client.is_stopped() then
      -- Project info is stored in the root_dir / settings
      return {
        root = client.root_dir,
        engine = "unknown", -- could parse from settings
      }
    end
  end
  return nil
end

return M