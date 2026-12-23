if vim.g.loaded_shaderlab then return end
vim.g.loaded_shaderlab = true

vim.filetype.add({
  extension = { shader = 'shaderlab', hlsl = 'hlsl', hlsli = 'hlsl', cginc = 'hlsl', cg = 'hlsl', compute = 'hlsl' },
})

-- Works without configuration: plugin managers that pass options call setup() before this runs.
vim.schedule(function()
  local shaderlab = require('shaderlab')
  if not shaderlab.configured then shaderlab.setup() end
end)
