if vim.g.loaded_shaderlab then return end
vim.g.loaded_shaderlab = true

local function is_unity_project(path)
  if not path or path == '' or path:match('^[%a][%w+.-]*://') then return false end
  for dir in vim.fs.parents(vim.fs.normalize(vim.fn.fnamemodify(path, ':p'))) do
    if vim.fn.filereadable(dir .. '/ProjectSettings/ProjectVersion.txt') == 1
      and vim.fn.isdirectory(dir .. '/Assets') == 1
      and vim.fn.isdirectory(dir .. '/Packages') == 1 then
      return true
    end
  end
  return false
end

local function is_shaderlab_buffer(bufnr)
  if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then return false end
  for i, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, 30, false)) do
    if i == 1 then line = line:gsub('^\239\187\191', '') end
    if line:match('^%s*Shader%s+"') then return true end
  end
  return false
end

vim.filetype.add({
  extension = {
    shader = function(path, bufnr)
      if is_unity_project(path) or is_shaderlab_buffer(bufnr) then return 'shaderlab' end
    end,
    compute = function(path)
      if is_unity_project(path) then return 'hlsl' end
    end,
    hlsl = 'hlsl',
    hlsli = 'hlsl',
    cginc = 'hlsl',
    cg = 'hlsl',
  },
})

-- Works without configuration: plugin managers that pass options call setup() before this runs.
vim.schedule(function()
  local shaderlab = require('shaderlab')
  if not shaderlab.configured then shaderlab.setup() end
end)
