local M = {}

---:checkhealth shaderlab integration
function M.check()
  vim.health.start("shaderlab.nvim")

  -- Check shaderlab-ls binary
  local bin_name = "shaderlab-ls" .. (vim.fn.has("win32") == 1 and ".exe" or "")
  local in_path = vim.fn.executable(bin_name) == 1

  if in_path then
    vim.health.ok(string.format("shaderlab-ls found in PATH: %s", vim.fn.exepath(bin_name)))
  else
    vim.health.warn(
      "shaderlab-ls not found in PATH. "
        .. "Set config.bin_path or place the binary in plugin/bin/ directory."
    )
  end

  -- Check Neovim version
  if vim.fn.has("nvim-0.10") == 1 then
    vim.health.ok("Neovim >= 0.10")
  else
    vim.health.error("shaderlab.nvim requires Neovim 0.10+ (uses vim.lsp.start)")
  end

  -- Check ftdetect
  local ftdetect = vim.fn.glob(vim.fn.stdpath("config") .. "/**/ftdetect/shaderlab.*")
  if ftdetect and #ftdetect > 0 then
    vim.health.ok("Filetype detection (ftdetect) found")
  else
    vim.health.info("Filetype detection not installed separately (handled by plugin)")
  end

  -- Check project detection
  local cwd = vim.fn.getcwd()
  local project = require("shaderlab.project").detect(cwd)
  if project then
    vim.health.ok(
      string.format(
        "Project detected: %s (root: %s, version: %s)",
        project.engine,
        project.root or "?",
        project.unity_version or "N/A"
      )
    )
  else
    vim.health.info("No Unity/Unreal project detected in current directory. This is normal outside of projects.")
  end

  vim.health.info("To start manually: :lua require('shaderlab.lsp').start(config, project)")
end

return M