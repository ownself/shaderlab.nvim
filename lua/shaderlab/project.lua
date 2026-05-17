---@class ShaderlabProjectInfo
---@field engine string "unity" | "unreal" | "auto"
---@field root string|nil Project root directory (absolute path)
---@field unity_version string|nil Unity Editor version
---@field unity_editor_path string|nil Path to Unity Editor
---@field unity_include_path string|nil Path to Unity CGIncludes

local M = {}

-- Maximum directory depth when searching for project markers
local MAX_SEARCH_DEPTH = 10

---Detect the project environment starting from the given path.
---@param start_path string|nil Path to start searching from (nil = current buffer's directory)
---@return ShaderlabProjectInfo|nil
function M.detect(start_path)
  start_path = start_path or vim.fn.getcwd()

  -- Try Unity first (more common for shader work)
  local unity_info = M.detect_unity(start_path)
  if unity_info then
    return unity_info
  end

  -- Try Unreal
  local unreal_info = M.detect_unreal(start_path)
  if unreal_info then
    return unreal_info
  end

  return nil
end

---Detect Unity project by finding ProjectSettings/ or Assets/ directory.
---@param start_path string
---@return ShaderlabProjectInfo|nil
function M.detect_unity(start_path)
  local root = vim.fs.root(start_path, { "ProjectSettings", "Assets" })

  if not root then
    return nil
  end

  -- Read Unity version from ProjectSettings/ProjectVersion.txt
  local version = M.read_unity_version(root)
  local editor_path = M.find_unity_editor(version)
  local include_path = nil

  if editor_path then
    include_path = vim.fs.joinpath(editor_path, "Data", "CGIncludes")
  end

  return {
    engine = "unity",
    root = root,
    unity_version = version,
    unity_editor_path = editor_path,
    unity_include_path = include_path,
  }
end

---Detect Unreal Engine project by finding .uproject file.
---@param start_path string
---@return ShaderlabProjectInfo|nil
function M.detect_unreal(start_path)
  -- vim.fs.root searches for files, so we use vim.fs.dir instead
  local function find_uproject(dir, depth)
    if depth > MAX_SEARCH_DEPTH then
      return nil
    end

    local handle = vim.uv.fs_scandir(dir)
    if not handle then
      return nil
    end

    while true do
      local name, typ = vim.uv.fs_scandir_next(handle)
      if not name then
        break
      end
      if typ == "file" and name:match("%.uproject$") then
        return dir
      end
    end

    local parent = vim.fn.fnamemodify(dir, ":h")
    if parent == dir then
      return nil
    end
    return find_uproject(parent, depth + 1)
  end

  local root = find_uproject(start_path, 0)
  if not root then
    return nil
  end

  return {
    engine = "unreal",
    root = root,
  }
end

---Read Unity Editor version from ProjectVersion.txt.
---@param project_root string
---@return string|nil
function M.read_unity_version(project_root)
  local version_file = vim.fs.joinpath(project_root, "ProjectSettings", "ProjectVersion.txt")
  local stat = vim.uv.fs_stat(version_file)
  if not stat then
    return nil
  end

  local fd = vim.uv.fs_open(version_file, "r", 438) -- 0666
  if not fd then
    return nil
  end

  local data = vim.uv.fs_read(fd, stat.size, 0)
  vim.uv.fs_close(fd)

  if not data then
    return nil
  end

  for line in data:gmatch("[^\r\n]+") do
    local v = line:match("m_EditorVersion: (.+)")
    if v then
      return v
    end
  end

  return nil
end

---Find Unity Editor installation path for the given version.
---@param version string|nil Unity version (e.g., "2022.3.0f1")
---@return string|nil
function M.find_unity_editor(version)
  local candidate_paths = M.unity_editor_candidates(version)

  for _, p in ipairs(candidate_paths) do
    local stat = vim.uv.fs_stat(p)
    if stat and stat.type == "directory" then
      return p
    end
  end

  return nil
end

---Get platform-specific candidate paths for Unity Editor.
---@param version string|nil
---@return string[]
function M.unity_editor_candidates(version)
  local base = version or "*"

  if vim.fn.has("win32") == 1 then
    return {
      "C:/Program Files/Unity/Hub/Editor/" .. base .. "/Editor",
      "C:/Program Files/Unity/" .. base .. "/Editor",
      "D:/Program Files/Unity/Hub/Editor/" .. base .. "/Editor",
    }
  elseif vim.fn.has("mac") == 1 then
    return {
      "/Applications/Unity/Hub/Editor/" .. base .. "/Unity.app",
      "/Applications/Unity/Hub/Editor/" .. base,
    }
  else
    -- Linux
    return {
      vim.fn.expand("~/Unity/Hub/Editor/" .. base),
      "/opt/Unity/Hub/Editor/" .. base,
    }
  end
end

---Get the LSP root directory for the project.
---For Unity projects, this is the project root (containing Assets/).
---For Unreal projects, this is the project root (containing .uproject).
---Otherwise, falls back to the current working directory.
---@param project ShaderlabProjectInfo|nil
---@return string
function M.get_root_dir(project)
  if project and project.root then
    return project.root
  end
  return vim.fn.getcwd()
end

---Find the shaderlab-ls binary path.
---Checks: (1) user config, (2) plugin's bundled bin/ directory, (3) PATH.
---@param config ShaderlabConfig
---@return string|nil
function M.find_binary(config)
  -- 1. User-specified path
  if config.bin_path and vim.uv.fs_stat(config.bin_path) then
    return config.bin_path
  end

  -- 2. Check plugin's bundled binary (relative to this script)
  local plugin_root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
  local bin_name = "shaderlab-ls" .. (vim.fn.has("win32") == 1 and ".exe" or "")
  local bundled = vim.fs.joinpath(plugin_root, "bin", bin_name)
  if vim.uv.fs_stat(bundled) then
    return bundled
  end

  -- 3. Check PATH
  if vim.fn.executable(bin_name) == 1 then
    return bin_name
  end

  return nil
end

return M