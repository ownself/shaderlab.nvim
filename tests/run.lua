-- Run from the plugin directory: nvim --clean --headless -l tests/run.lua
-- The server and the download are stubs, so this works offline.
local temp = vim.fs.normalize(vim.fn.tempname())
local stdpath = vim.fn.stdpath
vim.fn.stdpath = function(what) return what == 'data' and temp .. '/data' or stdpath(what) end
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.cmd('filetype on')
vim.cmd('runtime plugin/shaderlab.lua')

local server = require('shaderlab.server')
local release = require('shaderlab.release')
local shaderlab = require('shaderlab')
local asset = assert(server.asset(), 'unsupported test platform')

local function eq(actual, expected)
  if not vim.deep_equal(actual, expected) then
    error(('expected %s, got %s'):format(vim.inspect(expected), vim.inspect(actual)), 2)
  end
end
local function write(path, text)
  vim.fn.mkdir(vim.fs.dirname(path), 'p')
  local file = assert(io.open(path, 'wb'))
  file:write(text)
  file:close()
end

local messages, started, downloads = {}, {}, 0
vim.notify = function(message) messages[#messages + 1] = message end
vim.lsp.start = function(config)
  started[#started + 1] = { cmd = config.cmd, root = config.root_dir, init = config.init_options }
end
local mason, on_path = false, ''
local executable, exepath = vim.fn.executable, vim.fn.exepath
vim.fn.executable = function(name)
  if name:find('/mason/bin/', 1, true) then return mason and 1 or 0 end
  return executable(name)
end
vim.fn.exepath = function(name) return name == 'shaderlab-ls' and on_path or exepath(name) end

local content = 'stub server\0with binary\r\ncontent'
local system = vim.system
vim.system = function(command, opts, callback)
  if command[1] ~= 'curl' then return system(command, opts, callback) end
  downloads = downloads + 1
  eq(command[#command], ('https://github.com/ownself/shaderlab-ls/releases/download/v%s/%s'):format(release.version, asset))
  write(command[#command - 1], content)
  callback({ code = 0, stdout = '', stderr = '' })
end
local function settle(condition)
  assert(vim.wait(10000, condition, 10), 'timed out; messages: ' .. vim.inspect(messages))
end

for _, name in ipairs({ 'Assets', 'Packages' }) do vim.fn.mkdir(temp .. '/unity/' .. name, 'p') end
write(temp .. '/unity/ProjectSettings/ProjectVersion.txt', 'm_EditorVersion: 2022.3.1f1\n')
write(temp .. '/unity/Assets/a.shader', 'Shader "A" {}\n')
write(temp .. '/unity/Assets/b.hlsli', 'float x;\n')
write(temp .. '/other/c.hlsl', 'float x;\n')

-- Without configuration, setup runs by itself.
settle(function() return shaderlab.configured end)

-- HLSL outside Unity neither starts nor downloads anything.
vim.cmd.edit(temp .. '/other/c.hlsl')
eq(vim.bo.filetype, 'hlsl')
eq(downloads, 0)
eq(#started, 0)

-- A corrupted download is rejected, removed, and not retried for every file.
release.sha256[asset] = ('0'):rep(64)
vim.cmd.edit(temp .. '/unity/Assets/a.shader')
settle(function() return messages[#messages]:find('checksum mismatch', 1, true) end)
eq(executable(server.path()), 0)
eq(vim.fn.readdir(vim.fs.dirname(server.path())), {})
vim.cmd.edit(temp .. '/unity/Assets/b.hlsli')
eq(vim.bo.filetype, 'hlsl')
eq(downloads, 1)
eq(#started, 0)

-- A verified download starts the server for every open Unity file.
local reference = temp .. '/reference'
write(reference, content)
local hash = vim.fn.has('win32') == 1 and { 'certutil', '-hashfile', reference, 'SHA256' }
  or executable('sha256sum') == 1 and { 'sha256sum', reference }
  or { 'shasum', '-a', '256', reference }
release.sha256[asset] = system(hash, { text = true }):wait().stdout:match(('%x'):rep(64)):lower()
vim.cmd('ShaderLabInstall')
settle(function() return #started == 2 end)
eq(started[1].cmd, { server.path() })
eq(started[1].root, temp .. '/unity')
eq(started[1].init, nil)
eq({ server.find() }, { server.path(), 'shaderlab.nvim' })
eq(downloads, 2)

-- An installed server is reused; PATH, Mason and `cmd` override it, in increasing order.
local function command()
  started = {}
  vim.api.nvim_exec_autocmds('FileType', { group = 'ShaderLab', pattern = 'hlsl' })
  eq(#started, 1)
  return started[1].cmd[1]
end
eq(command(), server.path())
on_path = '/path/shaderlab-ls'
eq(command(), on_path)
mason = true
assert(command():find('/mason/bin/', 1, true))
started = {}
shaderlab.setup({ cmd = { 'custom' }, settings = { unity = { editorPaths = { '/unity' } } } })
eq(#started, 2)
eq(started[1].cmd, { 'custom' })
eq(started[1].init, { unity = { editorPaths = { '/unity' } } })
eq(downloads, 2)

vim.fn.delete(temp, 'rf')
print('shaderlab.nvim tests passed')
