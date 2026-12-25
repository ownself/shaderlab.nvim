local M = {}

function M.check()
  local health = vim.health
  local server = require('shaderlab.server')
  health.start('shaderlab.nvim')
  if vim.fn.has('nvim-0.11') == 1 then health.ok('Neovim 0.11 or later') else health.error('Neovim 0.11 or later is required') end

  local cmd, source = require('shaderlab').command()
  if cmd then
    local text = table.concat(cmd, ' ')
    local ok, result = pcall(function() return vim.system(vim.list_extend(vim.deepcopy(cmd), { '--version' }), { text = true }):wait(10000) end)
    if ok and result.code == 0 then
      health.ok(('%s from %s: %s'):format(vim.trim(result.stdout), source, text))
    else
      health.error('server does not run: ' .. text)
    end
  elseif server.asset() then
    health.warn('no server installed', { 'Open a shader file in a Unity project, or run :ShaderLabUpdate' })
  else
    health.error('no prebuilt server for this platform', { 'Build shaderlab-ls and set `cmd` in setup()' })
  end
  if not cmd and vim.fn.executable('curl') == 0 then health.error('curl is required to download the server') end

  for _, client in ipairs(vim.lsp.get_clients({ name = 'shaderlab_ls' })) do
    health.info(('running for %s: %s'):format(client.config.root_dir, table.concat(client.config.cmd, ' ')))
  end

  require('shaderlab.treesitter').check_health()
end

return M
