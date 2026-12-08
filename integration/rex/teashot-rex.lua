-- TeaShot for Rex: keeps the Mac awake while a program in a Rex pane reports `working` with OSC 7501.
--
-- `teashot integration install rex` loads this file from init.lua; at each config load it starts itself as
-- `rex do teashot-rex.lua --all`, detached, and a lock keeps one instance. Run by `rex do`, it is the bridge.
-- Arguments to `rex do`: teashot=PATH, blocked=hold|release (default release), linger=SECONDS (default 0), log=PATH.
-- blocked and linger also come from ~/.config/teashot/rex.conf, which `teashot integration config rex` writes;
-- an argument wins over the file.

local lockPath = (os.getenv("HOME") or "") .. "/Library/Caches/teashot-rex.pid"
-- Shared with teashot-integration-rex, which releases these leases when it stops the bridge.
local lingerPath = (os.getenv("HOME") or "") .. "/Library/Caches/teashot-rex.linger"

-- Config load: rex.every exists only in `rex do` scripts.
if rex.every == nil then
  local source = debug.getinfo(1, "S").source:gsub("^@", "")
  local rexDir = (os.getenv("HOME") or "")
    .. "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS"
  rex.exec.start({
    "/bin/sh", "-c",
    'PATH="$PATH:$2"; exec rex do "$1" --all >/dev/null 2>&1',
    "sh", source, rexDir,
  }, { detach = true })
  return
end

local function sh(script, ...)
  return rex.exec({ "/bin/sh", "-c", script, "sh", ... }, { timeout = 10 })
end

local settings = {}
local conf = sh('cat "${XDG_CONFIG_HOME:-$HOME/.config}/teashot/rex.conf" 2>/dev/null')
for key, value in ((conf.ok and conf.stdout) or ""):gmatch("([%w_]+)=([^\n]*)") do settings[key] = value end
for key, value in pairs(rex.args) do settings[key] = value end

local logPath = settings.log
local blockedHolds = settings.blocked == "hold"
local ttl, scanEvery = 120, 30
-- teashot refuses a TTL outside 10 to 43200 seconds.
local linger = math.floor(tonumber(settings.linger) or 0)
if linger > 0 then linger = math.min(math.max(linger, 10), 43200) end
local terminal = "com.superlogical.terminal"

local function log(line)
  if logPath then sh('printf "%s\\n" "$1" >> "$2"', os.date("%H:%M:%S ") .. line, logPath) end
end

-- One bridge at a time: the lock names the `rex do` process ($PPID of the shell) that owns it.
local lock = sh([[
  pid=$(cat "$1" 2>/dev/null)
  if [ -n "$pid" ] && ps -o command= -p "$pid" 2>/dev/null | grep -q teashot-rex; then exit 1; fi
  [ "$(cat "$1" 2>/dev/null)" = "$pid" ] && rm -f "$1"
  # noclobber: of two bridges started together, only the first creates the lock.
  set -C
  echo "$PPID" > "$1" 2>/dev/null || exit 1
]], lockPath)
if not lock.ok then rex.stop(0) end

local here = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("[^/]*$", "")
local found = sh([[
  for p in "$1" "$2teashot" "$(command -v teashot)" /opt/homebrew/bin/teashot /usr/local/bin/teashot \
    /Applications/TeaShot.app/Contents/Resources/teashot; do
    [ -n "$p" ] && [ -x "$p" ] && { printf %s "$p"; exit 0; }
  done
  exit 1
]], settings.teashot or "", here)
if not found.ok then
  log("teashot not found")
  rex.stop(1)
end
local teashot = found.stdout

-- states[block][record id] = state; apps[block] = the last app a record of the block named.
-- lingering[block] = { id, ends }: a lease left to end by itself, still released if the pane blocks or closes.
local states, apps, held, lingering = {}, {}, {}, {}

-- Leases a stopped bridge left lingering: adopted, so a pane that closes or blocks still releases them.
local saved = sh('cat "$1" 2>/dev/null', lingerPath)
for line in ((saved.ok and saved.stdout) or ""):gmatch("[^\n]+") do
  local block, id, ends = line:match("^lease (%S+) (%S+) (%d+)$")
  if block and tonumber(ends) > os.time() then lingering[block] = { id = id, ends = tonumber(ends) } end
end

local function saveLingering()
  local lines = { "teashot " .. teashot }
  for block, kept in pairs(lingering) do lines[#lines + 1] = ("lease %s %s %d"):format(block, kept.id, kept.ends) end
  sh('printf "%s\\n" "$1" > "$2.tmp" && mv "$2.tmp" "$2"', table.concat(lines, "\n"), lingerPath)
end

local function leaseID(block)
  local name = (apps[block] or "rex"):lower():gsub("[^a-z0-9._-]", "")
  if name == "" then name = "rex" end
  local uuid = tostring(block):gsub("^block:", ""):lower():gsub("[^a-z0-9]", "")
  return name:sub(1, 40) .. "-" .. uuid:sub(1, 12)
end

local function awake(state)
  return state == "working" or (blockedHolds and state == "blocked")
end

local function call(...)
  local argv = { teashot, ... }
  log(table.concat(argv, " "))
  rex.exec(argv, { timeout = 10 })
end

local function record(block, id, rec)
  states[block] = states[block] or {}
  states[block][id or ""] = rec.state
  local app = rec.effective_app or rec.app
  if app and app ~= "" then apps[block] = app end
end

-- Holds or releases the lease of one block; `renew` sends the hold again.
-- With linger, a block that stops working keeps its lease `linger` seconds, unless it is blocked, closed,
-- or its program exited (no record left).
local function update(block, renew)
  local wanted, blocked
  local present = next(states[block] or {}) ~= nil
  for _, state in pairs(states[block] or {}) do
    if awake(state) then wanted = leaseID(block) end
    if state == "blocked" then blocked = true end
  end
  local current = held[block]
  if current and current ~= wanted then
    if linger > 0 and not wanted and not blocked and present then
      call("hold", current, tostring(linger))
      lingering[block] = { id = current, ends = os.time() + linger }
      saveLingering()
    else
      call("release", current)
    end
    held[block] = nil
  end
  local kept = lingering[block]
  if kept and (wanted or blocked or not present or os.time() >= kept.ends) then
    if kept.id ~= wanted and os.time() < kept.ends then call("release", kept.id) end
    lingering[block] = nil
    saveLingering()
  end
  if wanted and (renew or not held[block]) then
    call("hold", wanted, tostring(ttl))
    held[block] = wanted
  end
end

-- Rebuilds every state from the panes that exist now: covers missed events and closed panes.
local function scan()
  local seen, complete = {}, true
  local listed, list = pcall(rex.call, "session.list")
  if not listed then return end
  for _, session in ipairs(list.sessions or {}) do
    local ok, view = pcall(rex.call, "session.attach", { session_id = session.session_id })
    if not ok then complete = false end
    view = ok and (view.view or view) or {}
    for _, window in ipairs(view.windows or {}) do
      for _, layer in ipairs(window.layers or {}) do
        for _, b in ipairs(layer.blocks or {}) do
          if b.creator_name == terminal then
            local got, status = pcall(rex.call, terminal .. ".program_status",
              { session_id = session.session_id, block_id = b.block_id })
            if got then
              states[b.block_id] = {}
              for _, rec in ipairs(status.records or {}) do record(b.block_id, rec.id, rec) end
            end
            seen[b.block_id] = true
          end
        end
      end
    end
  end
  -- A failed call is not a closed pane: releasing then would let an idle Mac sleep under a working agent.
  for block in pairs(states) do
    if complete and not seen[block] then states[block], apps[block] = nil, nil end
  end
  for block in pairs(held) do
    if not states[block] then update(block, false) end
  end
  for block in pairs(lingering) do
    if not states[block] then update(block, false) end
  end
  for block in pairs(states) do update(block, true) end
end

rex.on("terminal.program_status_changed", function(ctx, ev)
  local block = ev.block_id or ctx.block_id
  if not block then return end
  record(block, ev.id, ev.record or {})
  update(block, false)
end)

rex.on("terminal.program_status_removed", function(ctx, ev)
  local block = ev.block_id or ctx.block_id
  if not block then return end
  for _, id in ipairs(ev.ids or {}) do
    if states[block] then states[block][id] = nil end
  end
  update(block, false)
end)

rex.every(scanEvery, scan)
scan()
log("started, teashot: " .. teashot)
