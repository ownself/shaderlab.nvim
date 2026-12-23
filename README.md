# shaderlab.nvim

Unity ShaderLab and HLSL support for Neovim, powered by [shaderlab-ls](https://github.com/ownself/shaderlab-ls):
diagnostics, completion, hover, signature help, go to definition, references, rename, symbols and semantic highlighting.

## Installation

Requires Neovim 0.11 or later and `curl`.

[lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{ 'ownself/shaderlab.nvim', opts = {} }
```

`vim.pack` (Neovim 0.12 or later):

```lua
vim.pack.add({ 'https://github.com/ownself/shaderlab.nvim' })
```

That is all. The first time you open a shader in a Unity project, the plugin downloads the matching server
(about 8 MB) from GitHub Releases and verifies its SHA-256 checksum. The Unity editor is found through the running
editor, Unity Hub and the usual install locations.

Prebuilt servers: Windows x64, Linux x64, macOS arm64 and x64.

## Commands

| Command | Purpose |
|---|---|
| `:ShaderLabInfo` | Show the detected Unity project and editor |
| `:ShaderLabInstall` | Download the server, or retry after a failure |
| `:ShaderLabPlatform {api}` | Assume `d3d11`, `vulkan`, `gles3` or `symbolic` when analyzing `#if` branches |
| `:ShaderLabVariant {variant}` | Set the analysis variant: `editor`, `symbolic` or a JSON object |
| `:ShaderLabReferencesStatus` | Explain reference coverage at the cursor |
| `:checkhealth shaderlab` | Check the installation |

## Options

Every option is optional.

```lua
opts = {
  -- Use this server instead of looking for one.
  cmd = { '/path/to/shaderlab-ls' },
  -- Set to false to only download with :ShaderLabInstall.
  auto_install = true,
  -- Server settings.
  settings = {
    unity = {
      -- Only needed when :ShaderLabInfo does not find your editor.
      editorPaths = { 'D:/CustomUnity/Editor/Unity.exe' },
      analysisProfile = 'd3d11',
    },
  },
}
```

Without `cmd`, the server is taken from Mason, then `PATH`, then the plugin's own download.

HLSL files outside a Unity project are left alone, so the plugin does not interfere with other HLSL work.

## Development

```sh
nvim --clean --headless -l tests/run.lua
```

When updating the server, change the version and all checksums in `lua/shaderlab/release.lua`.

## License

[MIT](LICENSE)
