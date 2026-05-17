-- ftdetect/shaderlab.lua
-- Register ShaderLab-related file extensions as "shaderlab" filetype.
-- Compatible with Neovim 0.5+.

local group = vim.api.nvim_create_augroup("ShaderlabFtdetect", { clear = true })

-- Primary: traditional autocmds (works on all Neovim versions >= 0.5)
vim.api.nvim_create_autocmd({ "BufNewFile", "BufRead" }, {
  group = group,
  pattern = {
    "*.shader",
    "*.cginc",
    "*.cg",
    "*.hlsl",
    "*.hlsli",
    "*.compute",
    "*.usf",
    "*.ush",
  },
  callback = function()
    vim.bo.filetype = "shaderlab"
  end,
})

-- Secondary: modern vim.filetype.add() for Neovim >= 0.10 (noop on older)
pcall(function()
  vim.filetype.add({
    extension = {
      shader = "shaderlab",
      cginc = "shaderlab",
      cg = "shaderlab",
      hlsl = "shaderlab",
      hlsli = "shaderlab",
      compute = "shaderlab",
      usf = "shaderlab",
      ush = "shaderlab",
    },
  })
end)