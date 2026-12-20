local M = {}

local rovo_names = { rovo = true, rovodev = true, atlassian_cli_rovodev = true }

-- A single match receives text without a picker. Check both the foreground
-- command (truncated by tmux on macOS) and argv. Rex doesn't expose arguments.
local function rovo_pane(row, procs)
  if not row.tmux_id or not (rovo_names[row.command] or row.command == "atlassian_cli_r") then
    return false
  end
  local found = false
  for _, proc in ipairs(procs) do
    local exe, args = vim.trim(proc[1]):match("^(%S+)%s*(.*)$")
    if exe and rovo_names[exe:match("[^/]+$")] then
      if args ~= "" and args ~= "run" then
        local restore = args:gsub("^run%s+", "")
        if restore ~= "--restore" and not restore:match("^%-%-restore%s+[%x%-]+$") then
          return false
        end
      end
      found = true
    end
  end
  return found
end

---@class sendit.ProcessID
---@field patterns? string[] Lua patterns matched against a process's argv, name and paths
---@field exclude? string[] Lua patterns; if any matches the same process then it is rejected
---@field match? fun(row: table, procs: string[][]): boolean Override pattern matching for a target

---@type table<string, sendit.ProcessID>
local registry = {
  claude = { patterns = { "claude" } },
  codex = { patterns = { "codex" } },
  opencode = { patterns = { "opencode" } },
  gemini = { patterns = { "gemini" } },
  copilot = { patterns = { "copilot" }, exclude = { "language%-server" } },
  pi = { patterns = { "[/%s]pi$", "[/%s]pi%s", "pi " } },
  rovo = { match = rovo_pane },
}

---returns true if cmd matches any of the patterns
---@param cmd string
---@params patterns string[]
---@return boolean
local function any_match(cmd, patterns)
  for _, p in ipairs(patterns or {}) do
    if cmd:match(p) then
      return true
    end
  end
  return false
end

---@param strings string[] metadata of one process
---@param name string
---@param ident sendit.ProcessID
---@return boolean
local function ident_matches(strings, name, ident)
  local hit = false
  for _, str in ipairs(strings) do
    if any_match(str, ident.exclude) then
      return false
    end
    hit = hit or str:match("[^/]*$") == name or any_match(str, ident.patterns)
  end
  return hit
end

---Name of the first registry entry in `names` that matches one of `procs`
---@param row table
---@param procs string[][] metadata strings of each process, such as argv, name and paths
---@param names string[]
---@return string?
local function identify(row, procs, names)
  return vim.iter(names):find(function(name)
    local ident = registry[name]
    if ident.match then
      return ident.match(row, procs)
    end
    return vim.iter(procs):any(function(strings)
      return ident_matches(strings, name, ident)
    end)
  end)
end

---Targets of the active backend that run a process matching one of `names`
---in the built-in registry. Excludes the editor's own pane or block.
---@param names string[]
---@return table[]
function M.filter(names)
  names = vim.tbl_filter(function(name)
    if registry[name] then
      return true
    end
    vim.notify("sendit: unknown process name '" .. tostring(name) .. "'", vim.log.levels.WARN)
    return false
  end, names)
  if #names == 0 then
    return {}
  end

  local targets = require("sendit.targets")
  local backend, err = targets.resolve()
  local rows
  if backend then
    rows, err = backend.list(targets.scope())
  end
  if not rows then
    error(err, 0)
  end

  local procs = backend.process_strings(rows)
  return vim.tbl_filter(function(row)
    row.agent = identify(row, procs[row], names)
    return row.agent ~= nil
  end, rows)
end

return M
