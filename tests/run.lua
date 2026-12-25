-- Run from the plugin directory: nvim --clean --headless -l tests/run.lua
-- The server, GitHub and LSP clients are stubs, so this works offline.
local temp = vim.fs.normalize(vim.fn.tempname())
local stdpath = vim.fn.stdpath
vim.fn.stdpath = function(what) return what == 'data' and temp .. '/data' or stdpath(what) end
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.cmd('filetype on')
vim.cmd('runtime plugin/shaderlab.lua')

local server = require('shaderlab.server')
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
local function read(path)
  local file = assert(io.open(path, 'rb'))
  local text = file:read('*a')
  file:close()
  return text
end

local messages, started, clients = {}, {}, {}
vim.notify = function(message) messages[#messages + 1] = message end
vim.lsp.get_clients = function() return clients end
vim.lsp.start = function(config)
  for _, client in ipairs(clients) do assert(client.stopped, 'started before the old server stopped') end
  started[#started + 1] = { cmd = config.cmd, root = config.root_dir, init = config.init_options }
end
local mason, on_path = false, ''
local executable, exepath = vim.fn.executable, vim.fn.exepath
vim.fn.executable = function(name)
  if name:find('/mason/bin/', 1, true) then return mason and 1 or 0 end
  return executable(name)
end
vim.fn.exepath = function(name) return name == 'shaderlab-ls' and on_path or exepath(name) end

local system = vim.system
local function sha256(path)
  local command = vim.fn.has('win32') == 1 and { 'certutil', '-hashfile', path, 'SHA256' }
    or executable('sha256sum') == 1 and { 'sha256sum', path }
    or { 'shasum', '-a', '256', path }
  return system(command, { text = true }):wait().stdout:match(('%x'):rep(64)):lower()
end

local github = { checks = 0, downloads = 0, offline = false }
local function publish(version, corrupted)
  github.version, github.content = version, 'server ' .. version .. '\0with binary\r\ncontent'
  write(temp .. '/reference', github.content)
  github.digest = corrupted and ('0'):rep(64) or sha256(temp .. '/reference')
end
vim.system = function(command, opts, callback)
  if command[1] ~= 'curl' then return system(command, opts, callback) end
  local url = command[#command]
  if github.offline then return callback({ code = 6, stdout = '', stderr = 'offline' }) end
  local releases = 'https://github.com/ownself/shaderlab-ls/releases'
  local files = ('%s/download/v%s/'):format(releases, github.version)
  if url == releases .. '/latest' then
    github.checks = github.checks + 1
    local page = ('%s/tag/v%s'):format(releases, github.version)
    return callback({ code = 0, stderr = '', stdout = ('HTTP/1.1 302 Found\r\nLocation: %s\r\n\r\nHTTP/1.1 200 OK\r\n\r\n%s'):format(page, page) })
  end
  if url == files .. 'SHA256SUMS' then
    return callback({ code = 0, stderr = '', stdout = ('%s  other\n%s  %s\n'):format(('1'):rep(64), github.digest, asset) })
  end
  eq(url, files .. asset)
  github.downloads = github.downloads + 1
  write(command[#command - 1], github.content)
  callback({ code = 0, stdout = '', stderr = '' })
end

local function settle(condition)
  assert(vim.wait(10000, condition, 10), 'timed out; messages: ' .. vim.inspect(messages))
end
local function last(text) return function() return (messages[#messages] or ''):find(text, 1, true) ~= nil end end
local function versions()
  local names = {}
  for name in vim.fs.dir(temp .. '/data/shaderlab.nvim') do names[#names + 1] = name end
  table.sort(names)
  return names
end

for _, name in ipairs({ 'Assets', 'Packages' }) do vim.fn.mkdir(temp .. '/unity/' .. name, 'p') end
write(temp .. '/unity/ProjectSettings/ProjectVersion.txt', 'm_EditorVersion: 2022.3.1f1\n')
write(temp .. '/unity/Assets/a.shader', 'Shader "A" {}\n')
write(temp .. '/unity/Assets/b.hlsli', 'float x;\n')
write(temp .. '/unity/Assets/empty.shader', '')
write(temp .. '/unity/Assets/d.compute', '#pragma kernel CSMain\n')
write(temp .. '/other/c.hlsl', 'float x;\n')
write(temp .. '/other/godot.shader', 'shader_type spatial;\nvoid fragment() {}\n')
write(temp .. '/other/other.compute', '// non-unity compute shader\n')
write(temp .. '/other/standalone.shader', '\239\187\191// standalone header\nShader "Custom/Standalone" {}\n')

-- Without configuration, setup runs by itself.
settle(function() return shaderlab.configured end)

-- Non-Unity HLSL, .shader (without a ShaderLab header) and .compute neither claim filetype nor start/download anything.
vim.cmd.edit(temp .. '/other/c.hlsl')
eq(vim.bo.filetype, 'hlsl')
vim.cmd.edit(temp .. '/other/godot.shader')
assert(vim.bo.filetype ~= 'shaderlab', 'non-Unity .shader should not be detected as shaderlab')
vim.cmd.edit(temp .. '/other/other.compute')
assert(vim.bo.filetype ~= 'hlsl', 'non-Unity .compute should not be detected as hlsl')
eq({ github.checks, #started }, { 0, 0 })

-- A corrupted download is rejected, removed, and not retried for every file.
publish('1.9.0', true)
vim.cmd.edit(temp .. '/unity/Assets/a.shader')
settle(last('checksum mismatch'))
eq(server.installed(), nil)
eq(vim.fn.readdir(temp .. '/data/shaderlab.nvim/1.9.0'), {})
vim.cmd.edit(temp .. '/unity/Assets/b.hlsli')
eq(vim.bo.filetype, 'hlsl')
eq({ github.checks, #started }, { 1, 0 })

-- A verified download starts the server for every open Unity file.
publish('1.9.0')
vim.cmd('ShaderLabUpdate')
settle(function() return #started == 2 end)
local version, old = server.installed()
eq(version, '1.9.0')
eq(started[1], { cmd = { old }, root = temp .. '/unity' })
eq({ server.find() }, { old, 'shaderlab.nvim' })
eq(read(old), github.content)

-- An up-to-date server is neither downloaded again nor restarted.
local client = { stopped = false }
function client:stop() vim.defer_fn(function() self.stopped = true end, 100) end
function client:is_stopped() return self.stopped end
clients = { client }
local start = vim.lsp.start
vim.lsp.start = function() end
github.downloads = 0
vim.cmd('ShaderLabUpdate')
settle(last('1.9.0 is up to date'))
eq({ github.downloads, client.stopped }, { 0, false })
vim.lsp.start = start

-- A newer release (compared as a version, not as text) replaces it, after the old server stopped.
publish('1.10.0')
started = {}
vim.cmd('ShaderLabUpdate')
settle(function() return #started == 2 end)
local new
version, new = server.installed()
eq(version, '1.10.0')
eq(started[1].cmd, { new })
settle(function() return #versions() == 1 end)
eq(versions(), { '1.10.0' })
clients = {}

-- A damaged file is repaired, and a failed check keeps the installed server.
write(new, 'damaged')
vim.cmd('ShaderLabUpdate')
settle(last('1.10.0 installed'))
eq(read(new), github.content)
github.offline = true
vim.cmd('ShaderLabUpdate')
settle(last('offline'))
eq(server.installed(), '1.10.0')

-- build.lua: keeps the server when offline, and updates it from a coroutine, as lazy.nvim runs it.
local function build()
  local output = {}
  local thread = coroutine.create(assert(loadfile('build.lua')))
  local ok, message
  settle(function()
    ok, message = coroutine.resume(thread)
    if message then output[#output + 1] = message end
    return coroutine.status(thread) == 'dead'
  end)
  return ok, output[#output]
end
local ok, message = build()
assert(ok and message:find('Keeping the installed', 1, true), message)
github.offline = false
publish('2.0.0')
eq({ build() }, { true, 'shaderlab-ls 2.0.0 installed' })
eq(versions(), { '2.0.0' })
eq({ build() }, { true, 'shaderlab-ls 2.0.0 is up to date' })

-- An older "latest" release does not downgrade.
publish('1.11.0')
eq({ build() }, { true, 'shaderlab-ls 2.0.0 is up to date' })

-- PATH, Mason and `cmd` override the download, in increasing order, and are never updated.
local function command()
  started = {}
  vim.api.nvim_exec_autocmds('FileType', { group = 'ShaderLab', pattern = 'hlsl' })
  eq(#started, 1)
  return started[1].cmd[1]
end
local _, own = server.installed()
eq(command(), own)
github.checks = 0
on_path = '/path/shaderlab-ls'
eq(command(), on_path)
vim.cmd('ShaderLabUpdate')
assert(last('comes from PATH')())
eq({ build() }, { true })
mason = true
assert(command():find('/mason/bin/', 1, true))
vim.cmd('ShaderLabUpdate')
assert(last('comes from Mason')())
started = {}
shaderlab.setup({ cmd = { 'custom' }, settings = { unity = { editorPaths = { '/unity' } } } })
eq(#started, 2)
eq(started[1].cmd, { 'custom' })
eq(started[1].init, { unity = { editorPaths = { '/unity' } } })
vim.cmd('ShaderLabUpdate')
assert(last('comes from setup()')())
eq(github.checks, 0)

-- Without any server, a failed build is reported.
mason, on_path = false, ''
vim.fn.delete(temp .. '/data', 'rf')
github.offline = true
ok, message = build()
assert(not ok and message:find('offline', 1, true), message)

-- Conditional nvim-treesitter integration: inactive when nvim-treesitter is absent.
local treesitter = require('shaderlab.treesitter')
eq(treesitter.available(), false)

-- When nvim-treesitter (main branch) is present, shaderlab is registered (and re-registered on TSUpdate)
-- and missing parsers are auto-installed once on opening a .shader file.
local fake_parsers = {}
local ts_installs, ts_started = {}, {}
local orig_lang_add = vim.treesitter.language.add
local orig_ts_start = vim.treesitter.start
local orig_runtime_file = vim.api.nvim_get_runtime_file
local installed_langs = {}

vim.treesitter.language.add = function(lang)
  if installed_langs[lang] then return true end
  error('no parser for ' .. lang)
end
vim.treesitter.start = function(bufnr, lang)
  ts_started[#ts_started + 1] = { bufnr = bufnr, lang = lang }
end
vim.api.nvim_get_runtime_file = function(pat, all)
  if pat == 'queries/shaderlab/highlights.scm' or pat == 'queries/shaderlab/injections.scm' then
    return installed_langs.shaderlab_queries and { '/fake/' .. pat } or {}
  end
  return orig_runtime_file(pat, all)
end

package.loaded['nvim-treesitter.parsers'] = fake_parsers
package.loaded['nvim-treesitter'] = {
  install = function(langs)
    ts_installs[#ts_installs + 1] = langs
    return {
      await = function(_, cb)
        installed_langs.shaderlab = true
        installed_langs.shaderlab_queries = true
        installed_langs.hlsl = true
        cb()
      end,
    }
  end,
}

shaderlab.setup({ cmd = { 'custom' }, treesitter = true })
eq(treesitter.available(), true)
assert(fake_parsers.shaderlab and fake_parsers.shaderlab.install_info.url == 'https://github.com/ownself/tree-sitter-shaderlab')
eq(fake_parsers.shaderlab.install_info.queries, 'queries')
eq(fake_parsers.shaderlab.requires, { 'hlsl' })
-- setup() attached already-loaded a.shader, triggering auto-install once and starting highlight after install.
eq(ts_installs, { { 'shaderlab', 'hlsl' } })
settle(function() return #ts_started >= 1 end)
eq(ts_started[#ts_started].lang, 'shaderlab')

-- User TSUpdate reloads parsers table; autocmd must re-register shaderlab.
fake_parsers.shaderlab = nil
vim.api.nvim_exec_autocmds('User', { pattern = 'TSUpdate' })
assert(fake_parsers.shaderlab ~= nil, 'TSUpdate did not re-register shaderlab')

-- When treesitter = { auto_install = false }, registers parser but does not auto-install.
installed_langs = {}
ts_installs = {}
fake_parsers.shaderlab = nil
shaderlab.setup({ cmd = { 'custom' }, treesitter = { auto_install = false } })
assert(fake_parsers.shaderlab ~= nil)
eq(#ts_installs, 0)

-- When treesitter = false, neither registers nor installs.
fake_parsers.shaderlab = nil
shaderlab.setup({ cmd = { 'custom' }, treesitter = false })
eq(fake_parsers.shaderlab, nil)
eq(#ts_installs, 0)

-- Upstream parser definition is preserved unless custom parser options are given.
fake_parsers.shaderlab = { install_info = { url = 'https://upstream.example/tree-sitter-shaderlab' } }
shaderlab.setup({ cmd = { 'custom' }, treesitter = { auto_install = false } })
eq(fake_parsers.shaderlab.install_info.url, 'https://upstream.example/tree-sitter-shaderlab')

-- Unity empty .shader, Unity .compute, and standalone Unity .shader (with BOM) are detected,
-- while fresh non-Unity .shader / .compute do not trigger Treesitter or LSP.
write(temp .. '/other/godot2.shader', 'shader_type canvas_item;\n')
write(temp .. '/other/other2.compute', '// another non-unity compute\n')
installed_langs = {}
ts_installs, ts_started, started = {}, {}, {}
shaderlab.setup({ cmd = { 'custom' }, treesitter = true })
settle(function() return #ts_started >= 1 end)
local before_ts, before_lsp = #ts_started, #started
vim.cmd.edit(temp .. '/other/godot2.shader')
assert(vim.bo.filetype ~= 'shaderlab')
vim.cmd.edit(temp .. '/other/other2.compute')
assert(vim.bo.filetype ~= 'hlsl')
eq({ #ts_started, #started }, { before_ts, before_lsp })
vim.cmd.edit(temp .. '/unity/Assets/empty.shader')
eq(vim.bo.filetype, 'shaderlab')
vim.cmd.edit(temp .. '/unity/Assets/d.compute')
eq(vim.bo.filetype, 'hlsl')
vim.cmd.edit(temp .. '/other/standalone.shader')
eq(vim.bo.filetype, 'shaderlab')

-- Restore stubs.
vim.treesitter.language.add = orig_lang_add
vim.treesitter.start = orig_ts_start
vim.api.nvim_get_runtime_file = orig_runtime_file
package.loaded['nvim-treesitter.parsers'] = nil
package.loaded['nvim-treesitter'] = nil

vim.fn.delete(temp, 'rf')
print('shaderlab.nvim tests passed')
