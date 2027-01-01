-- Zen native messaging bridge for the Wayle Pomodoro timer.
local json = require('cjson.safe')
local uv = require('luv')
local MAX_MESSAGE_BYTES = 1024 * 1024
local STALE_AFTER_SECONDS = 10

local state_home = os.getenv('XDG_STATE_HOME')
if not state_home or state_home == '' then
    state_home = os.getenv('HOME') .. '/.local/state'
end
local state_path = state_home .. '/pomodoro/state'

local function read_state(now)
    -- Only active focus has a five-second heartbeat. If the bar stops,
    -- a stale timer must stop blocking sites even before its scheduled end.
    local fd = uv.fs_open(state_path, uv.constants.O_RDONLY | uv.constants.O_NONBLOCK, 0)
    if not fd then return {} end
    local info = uv.fs_fstat(fd)
    local data
    if info and info.type == 'file' then
        local modified = info.mtime.sec + info.mtime.nsec / 1e9
        if now - modified <= STALE_AFTER_SECONDS then
            data = uv.fs_read(fd, 4096, 0)
        end
    end
    uv.fs_close(fd)

    if not data then return {} end
    if not utf8.len(data) then return { PHASE = 'unknown' } end
    local state = {}
    for line in data:gmatch('[^\r\n]+') do
        local key, value = line:match('^%s*([%w_]+)%s*=%s*(.-)%s*$')
        if key then
            state[key] = value:match('^"(.*)"$') or value:match("^'(.*)'$") or value
        end
    end
    return state
end

-- Keep accepting fractional timestamps, truncating towards zero as before.
local function parse_int(value, fallback)
    local number = tonumber(value)
    if not number then return fallback end
    return math.tointeger(math.modf(number)) or fallback
end

local function focus_status()
    local seconds, micros = uv.gettimeofday()
    local state = read_state(seconds + micros / 1e6)
    local phase = state.PHASE or 'idle'
    local paused = parse_int(state.PAUSED or '0', 1) ~= 0
    local start = parse_int(state.START_TIME, 0)
    local duration = parse_int(state.TOTAL_DURATION, 0)
    local elapsed = seconds - start
    local active = phase == 'focus' and not paused and start > 0
        and duration > 0 and elapsed < duration
    return {
        type = 'focus-status',
        active = active,
        remainingSeconds = active and duration - elapsed or 0,
        phase = phase,
        paused = paused,
    }
end

-- Native messages have a native-endian uint32 length followed by UTF-8 JSON.
-- Read the header separately so oversized or truncated frames end the session.
local function read_request()
    local header = io.read(4)
    if not header or #header ~= 4 then return false end
    local size = string.unpack('=I4', header)
    if size > MAX_MESSAGE_BYTES then return false end
    local body = size == 0 and '' or io.read(size)
    -- A JSON null ends the session. Other complete frames (even malformed
    -- JSON) request a snapshot; the host doesn't need any fields from them.
    return body and #body == size and json.decode(body) ~= json.null
end

io.stdout:setvbuf('no')
while read_request() do
    local reply = json.encode(focus_status())
    if not io.write(string.pack('=s4', reply)) then break end
end
