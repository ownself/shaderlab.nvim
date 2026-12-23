local M = {}
local release = require('shaderlab.release')
local uv = vim.uv
local waiting

local function is_windows() return vim.fn.has('win32') == 1 end

---Release asset for this machine, or nil when no prebuilt server exists.
function M.asset()
  local uname = uv.os_uname()
  local machine = uname.machine:lower()
  local arm = machine == 'arm64' or machine == 'aarch64'
  if is_windows() then return 'shaderlab-ls-win-x64.exe' end -- Windows on Arm runs x64 programs.
  if uname.sysname == 'Darwin' then return arm and 'shaderlab-ls-osx-arm64' or 'shaderlab-ls-osx-x64' end
  if uname.sysname == 'Linux' and machine == 'x86_64' then return 'shaderlab-ls-linux-x64' end
end

---Where this plugin keeps the server version it was released with.
function M.path()
  return vim.fs.joinpath(vim.fn.stdpath('data'), 'shaderlab.nvim', release.version,
    is_windows() and 'shaderlab-ls.exe' or 'shaderlab-ls')
end

---Find an available server: Mason, PATH, then the plugin's own download.
---@return string? path, string? source
function M.find()
  local mason = vim.fs.joinpath(vim.fn.stdpath('data'), 'mason', 'bin', is_windows() and 'shaderlab-ls.cmd' or 'shaderlab-ls')
  if vim.fn.executable(mason) == 1 then return mason, 'Mason' end
  local path = vim.fn.exepath('shaderlab-ls')
  if path ~= '' then return path, 'PATH' end
  if vim.fn.executable(M.path()) == 1 then return M.path(), 'shaderlab.nvim' end
end

local function hash_command(file)
  if is_windows() then return { 'certutil', '-hashfile', file, 'SHA256' } end
  if vim.fn.executable('sha256sum') == 1 then return { 'sha256sum', file } end
  return { 'shasum', '-a', '256', file }
end

---Run a command; a missing program is reported like any other failure.
local function run(command, callback)
  local ok, err = pcall(vim.system, command, { text = true }, vim.schedule_wrap(function(result)
    local detail = vim.trim(result.stderr or '')
    callback(result.code == 0, result.code == 0 and (result.stdout or '') or (detail ~= '' and detail or 'exit code ' .. result.code))
  end))
  if not ok then vim.schedule(function() callback(false, tostring(err)) end) end
end

---Download and verify the pinned server. Concurrent calls share one download.
---@param callback fun(path: string?, err: string?)
function M.install(callback)
  if waiting then
    table.insert(waiting, callback)
    return
  end
  waiting = { callback }
  local target = M.path()
  -- Unique per process, so several Neovim instances can install at the same time.
  local partial = ('%s.%d.partial'):format(target, uv.os_getpid())
  local function finish(path, err)
    local callbacks = waiting
    waiting = nil
    if not path then vim.fn.delete(partial) end
    for _, done in ipairs(callbacks) do done(path, err) end
  end

  local asset = M.asset()
  if not asset then
    return finish(nil, 'no prebuilt server for this platform; build shaderlab-ls and set `cmd`')
  end
  vim.fn.mkdir(vim.fs.dirname(target), 'p')
  local url = release.url:format(release.version, asset)
  run({ 'curl', '--fail', '--silent', '--show-error', '--location', '--proto', '=https',
    '--connect-timeout', '20', '--output', partial, url }, function(downloaded, err)
    if not downloaded then return finish(nil, ('download of %s failed: %s'):format(url, err)) end
    run(hash_command(partial), function(hashed, output)
      if not hashed then return finish(nil, 'could not verify the download: ' .. output) end
      local actual
      for word in output:gmatch('%x+') do
        if #word == 64 then actual = word:lower() break end
      end
      if actual ~= release.sha256[asset] then
        return finish(nil, ('checksum mismatch for %s: got %s'):format(asset, actual or 'nothing'))
      end
      if not is_windows() then uv.fs_chmod(partial, 493) end -- 0755
      local renamed, rename_err = uv.fs_rename(partial, target)
      -- Another instance may have installed, and already be running, the same verified file.
      if not renamed and vim.fn.executable(target) == 0 then return finish(nil, rename_err) end
      vim.fn.delete(partial)
      finish(target)
    end)
  end)
end

return M
