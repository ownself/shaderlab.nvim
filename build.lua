-- Run by lazy.nvim after installing or updating the plugin: installs the latest language server.
-- An update runs while the previous plugin version may be loaded, so load the new file directly.
local directory = vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2))
local server = dofile(vim.fs.joinpath(directory, 'lua', 'shaderlab', 'server.lua'))

local _, source = server.find()
if source and source ~= 'shaderlab.nvim' then return end -- Provided by Mason or PATH.

local asynchronous = coroutine.running() ~= nil
local function report(message)
  if asynchronous then coroutine.yield(message) else print(message) end
end

report('Checking for the latest shaderlab-ls...')
local finished, result, err
server.update(function(...)
  result, err = ...
  finished = true
end)
while not finished do
  if asynchronous then coroutine.yield() else vim.wait(50, function() return finished end) end
end

if result then
  server.prune()
  report(('shaderlab-ls %s %s'):format(result.version, result.changed and 'installed' or 'is up to date'))
elseif server.installed() then
  report('Keeping the installed shaderlab-ls: ' .. err)
else
  error(err .. '\nThe download is retried when a shader is opened.', 0)
end
