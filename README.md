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

That is all. The latest server (about 8 MB) is downloaded from GitHub Releases and its SHA-256 checksum is verified.
lazy.nvim does this while installing the plugin; otherwise it happens the first time you open a shader in a Unity
project. The Unity editor is found through the running editor, Unity Hub and the usual install locations.

Prebuilt servers: Windows x64, Linux x64, macOS arm64 and x64.

## Commands

| Command | Purpose |
|---|---|
| `:ShaderLabInfo` | Show the detected Unity project and editor |
| `:ShaderLabUpdate` | Install the latest server, or repair a damaged download, and restart it |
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
  -- Set to false to not download when a shader is opened.
  auto_install = true,
  -- Optional nvim-treesitter integration (active only when nvim-treesitter is installed).
  -- Registers tree-sitter-shaderlab (with HLSL injection) and auto-installs missing parsers
  -- when a .shader file is opened. Set to false to disable, or pass a table:
  -- { auto_install = true, highlight = true, parser = { ... } }.
  treesitter = true,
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

## Treesitter (optional)

If [nvim-treesitter](https://github.com/nvim-treesitter/nvim-treesitter) is installed, `shaderlab.nvim` automatically
registers [tree-sitter-shaderlab](https://github.com/ownself/tree-sitter-shaderlab) (which injects `hlsl` into
`HLSLPROGRAM`/`CGPROGRAM` blocks), installs the `shaderlab` and `hlsl` parsers on first `.shader` open if missing, and
starts Treesitter highlighting underneath LSP semantic tokens. If `nvim-treesitter` is not installed, this integration
is skipped silently.

## Updating

The server is released independently of this plugin. Run `:ShaderLabUpdate` to get the latest version; with lazy.nvim,
updating the plugin also updates the server. Older downloads are removed afterwards. A server from `cmd`, Mason or
`PATH` is never touched.

To never download anything with lazy.nvim, set `build = false` in the plugin spec and `auto_install = false` in `opts`.

Non-Unity `.shader` files (without a `Shader "..."` header), `.compute` files, and `.hlsl` files outside a Unity
project are left alone, so the plugin does not interfere with other engines or HLSL work.

## Development

```sh
nvim --clean --headless -l tests/run.lua
```

## License

[MIT](LICENSE)
