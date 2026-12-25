local M = {}

local DEFAULT_INSTALL_INFO = {
  url = 'https://github.com/ownself/tree-sitter-shaderlab',
  branch = 'main',
  queries = 'queries',
  files = { 'src/parser.c', 'src/scanner.c' },
}

local config = {
  enabled = true,
  auto_install = true,
  highlight = true,
  parser = nil,
}

local install_attempted = false

local function normalize(opt)
  if opt == false then
    return { enabled = false, auto_install = false, highlight = false, parser = nil }
  end
  if type(opt) == 'table' then
    return {
      enabled = opt.enabled ~= false,
      auto_install = opt.auto_install ~= false,
      highlight = opt.highlight ~= false,
      parser = type(opt.parser) == 'table' and opt.parser or nil,
    }
  end
  return { enabled = true, auto_install = true, highlight = true, parser = nil }
end

local function parser_spec()
  return {
    install_info = vim.tbl_extend('force', {}, DEFAULT_INSTALL_INFO, config.parser or {}),
    filetype = 'shaderlab',
    requires = { 'hlsl' },
    tier = 2,
  }
end

local function get_parsers_module()
  local ok, parsers = pcall(require, 'nvim-treesitter.parsers')
  if not ok or type(parsers) ~= 'table' then return nil end
  return parsers
end

---Returns true when nvim-treesitter is available in the user's configuration.
---@return boolean
function M.available()
  return get_parsers_module() ~= nil
end

---@param lang string
---@return boolean
function M.has_parser(lang)
  return pcall(vim.treesitter.language.add, lang)
end

---@param lang string
---@return boolean
function M.has_queries(lang)
  if #vim.api.nvim_get_runtime_file('queries/' .. lang .. '/highlights.scm', false) == 0 then
    return false
  end
  if lang == 'shaderlab' then
    return #vim.api.nvim_get_runtime_file('queries/shaderlab/injections.scm', false) > 0
  end
  return true
end

---Registers the shaderlab parser with nvim-treesitter (both main and legacy master branches).
---Does not overwrite an upstream parser definition unless the user passed custom `parser` options.
---@return boolean registered
function M.register()
  local parsers = get_parsers_module()
  if not parsers then return false end

  local target = type(parsers.get_parser_configs) == 'function' and parsers.get_parser_configs() or parsers
  if not target.shaderlab or config.parser then
    target.shaderlab = parser_spec()
  end
  pcall(vim.treesitter.language.register, 'shaderlab', 'shaderlab')
  return true
end

local function start_buffer(bufnr)
  if not config.highlight then return end
  if not vim.api.nvim_buf_is_valid(bufnr) or not vim.api.nvim_buf_is_loaded(bufnr) then return end
  if vim.bo[bufnr].filetype ~= 'shaderlab' then return end
  if M.has_parser('shaderlab') then
    pcall(vim.treesitter.start, bufnr, 'shaderlab')
  end
end

local function start_loaded()
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    start_buffer(bufnr)
  end
end

---@return string[]
function M.missing()
  local list = {}
  if not M.has_parser('shaderlab') or not M.has_queries('shaderlab') then
    list[#list + 1] = 'shaderlab'
  end
  if not M.has_parser('hlsl') then
    list[#list + 1] = 'hlsl'
  end
  return list
end

local function install_missing()
  if not config.enabled or not config.auto_install or install_attempted then return end
  if not M.available() then return end

  local missing = M.missing()
  if #missing == 0 then return end

  install_attempted = true
  M.register()

  local ok_ts, ts = pcall(require, 'nvim-treesitter')
  if ok_ts and type(ts) == 'table' and type(ts.install) == 'function' then
    local ok_call, task = pcall(ts.install, missing)
    if ok_call and type(task) == 'table' and type(task.await) == 'function' then
      task:await(function()
        vim.schedule(start_loaded)
      end)
    end
    return
  end

  -- Legacy nvim-treesitter (master branch) fallback.
  if vim.fn.exists(':TSInstall') == 2 then
    vim.schedule(function()
      pcall(vim.cmd, 'TSInstall ' .. table.concat(missing, ' '))
    end)
  end
end

---Called when a shaderlab buffer is opened/attached.
---@param bufnr integer
function M.attach(bufnr)
  if not config.enabled or not M.available() then return end
  if vim.bo[bufnr].filetype ~= 'shaderlab' then return end
  if M.has_parser('shaderlab') then
    start_buffer(bufnr)
  end
  install_missing()
end

---@param group integer
---@param opt boolean|table|nil
function M.setup(group, opt)
  config = normalize(opt)
  install_attempted = false
  if not config.enabled then return end
  if not M.register() then return end

  -- nvim-treesitter (main branch) reloads its parser table and fires User TSUpdate before install/update.
  vim.api.nvim_create_autocmd('User', {
    group = group,
    pattern = 'TSUpdate',
    callback = function() M.register() end,
  })
end

function M.check_health()
  local health = vim.health
  if not config.enabled then
    health.info('Treesitter integration disabled in setup()')
    return
  end
  if not M.available() then
    health.info('nvim-treesitter not detected (optional; LSP semantic highlighting still works)')
    return
  end

  if M.has_parser('shaderlab') and M.has_queries('shaderlab') then
    health.ok('Treesitter parser and queries for shaderlab are installed')
  else
    health.warn('Treesitter parser or queries for shaderlab are missing', {
      'Open a .shader file (auto-installs when treesitter.auto_install is true) or run :TSInstall shaderlab',
    })
  end

  if M.has_parser('hlsl') then
    health.ok('Treesitter parser for hlsl is installed (HLSL/CG block injection ready)')
  else
    health.warn('Treesitter parser for hlsl is missing (needed for HLSLPROGRAM/CGPROGRAM highlighting)', {
      'Open a .shader file or run :TSInstall hlsl',
    })
  end
end

return M
