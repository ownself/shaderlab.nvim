# shaderlab.nvim — Neovim ShaderLab 插件实现计划

> Neovim 专用轻量层，负责将 `shaderlab-ls` 与 Neovim 环境集成  
> 纯 Lua，无外部运行时依赖

---

## 职责边界

```
┌─────────────────────────────────────────────────────────┐
│                   shaderlab-ls                          │
│  独立可执行文件，负责所有 ShaderLab 智能（补全/悬停/...）│
│  通过标准 LSP 协议与编辑器通信，语言/编辑器无关           │
└─────────────────────┬───────────────────────────────────┘
                      ▲ stdio
                      │
┌─────────────────────┴───────────────────────────────────┐
│                   shaderlab.nvim                        │
│  Neovim 专用集成层                                       │
│                                                        │
│  职责:                                                   │
│  ├── 1. 启动 shaderlab-ls 并配置 LSP 连接               │
│  ├── 2. 检测 Unity 项目环境 → 传给 LS                    │
│  ├── 3. 检测 Unreal 项目环境 → 传给 LS                   │
│  ├── 4. 语法高亮 (syntax/shaderlab.vim)                  │
│  ├── 5. 代码片段 (LuaSnip)                               │
│  ├── 6. 状态栏显示 (引擎类型/复杂度评分)                  │
│  └── 7. 用户配置 (setup 函数)                            │
└─────────────────────────────────────────────────────────┘
```

---

## 整体架构

```
shaderlab.nvim/
├── lua/shaderlab/
│   ├── init.lua              ← 插件入口 + setup()
│   ├── config.lua            ← 默认配置
│   ├── lsp.lua               ← LSP 客户端管理
│   ├── project.lua           ← Unity/Unreal 项目检测
│   ├── statusline.lua        ← 状态栏组件
│   └── health.lua            ← :checkhealth shaderlab
│
├── syntax/
│   └── shaderlab.vim          ← Phase 1: Vim 原生语法高亮
│
├── ftdetect/
│   └── shaderlab.vim          ← 文件类型检测
│
├── ftplugin/
│   └── shaderlab.vim          ← 文件类型设置
│
├── after/queries/shadar/      ← Phase 4: tree-sitter queries
│   ├── highlights.scm
│   ├── folds.scm
│   └── indents.scm
│
├── parser/                    ← Phase 4: tree-sitter parser
│   ├── shaderlab.so
│   ├── shaderlab.dylib
│   └── shaderlab.dll
│
├── snippets/
│   └── shaderlab.lua          ← LuaSnip snippets
│
└── docs/
    ├── README.md
    ├── syntax-highlighting.md
    ├── installation.md
    └── implementation-plan.md ← 本文档
```

---

## 实现优先级

| 优先级 | 功能 | 难度 | 依赖 |
|--------|------|------|------|
| **P0** | 语法高亮 | 低 | 无 |
| **P0** | LSP 客户端启动 | 低 | `shaderlab-ls` 二进制 |
| **P0** | Unity 项目检测 | 低 | 无 |
| **P0** | 文件类型注册 | 低 | 无 |
| **P0** | 用户配置入口 | 低 | 无 |
| **P1** | 状态栏显示 | 低 | project.lua |
| **P1** | Unreal 项目检测 | 低 | 无 |
| **P1** | 代码片段 | 低 | LuaSnip |
| **P2** | tree-sitter 集成 | 高 | tree-sitter CLI |

---

## Phase 1: 核心集成 (P0)

### 1.1 文件类型检测 `ftdetect/shaderlab.vim`

```vim
" 注册 ShaderLab 文件类型
au BufNewFile,BufRead *.shader   setfiletype shaderlab
au BufNewFile,BufRead *.cginc    setfiletype shaderlab
au BufNewFile,BufRead *.cg       setfiletype shaderlab
au BufNewFile,BufRead *.compute  setfiletype shaderlab
au BufNewFile,BufRead *.hlsl     setfiletype shaderlab
au BufNewFile,BufRead *.hlsli    setfiletype shaderlab
au BufNewFile,BufRead *.usf      setfiletype shaderlab
au BufNewFile,BufRead *.ush      setfiletype shaderlab
```

### 1.2 语法高亮 `syntax/shaderlab.vim`

**策略**：Vim 原生语法文件，`CGPROGRAM…ENDCG` 区域 `contains=@hlsl` 复用已有 HLSL 高亮。

```
高亮组:
  shaderlabStructure    Shader, Properties, SubShader, Pass
  shaderlabKeyword      FallBack, Tags, Blend, Cull, ZWrite, ...
  shaderlabType         2D, 3D, Cube, Color, Vector, Float, ...
  shaderlabRenderState  Blend, BlendOp, ZTest, Stencil, ...
  shaderlabPreProc      #pragma, #include, #define, #if, ...
  shaderlabSemantic     : POSITION, : SV_POSITION, ...
  shaderlabBlock        CGPROGRAM, HLSLPROGRAM, ENDCG, ENDHLSL
```

详见 [syntax-highlighting.md](./syntax-highlighting.md)

### 1.3 LSP 客户端启动 `lua/shaderlab/lsp.lua`

```lua
local M = {}

function M.start(project_info)
    -- 1. 找到 shaderlab-ls 二进制
    local bin_path = vim.fn.fnamemodify(
        debug.getinfo(1, 'S').source:sub(2), ':h'
    ) .. '/../../bin/shaderlab-ls' .. (vim.fn.has('win32') == 1 and '.exe' or '')

    -- 2. 确定项目根目录
    local root_dir = project_info.root or vim.fn.getcwd()

    -- 3. 启动 LSP
    local client_id = vim.lsp.start({
        name = 'shaderlab',
        cmd = { bin_path, '--stdio' },
        root_dir = root_dir,
        settings = {
            shaderlab = {
                completion = {
                    basic = true,
                    unity = true,
                    urp = true,
                    word = false,
                },
                analysis = {
                    semantic = true,
                    variant = true,
                },
                mobile = {
                    enabled = false,
                },
                engine = {
                    type = project_info.engine or 'auto',
                },
                unity = {
                    editorPath = project_info.unity_editor_path,
                    includePath = project_info.unity_include_path,
                },
                unreal = {
                    shaderPath = project_info.unreal_shader_path,
                },
            },
        },
    })
end

return M
```

### 1.4 Unity 项目检测 `lua/shaderlab/project.lua`

```lua
local M = {}

--- 检测 Unity 项目根目录和编辑器路径
function M.detect_unity()
    -- 1. 向上查找 ProjectSettings/ 或 Assets/ 目录
    local root = vim.fs.root(0, { 'ProjectSettings', 'Assets' })
    if not root then return nil end

    -- 2. 读取 Unity 版本
    local version_file = root .. '/ProjectSettings/ProjectVersion.txt'
    local version = nil
    if vim.uv.fs_stat(version_file) then
        for line in io.lines(version_file) do
            local v = line:match('m_EditorVersion: (.+)')
            if v then version = v; break end
        end
    end

    -- 3. 查找 Unity 编辑器路径 (平台相关)
    local editor_path = M.find_unity_editor(version)
    local include_path = editor_path
        and (editor_path .. '/Data/CGIncludes')
        or nil

    return {
        engine = 'unity',
        root = root,
        unity_version = version,
        unity_editor_path = editor_path,
        unity_include_path = include_path,
    }
end

--- 按平台查找 Unity 编辑器
function M.find_unity_editor(version)
    -- macOS:  /Applications/Unity/Hub/Editor/{version}/Unity.app
    -- Win:    C:\Program Files\Unity\Hub\Editor\{version}\Editor\
    -- Linux:  ~/Unity/Hub/Editor/{version}/

    local paths = {}
    if vim.fn.has('mac') == 1 then
        table.insert(paths, '/Applications/Unity/Hub/Editor/' .. (version or '*'))
    elseif vim.fn.has('win32') == 1 then
        table.insert(paths, 'C:/Program Files/Unity/Hub/Editor/' .. (version or '*') .. '/Editor')
    else
        table.insert(paths, vim.fn.expand('~/Unity/Hub/Editor/' .. (version or '*')))
    end

    for _, p in ipairs(paths) do
        local stat = vim.uv.fs_stat(p)
        if stat then return p end
    end

    -- 回退：用户配置中指定的路径
    return nil
end

--- 检测 Unreal 项目
function M.detect_unreal()
    local root = vim.fs.root(0, { '.uproject' })
    if not root then return nil end

    return {
        engine = 'unreal',
        root = root,
    }
end

return M
```

### 1.5 插件入口 `lua/shaderlab/init.lua`

```lua
local M = {}

local default_config = {
    -- LSP Server 路径 (默认自动查找)
    bin_path = nil,

    -- 引擎强制设置 ("auto" | "unity" | "unreal")
    engine_type = "auto",

    -- 功能开关
    completion = { basic = true, unity = true, urp = true },
    analysis = { semantic = true, variant = true },
    mobile = { enabled = false },
}

function M.setup(opts)
    local config = vim.tbl_deep_extend('force', default_config, opts or {})

    -- 1. 检测项目环境
    local project = nil
    if vim.fn.executable('shaderlab-ls') == 1 or config.bin_path then
        local project_lib = require('shaderlab.project')
        project = project_lib.detect_unity() or project_lib.detect_unreal()
    end

    -- 2. 合并用户配置的项目信息
    project = project or {}
    if config.engine_type ~= 'auto' then
        project.engine = config.engine_type
    end

    -- 3. 启动 LSP
    require('shaderlab.lsp').start(project)

    -- 4. 注册 :checkhealth
    require('shaderlab.health')

    vim.api.nvim_create_user_command('ShaderlabInfo', function()
        vim.print(project)
    end, {})
end

return M
```

### 1.6 用户安装方式 `lazy.nvim`

```lua
-- 用户只需在 lazy.nvim 中添加:
{
    'your-username/shaderlab.nvim',
    dependencies = {
        'L3MON4D3/LuaSnip',  -- 代码片段 (可选)
    },
    config = function()
        require('shaderlab').setup({
            engine_type = 'auto',
        })
    end,
}

-- shaderlab-ls 的安装方式:
-- 方案 A: 手动下载二进制放到 $PATH
-- 方案 B: mason.nvim (如果将来发布到 mason)
-- 方案 C: 插件内置下载脚本 (类似 nvim-treesitter 的 parser 下载)
```

---

## Phase 2: 增强 (P1)

### 2.1 状态栏显示 `lua/shaderlab/statusline.lua`

```lua
-- 显示引擎类型图标 (Unity / Unreal)
-- 可选：显示复杂度评分 (来自 LSP diagnostics)

local M = {}

function M.component()
    local engine = M._engine or '?'

    return string.format(
        ' %%s %s',
        engine == 'unity' and '🎮' or
        engine == 'unreal' and '⚙' or '❓',
        engine
    )
end

return M
```

```lua
-- 用户集成到 lualine / feline:
require('lualine').setup({
    sections = {
        lualine_x = { require('shaderlab.statusline').component },
    }
})
```

### 2.2 Unreal 项目检测

扩展 `project.lua`:
```lua
function M.detect_unreal()
    -- 1. 查找 .uproject 文件
    -- 2. 查找 Engine/Shaders/ 目录
    -- 3. 设置 unreal_shader_path
end
```

### 2.3 代码片段 `snippets/shadar.lua`

```lua
-- 仅列出关键片段名称
local snippets = {
    shader      = "基础 Unity Shader 模板",
    surfshader  = "Surface Shader 模板",
    unlit       = "Unlit Shader 模板",
    compute     = "Compute Shader 模板",
    struct_v2f  = "v2f 结构体",
    struct_appdata = "appdata 结构体",
    pass        = "Pass 块",
    urp_shader  = "URP Shader 模板",
}
```

参考 `vscode-unitylabshader/snippets/unityshader.json` 中的模板。

---

## Phase 3: tree-sitter 集成 (P2)

> 可选增强，不影响核心功能

```
shaderlab.nvim/parser/
  ├── shaderlab.so          # Linux x86_64
  ├── shaderlab.dylib        # macOS (arm64 + x86_64)
  └── shaderlab.dll          # Windows x86_64

after/queries/shaderlab/
  ├── highlights.scm          # 精确语法高亮
  ├── folds.scm               # 语义级代码折叠
  └── indents.scm             # 自动缩进
```

```lua
-- init.lua 中自动注册
local parser_dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':h')
    .. '/../parser/'

vim.treesitter.language.add('shaderlab', {
    path = parser_dir .. 'shaderlab.' .. (
        jit.os == 'Windows' and 'dll' or
        jit.os == 'OSX' and 'dylib' or 'so'
    ),
    filetype = 'shaderlab',
})
```

---

## 配置参考 (完整)

```lua
require('shaderlab').setup({
    -- LSP Server 二进制路径 (默认自动)
    bin_path = nil,  -- '/custom/path/shaderlab-ls'

    -- 引擎强制设置
    engine_type = 'auto',  -- 'auto' | 'unity' | 'unreal'

    -- Unity 手动配置 (覆盖自动检测)
    unity_editor_path = nil,

    -- LSP 功能开关 (传递 settings)
    completion = {
        basic = true,   -- HLSL 基础补全
        unity = true,   -- Unity 内置补全
        urp = true,     -- URP 补全
        word = false,   -- 文档内单词补全
    },
    analysis = {
        semantic = true,
        variant = true,
    },
    mobile = {
        enabled = false,
        target_platform = 'ES3.0',
    },

    -- UI 选项
    statusline = {
        enabled = true,
        show_complexity = true,
    },
    snippets = {
        enabled = true,
    },
})
```

---

## 参考文档

本插件的功能设计基于对 VSCode `unitylabshader` 插件的源码分析：

| 功能 | 分析文档 |
|------|---------|
| 语法高亮规则 | `../vscode-unitylabshader-docs/syntax-highlighting.md` |
| ShaderLab 结构定义 | `../vscode-unitylabshader-docs/architecture-overview.md` |

---

## 关键注意事项

1. **shaderlab-ls 分发**: shaderlab.nvim 本身不包含 shaderlab-ls 二进制。用户需单独安装。提供三种安装方式：mason（如果收录）、手动下载、插件内置下载脚本。

2. **语法高亮独立性**: `syntax/shaderlab.vim` 不依赖 LSP、不依赖 tree-sitter、不依赖任何外部工具。安装即亮。

3. **文件类型**: 使用 `shaderlab` 而不是 `unityshader`（与 VSCode 插件区分，更通用）。

4. **LSP 启动时机**: 仅在检测到支持的文件类型 + shaderlab-ls 可用时启动。

5. **项目检测**: 向上查找项目标识文件（`ProjectSettings/` 或 `.uproject`），最多 10 层。

6. **状态栏**: 与 lualine/feline 等常见状态栏插件兼容，提供独立的 component 函数。