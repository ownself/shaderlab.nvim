local M = {}
local server = require('shaderlab.server')
local treesitter = require('shaderlab.treesitter')

---@class shaderlab.Options
---@field cmd? string[] Server command. Default: Mason, PATH, then the plugin's own download.
---@field auto_install? boolean Download the server when none is found (default true).
---@field treesitter? boolean|table Optional nvim-treesitter integration (default true; active only when nvim-treesitter is installed).
---@field settings? table Server settings, e.g. { unity = { editorPaths = { ... } } }.
---@field root_dir? string|fun(bufnr: integer): string? Override project root detection.
---@field capabilities? table
---@field on_exit? function
---@field index_notifications? boolean Show workspace index progress (default true).
local options = {}
local failed = false

local filetypes = { 'shaderlab', 'hlsl' }
local profiles = { 'd3d11', 'vulkan', 'gles3', 'symbolic' }
local watched = { hlsl = true, hlsli = true, cginc = true, cg = true, shader = true, compute = true, json = true }

local function notify(message, level) vim.notify('shaderlab.nvim: ' .. message, level or vim.log.levels.INFO) end

local function unity_root(file)
  for dir in vim.fs.parents(file) do
    if vim.fn.filereadable(dir .. '/ProjectSettings/ProjectVersion.txt') == 1
      and vim.fn.isdirectory(dir .. '/Assets') == 1 and vim.fn.isdirectory(dir .. '/Packages') == 1 then
      return dir
    end
  end
end

local function root_dir(bufnr)
  local file = vim.fs.normalize(vim.api.nvim_buf_get_name(bufnr))
  if file == '' then return end
  local root = options.root_dir
  if type(root) == 'function' then root = root(bufnr) end
  root = root or unity_root(file)
  if not root then
    -- HLSL is not specific to Unity: leave files of other projects alone.
    if vim.bo[bufnr].filetype == 'hlsl' then return end
    root = vim.fs.root(bufnr, '.git') or vim.fs.dirname(file)
  end
  return vim.fs.normalize(root)
end

local function index_progress()
  local latest = -1
  local labels = { discoveryReady = 'discovery ready', finished = 'build finished' }
  return function(err, result)
    if err or not result or options.index_notifications == false then return end
    local generation = result.generation or -1
    if generation < latest then return end
    latest = generation
    vim.schedule(function()
      if generation < latest then return end
      notify(('index %s: %.2fs, %d sources, %.1f MiB'):format(labels[result.state] or result.state or 'unknown',
        (result.elapsedMs or 0) / 1000, result.sources or 0, (result.workingSetBytes or 0) / 1048576))
    end)
  end
end

local function start(bufnr, cmd)
  local root = root_dir(bufnr)
  if not root then return end
  local capabilities = options.capabilities
  if not capabilities then
    local shared = vim.lsp.config and vim.lsp.config['*']
    capabilities = vim.tbl_deep_extend('force', vim.lsp.protocol.make_client_capabilities(), shared and shared.capabilities or {})
  end
  vim.lsp.start({
    name = 'shaderlab_ls',
    cmd = cmd,
    root_dir = root,
    capabilities = capabilities,
    on_exit = options.on_exit,
    init_options = options.settings,
    handlers = { ['shaderlab/indexProgress'] = index_progress() },
    settings = options.settings and { shaderlab = options.settings },
    flags = { debounce_text_changes = 50 },
  }, { bufnr = bufnr })
end

local function start_loaded(cmd)
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) and vim.tbl_contains(filetypes, vim.bo[bufnr].filetype) then start(bufnr, cmd) end
  end
end

---The server command in use and where it comes from, or nil when no server is available.
---@return string[]? cmd, string? source
function M.command()
  if options.cmd then return options.cmd, 'setup()' end
  local path, source = server.find()
  if path then return { path }, source end
end

local function attach(bufnr)
  local cmd = M.command()
  if cmd then return start(bufnr, cmd) end
  -- After a failure, wait for :ShaderLabUpdate instead of retrying for every file.
  if failed or not root_dir(bufnr) then return end
  if options.auto_install == false then
    failed = true
    return notify('server not found. Run :ShaderLabUpdate or set `cmd`.', vim.log.levels.WARN)
  end
  M.update()
end

---Restart running servers after an update, and start one for every open file.
local function restart(stop)
  local clients = stop and vim.lsp.get_clients({ name = 'shaderlab_ls' }) or {}
  for _, client in ipairs(clients) do client:stop() end
  local attempts = 0
  local function poll()
    for _, client in ipairs(clients) do
      if not client:is_stopped() then
        attempts = attempts + 1
        if attempts == 60 then client:stop(true) end -- No answer for 3 seconds.
        return vim.defer_fn(poll, 50)
      end
    end
    local cmd = M.command()
    if cmd then start_loaded(cmd) end
    server.prune()
  end
  poll()
end

local updating = false
---Install the latest server release, or repair a damaged download.
function M.update()
  if updating then return end
  local cmd, source = M.command()
  if cmd and source ~= 'shaderlab.nvim' then return notify(('the server comes from %s; update it there.'):format(source)) end
  updating = true
  notify(cmd and 'checking for a server update...' or 'downloading the language server...')
  server.update(function(result, err)
    updating = false
    failed = not M.command()
    if not result then return notify(err .. '\nRun :ShaderLabUpdate to retry.', vim.log.levels.ERROR) end
    notify(('shaderlab-ls %s %s.'):format(result.version, result.changed and 'installed' or 'is up to date'))
    restart(result.changed)
  end)
end

local function execute(command, arguments, callback)
  local bufnr = vim.api.nvim_get_current_buf()
  local client = vim.lsp.get_clients({ name = 'shaderlab_ls', bufnr = bufnr })[1]
  if not client then return notify('no ShaderLab server is attached to this buffer', vim.log.levels.ERROR) end
  if type(arguments) == 'function' then arguments = arguments(client) end
  client:request('workspace/executeCommand', { command = command, arguments = arguments }, function(err, result)
    if err then return notify(err.message or tostring(err), vim.log.levels.ERROR) end
    callback(result)
  end, bufnr)
end

local function show(result) notify(vim.inspect(result)) end

function M.info()
  execute('shaderlab.environmentStatus', { vim.uri_from_bufnr(0) }, function(status)
    notify(table.concat({
      'project: ' .. (status.projectRoot or 'not a Unity project'),
      'project version: ' .. (status.version or 'unknown'),
      ('editor: %s'):format(status.editorPath and ('%s (%s)'):format(status.editorPath, status.matchedVersion or 'unknown') or 'not found'),
      'analysis profile: ' .. (status.analysisProfile or 'unknown'),
      unpack(status.reasons or {}),
    }, '\n'))
  end)
end

function M.platform(profile)
  if profile == '' then return M.info() end
  if not vim.tbl_contains(profiles, profile) then
    return notify('expected one of: ' .. table.concat(profiles, ', '), vim.log.levels.ERROR)
  end
  execute('shaderlab.setAnalysisProfile', { profile }, function(result) notify('analysis profile: ' .. result.analysisProfile) end)
end

function M.variant(value)
  if value == '' then return execute('shaderlab.environmentStatus', { vim.uri_from_bufnr(0) }, show) end
  local setting
  if value == 'editor' or value == 'symbolic' then
    setting = { mode = value }
  else
    local ok, parsed = pcall(vim.json.decode, value)
    if not ok then return notify('expected editor, symbolic, or a JSON object', vim.log.levels.ERROR) end
    setting = parsed
  end
  execute('shaderlab.setAnalysisVariant', { setting }, show)
end

function M.reference_status()
  execute('shaderlab.referenceStatus', function(client)
    local params = vim.lsp.util.make_position_params(0, client.offset_encoding)
    params.context = { includeDeclaration = true }
    return { params }
  end, show)
end

---@param opts? shaderlab.Options
function M.setup(opts)
  M.configured = true
  options = opts or {}
  failed = false

  local command = vim.api.nvim_create_user_command
  command('ShaderLabInfo', M.info, { desc = 'Show the detected Unity project and editor' })
  command('ShaderLabUpdate', M.update, { desc = 'Install or update the ShaderLab language server' })
  command('ShaderLabPlatform', function(args) M.platform(args.args) end, {
    nargs = '?', complete = function() return profiles end, desc = 'Set the graphics API assumed by the analysis',
  })
  command('ShaderLabVariant', function(args) M.variant(args.args) end, {
    nargs = '*', desc = 'Set the analysis variant: editor, symbolic, or a JSON object',
  })
  command('ShaderLabReferencesStatus', M.reference_status, { desc = 'Explain reference coverage at the cursor' })

  local group = vim.api.nvim_create_augroup('ShaderLab', { clear = true })
  treesitter.setup(group, options.treesitter)
  vim.api.nvim_create_autocmd('FileType', {
    group = group,
    pattern = filetypes,
    callback = function(event)
      treesitter.attach(event.buf)
      attach(event.buf)
    end,
  })
  -- Fallback for clients without native file watching.
  vim.api.nvim_create_autocmd('BufWritePost', {
    group = group,
    callback = function(event)
      local name = vim.fs.normalize(vim.api.nvim_buf_get_name(event.buf))
      if not watched[vim.fn.fnamemodify(name, ':e')] then return end
      for _, client in ipairs(vim.lsp.get_clients({ name = 'shaderlab_ls' })) do
        if vim.startswith(name, client.config.root_dir .. '/') then
          client:notify('workspace/didChangeWatchedFiles', { changes = { { uri = vim.uri_from_fname(name), type = 2 } } })
        end
      end
    end,
  })
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) and vim.tbl_contains(filetypes, vim.bo[bufnr].filetype) then
      treesitter.attach(bufnr)
      attach(bufnr)
    end
  end
end

return M
