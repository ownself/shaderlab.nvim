-- Finds, downloads and updates the language server. build.lua loads this file on its own, before
-- the plugin is set up, so it must not require other modules of this plugin.
local M = {}
local uv = vim.uv
local releases = 'https://github.com/ownself/shaderlab-ls/releases'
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

---Downloads are kept as <data>/shaderlab.nvim/<version>/shaderlab-ls: on Windows a running server
---cannot be replaced, but a new version can be installed next to it.
local function root() return vim.fs.joinpath(vim.fn.stdpath('data'), 'shaderlab.nvim') end
local function path_of(version) return vim.fs.joinpath(root(), version, is_windows() and 'shaderlab-ls.exe' or 'shaderlab-ls') end
local function parse(version) return vim.version.parse(version, { strict = true }) end

---Newest version downloaded by this plugin.
---@return string? version, string? path
function M.installed()
  local newest
  for name in vim.fs.dir(root()) do
    if parse(name) and vim.fn.executable(path_of(name)) == 1 and (not newest or vim.version.gt(name, newest)) then newest = name end
  end
  if newest then return newest, path_of(newest) end
end

---Find an available server: Mason, PATH, then the plugin's own download.
---@return string? path, string? source
function M.find()
  local mason = vim.fs.joinpath(vim.fn.stdpath('data'), 'mason', 'bin', is_windows() and 'shaderlab-ls.cmd' or 'shaderlab-ls')
  if vim.fn.executable(mason) == 1 then return mason, 'Mason' end
  local path = vim.fn.exepath('shaderlab-ls')
  if path ~= '' then return path, 'PATH' end
  local _, own = M.installed()
  if own then return own, 'shaderlab.nvim' end
end

---Delete downloads older than the installed version. A server that is still running, possibly in
---another Neovim, cannot be deleted on Windows; the next update tries again.
function M.prune()
  local current = M.installed()
  if not current then return end
  for name in vim.fs.dir(root()) do
    if parse(name) and vim.version.lt(name, current) then
      pcall(vim.fs.rm, vim.fs.joinpath(root(), name), { recursive = true, force = true })
    end
  end
end

---Run a command; a missing program is reported like any other failure.
---@param callback fun(output: string?, err: string?)
local function run(command, callback)
  local ok, err = pcall(vim.system, command, { text = true }, vim.schedule_wrap(function(result)
    if result.code == 0 then return callback(result.stdout or '') end
    local detail = vim.trim(result.stderr or '')
    callback(nil, detail ~= '' and detail or 'exit code ' .. result.code)
  end))
  if not ok then vim.schedule(function() callback(nil, tostring(err)) end) end
end

local function curl(url, arguments, callback)
  run(vim.list_extend({ 'curl', '--fail', '--silent', '--show-error', '--location', '--proto', '=https',
    '--connect-timeout', '20', '--speed-limit', '1', '--speed-time', '30' }, vim.list_extend(arguments, { url })), callback)
end

---@param callback fun(hash: string?, err: string?)
local function sha256(file, callback)
  local command = { 'shasum', '-a', '256', file }
  if is_windows() then
    command = { 'certutil', '-hashfile', file, 'SHA256' }
  elseif vim.fn.executable('sha256sum') == 1 then
    command = { 'sha256sum', file }
  end
  run(command, function(output, err)
    if not output then return callback(nil, err) end
    for word in output:gmatch('%x+') do
      if #word == 64 then return callback(word:lower()) end
    end
    callback(nil, 'unexpected output from ' .. command[1])
  end)
end

---Avoids the GitHub API: it allows 60 anonymous requests per hour for everyone behind the same IP address.
---@param callback fun(release: { version: string, url: string, sha256: string }?, err: string?)
local function latest(callback)
  local asset = M.asset()
  if not asset then return callback(nil, 'no prebuilt server for this platform; build shaderlab-ls and set `cmd`') end
  -- Redirects to .../releases/tag/v<version>; prereleases are never "latest".
  curl(releases .. '/latest', { '--head', '--write-out', '%{url_effective}' }, function(output, err)
    if not output then return callback(nil, 'could not check the latest release: ' .. err) end
    local version = output:match('/releases/tag/v([%w.-]+)$')
    if not version or not parse(version) then return callback(nil, 'could not determine the latest release') end
    local files = ('%s/download/v%s/'):format(releases, version)
    curl(files .. 'SHA256SUMS', {}, function(checksums, checksums_err)
      if not checksums then return callback(nil, ('could not get the checksums of release %s: %s'):format(version, checksums_err)) end
      for hash, name in checksums:gmatch('(%x+)%s+%*?([^\r\n]+)') do
        if name == asset and #hash == 64 then
          return callback({ version = version, url = files .. asset, sha256 = hash:lower() })
        end
      end
      callback(nil, ('release %s has no checksum for %s'):format(version, asset))
    end)
  end)
end

local function download(release, callback)
  local target = path_of(release.version)
  -- Unique, so several Neovim instances can install at the same time.
  local partial = ('%s.%d-%d.partial'):format(target, uv.os_getpid(), uv.hrtime())
  local function finish(err)
    vim.fn.delete(partial)
    callback(err)
  end
  vim.fn.mkdir(vim.fs.dirname(target), 'p')
  curl(release.url, { '--output', partial }, function(output, err)
    if not output then return finish(('download of %s failed: %s'):format(release.url, err)) end
    sha256(partial, function(hash, hash_err)
      if not hash then return finish('could not verify the download: ' .. hash_err) end
      if hash ~= release.sha256 then return finish('checksum mismatch for ' .. release.url) end
      if not is_windows() then uv.fs_chmod(partial, 493) end -- 0755
      local renamed, rename_err = uv.fs_rename(partial, target)
      if renamed then return finish() end
      -- Another instance may have installed, and already be running, the same file.
      sha256(target, function(existing) finish(existing ~= release.sha256 and rename_err or nil) end)
    end)
  end)
end

---@class shaderlab.UpdateResult
---@field version string Installed version.
---@field changed boolean Whether a server was downloaded.

---Install the latest release unless it is already present and intact. Concurrent calls share one update.
---@param callback fun(result: shaderlab.UpdateResult?, err: string?)
function M.update(callback)
  if waiting then
    table.insert(waiting, callback)
    return
  end
  waiting = { callback }
  local function finish(result, err)
    local callbacks = waiting
    waiting = nil
    for _, done in ipairs(callbacks) do done(result, err) end
  end
  latest(function(release, err)
    if not release then return finish(nil, err) end
    local function install()
      download(release, function(download_err)
        if download_err then return finish(nil, download_err) end
        finish({ version = release.version, changed = true })
      end)
    end
    local current, path = M.installed()
    if not current or vim.version.gt(release.version, current) then return install() end
    if current ~= release.version then return finish({ version = current, changed = false }) end
    sha256(path, function(hash)
      if hash ~= release.sha256 then return install() end
      finish({ version = current, changed = false })
    end)
  end)
end

return M
