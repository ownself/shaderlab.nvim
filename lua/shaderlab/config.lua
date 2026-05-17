---@class ShaderlabCompletionConfig
---@field basic boolean Enable HLSL built-in function/type completions
---@field unity boolean Enable Unity built-in completions
---@field urp boolean Enable URP-specific completions
---@field word boolean Include words from current document in completions

---@class ShaderlabAnalysisConfig
---@field semantic boolean Enable semantic analysis (unused variable detection, type inference)

---@class ShaderlabEngineConfig
---@field unityEditorPath string|nil Path to Unity Editor executable (enables CGIncludes parsing)

---@class ShaderlabSearchConfig
---@field rgPath string|nil Custom path to ripgrep binary
---@field timeoutSeconds integer Search timeout in seconds

---@class ShaderlabIndexConfig
---@field maxFileSizeBytes integer Skip files larger than this (bytes) during indexing
---@field maxParallelism integer Max parallelism during index building

---@class ShaderlabConfig
---@field bin_path string|nil Path to shaderlab-ls binary (nil = auto-detect)
---@field engine_type string "auto" | "unity" | "unreal"
---@field debug boolean Enable debug logging (LSP traces)
---@field completion ShaderlabCompletionConfig
---@field analysis ShaderlabAnalysisConfig
---@field engine ShaderlabEngineConfig
---@field search ShaderlabSearchConfig
---@field index ShaderlabIndexConfig

local M = {}

---@type ShaderlabConfig
M.defaults = {
  bin_path = nil,
  engine_type = "auto",
  debug = false,

  completion = {
    basic = true,
    unity = true,
    urp = true,
    word = false,
  },

  analysis = {
    semantic = true,
  },

  engine = {
    unityEditorPath = nil,
  },

  search = {
    rgPath = nil,
    timeoutSeconds = 30,
  },

  index = {
    maxFileSizeBytes = 512000,
    maxParallelism = 0, -- 0 = use CPU count
  },
}

return M