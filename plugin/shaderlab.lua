-- plugin/shaderlab.lua
-- Auto-loaded when Neovim starts (if plugin manager sources plugin/).
-- This is optional — lazy.nvim users call setup() directly.
--
-- It sets up filetype detection unconditionally (safe: only registers extensions),
-- and defers LSP startup until a shaderlab file is opened or setup() is called.

-- Only auto-setup if the user hasn't called setup() yet.
-- Lazy.nvim users call setup() in their config function, which runs
-- before this vim.schedule callback fires.
if vim.g.shaderlab_auto_setup ~= false then
  vim.schedule(function()
    local ok, shaderlab = pcall(require, "shaderlab")
    if ok and not shaderlab._initialized then
      shaderlab.setup()
    end
  end)
end