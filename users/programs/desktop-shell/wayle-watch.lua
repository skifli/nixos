-- Wayle redraws on every line. Emit an initial value (blank hides the button),
-- then only changes, even when the underlying service sends duplicate events.
io.stdout:setvbuf('line')
local previous
local function emit(label)
    if label ~= previous then
        print(label)
        previous = label
    end
end

local function screencasts()
    local json = require('cjson')
    local sock = assert(require('socket.unix').stream())
    assert(sock:connect(os.getenv('NIRI_SOCKET')))
    assert(sock:send('"EventStream"\n'))
    assert(sock:shutdown('send'))

    -- Niri sends a snapshot followed by per-stream changes. A single sharing
    -- session can contain several streams; hide CAST only after the last one.
    local streams = {}
    while true do
        local line = assert(sock:receive('*l'))
        -- Skip the much more frequent window/workspace events before decoding.
        if line:match('^{"Cast') then
            local event = json.decode(line)
            if event.CastsChanged then
                streams = {}
                for _, cast in ipairs(event.CastsChanged.casts) do
                    streams[cast.stream_id] = true
                end
            elseif event.CastStartedOrChanged then
                streams[event.CastStartedOrChanged.cast.stream_id] = true
            elseif event.CastStopped then
                streams[event.CastStopped.stream_id] = nil
            end
            emit(next(streams) and 'CAST' or '')
        end
    end
end

local function recorder()
    local lgi = require('lgi')
    local Gio, GLib = lgi.Gio, lgi.GLib
    local ffi = require('ffi')
    ffi.cdef[[
        int kill(int pid, int sig);
        int pidfd_open(int pid, unsigned int flags);
    ]]

    -- record.sh creates/deletes the file. A cancelled portal prompt or a
    -- crash can leave it behind, so also watch the process itself for exit.
    local path = '/tmp/gpu-screen-recorder.pid'
    local monitor = assert(Gio.File.new_for_path(path):monitor_file('NONE'))
    local fd, source
    local function refresh()
        if source then
            GLib.Source.remove(source)
            GLib.close(fd)
            source = nil
        end
        local contents = GLib.file_test(path, 'IS_REGULAR') and GLib.file_get_contents(path)
        local pid = contents and tonumber(contents)
        if pid and pid > 0 and ffi.C.kill(pid, 0) == 0 then
            fd = ffi.C.pidfd_open(pid, 0)
            if fd >= 0 then
                source = lgi.GLibUnix.fd_add_full(GLib.PRIORITY_DEFAULT, fd, 'IN', function()
                    GLib.close(fd)
                    source = nil
                    emit('')
                    return false
                end)
            end
        end
        emit(source and 'REC' or '')
    end
    monitor.on_changed = refresh
    refresh()
    GLib.MainLoop():run()
end

local function systemd(bus, unit)
    local lgi = require('lgi')
    local Gio, GLib = lgi.Gio, lgi.GLib
    local conn = assert(Gio.bus_get_sync(bus))
    local service = 'org.freedesktop.systemd1'
    local root = '/org/freedesktop/systemd1'
    local manager = service .. '.Manager'
    local function call(method, params)
        return assert(conn:call_sync(service, root, manager, method, params, nil, 'NONE', 5000))
    end

    -- systemd only emits changes while a subscriber is connected. Subscribe
    -- before taking the snapshot and resolve inactive as well as running units.
    call('Subscribe')
    local path, interface = root, manager
    if unit then
        path = call('LoadUnit', GLib.Variant('(s)', {unit}))[1]
        interface = service .. '.Unit'
    end
    local proxy = assert(Gio.DBusProxy.new_sync(conn, 'GET_INVALIDATED_PROPERTIES', nil,
                                                service, path, interface))
    local function refresh()
        if unit then
            local state = proxy:get_cached_property('ActiveState').value
            local active = state == 'active' or state == 'reloading' or state == 'refreshing'
            emit(active and '{"state":"On"}' or '{"state":"Off"}')
        else
            local count = proxy:get_cached_property('NFailedUnits').value
            emit(count > 0 and ' Service Failed' or '')
        end
    end
    proxy.on_g_properties_changed = refresh
    refresh()
    GLib.MainLoop():run()
end

if arg[1] == 'screencast' then
    screencasts()
elseif arg[1] == 'recorder' then
    recorder()
elseif arg[1] == 'failed' then
    systemd('SESSION')
elseif arg[1] == 'user' or arg[1] == 'system' then
    systemd(arg[1] == 'user' and 'SESSION' or 'SYSTEM', assert(arg[2]))
else
    error('Expected screencast, recorder, failed, user UNIT or system UNIT')
end
