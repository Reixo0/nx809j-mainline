-- Route the Alarms role loopback stream according to nx809j-audio metadata:
--   alarm.output = "both"    (default) play on default output AND phone speaker
--   alarm.output = "speaker" play on phone speaker only
--   alarm.output = "output"  follow default output only (WirePlumber default)

lutils = require ("linking-utils")
log = Log.open_topic ("s-linking")

ALARM_NODE = "output.loopback.sink.role.alarm"
SPEAKER_NODE = "alsa_output.platform-sound.HiFi__Speaker__sink"

state = State ("nx809j-alarm-routing")
saved = state:load ()
mode = saved["alarm.output"] or "both"
if mode ~= "both" and mode ~= "speaker" and mode ~= "output" then
  mode = "both"
end

-- In "both" mode, while the default output is not the speaker (Bluetooth,
-- wired or USB headphones), we add our own links from the alarm loopback to
-- the speaker, one per channel, as Android plays alarms on the speaker and
-- the headphones together.
--
-- The links are kept by state rather than made once: every change in the
-- graph checks that each channel has a link to the speaker and makes the
-- missing ones. A link can fail to be made, for example when WirePlumber's
-- own link from the alarm to the speaker is still there for a moment after
-- headphones connect (PipeWire refuses a second link between the same ports),
-- and a link can go away with its ports. Either way it is made again, so the
-- alarm doesn't stay off the speaker until the next change of output.
CHANNELS = { "FL", "FR" }
RETRY_MS = 500
MAX_RETRIES = 20

-- Our links by channel, and the channels whose link is being made.
extra_links = {}
pending = {}
local failures = 0
local retry_scheduled = false

local function clear_extra_links ()
  for ch, link in pairs (extra_links) do
    link:request_destroy ()
  end
  extra_links = {}
  pending = {}
  failures = 0
end

node_om = ObjectManager {
  Interest {
    type = "node",
    Constraint { "node.name", "in-list", ALARM_NODE, SPEAKER_NODE },
  },
  Interest {
    type = "port",
  },
  Interest {
    type = "link",
  },
}

local function find_node (name)
  for node in node_om:iterate {
    type = "node",
    Constraint { "node.name", "=", name },
  } do
    return node
  end
  return nil
end

local function ports_by_channel (node_id, direction)
  local ports = {}
  for port in node_om:iterate {
    type = "port",
    Constraint { "node.id", "=", tostring (node_id), type = "pw" },
    Constraint { "port.direction", "=", direction, type = "pw" },
  } do
    local ch = port.properties["audio.channel"]
    if ch then
      ports[ch] = port["bound-id"]
    end
  end
  return ports
end

-- Whether any link (ours or WirePlumber's) joins these two ports.
local function link_exists (out_port, in_port)
  for _ in node_om:iterate {
    type = "link",
    Constraint { "link.output.port", "=", tostring (out_port), type = "pw-global" },
    Constraint { "link.input.port", "=", tostring (in_port), type = "pw-global" },
  } do
    return true
  end
  return false
end

local last_default_sink = nil
local reconcile_both_links

local function schedule_retry ()
  if retry_scheduled then
    return
  end
  if failures >= MAX_RETRIES then
    log:warning ("nx809j-alarm-routing: giving up on the speaker links until the output changes")
    return
  end
  retry_scheduled = true
  Core.timeout_add (RETRY_MS, function ()
    retry_scheduled = false
    reconcile_both_links ()
    return false
  end)
end

reconcile_both_links = function ()
  if mode ~= "both" then
    clear_extra_links ()
    return
  end

  -- Only fan out to Speaker when the active default sink is something else
  -- (e.g. Bluetooth or 3.5mm headphones). When Speaker itself is default,
  -- WirePlumber links alarm -> Speaker directly.
  if not last_default_sink or last_default_sink == SPEAKER_NODE then
    clear_extra_links ()
    return
  end

  local alarm = find_node (ALARM_NODE)
  local speaker = find_node (SPEAKER_NODE)
  if not alarm or not speaker then
    clear_extra_links ()
    return
  end

  local alarm_id = alarm["bound-id"]
  local speaker_id = speaker["bound-id"]
  if not alarm_id or not speaker_id then
    return
  end

  local out_ports = ports_by_channel (alarm_id, "out")
  local in_ports = ports_by_channel (speaker_id, "in")

  for _, ch in ipairs (CHANNELS) do
    local op = out_ports[ch]
    local ip = in_ports[ch]
    if op and ip and not pending[ch] and not link_exists (op, ip) then
      -- Ours is gone (or was never made): drop the old proxy and make it again.
      if extra_links[ch] then
        extra_links[ch]:request_destroy ()
        extra_links[ch] = nil
      end
      local link = Link ("link-factory", {
        ["link.output.node"] = alarm_id,
        ["link.output.port"] = op,
        ["link.input.node"] = speaker_id,
        ["link.input.port"] = ip,
        ["link.passive"] = true,
        ["object.linger"] = false,
      })
      pending[ch] = true
      extra_links[ch] = link
      link:activate (Features.ALL, function (l, err)
        if extra_links[ch] ~= l then
          return  -- cleared or replaced meanwhile
        end
        pending[ch] = nil
        if err then
          extra_links[ch] = nil
          failures = failures + 1
          log:info ("nx809j-alarm-routing: speaker link (" .. ch .. ") not made yet: "
              .. tostring (err) .. ", trying again")
          schedule_retry ()
        else
          failures = 0
        end
      end)
    end
  end
end

node_om:connect ("object-added", function ()
  reconcile_both_links ()
end)
node_om:connect ("object-removed", function ()
  reconcile_both_links ()
end)
node_om:activate ()

-- In "speaker" mode, steer the alarm loopback stream directly to the phone speaker.
SimpleEventHook {
  name = "linking/nx809j-alarm-target",
  after = { "linking/find-defined-target",
            "linking/find-filter-target",
            "linking/find-media-role-target",
            "linking/find-media-role-sink-target" },
  before = "linking/find-default-target",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "select-target" },
    },
  },
  execute = function (event)
    if mode ~= "speaker" then
      return
    end
    local _, om, si, si_props, si_flags, target =
        lutils:unwrap_select_target_event (event)
    if target or si_props["node.name"] ~= ALARM_NODE then
      return
    end

    local speaker_si = om:lookup {
      Constraint { "node.name", "=", SPEAKER_NODE, type = "pw" },
    }
    if not speaker_si then
      return
    end

    local passthrough_compatible, can_passthrough =
        lutils.checkPassthroughCompatibility (si, speaker_si)
    if lutils.canLink (si_props, speaker_si) and passthrough_compatible then
      si_flags.can_passthrough = can_passthrough
      event:set_data ("target", speaker_si)
    end
  end
}:register ()

local function trigger_rescan ()
  local source = Plugin.find ("standard-event-source")
  if source then
    source:call ("schedule-rescan", "linking")
  end
  Core.timeout_add (100, function ()
    reconcile_both_links ()
    return false
  end)
end

metadata = ImplMetadata ("nx809j-audio")
metadata:activate (Features.ALL, function (m, e)
  if e then
    log:warning ("nx809j-alarm-routing: failed to activate metadata: " .. tostring (e))
    return
  end
  m:set (0, "alarm.output", "Spa:String", mode)
  m:connect ("changed", function (_, subject, key, _, value)
    if subject ~= 0 or key ~= "alarm.output" then
      return
    end
    if value ~= "both" and value ~= "speaker" and value ~= "output" then
      value = "both"
    end
    if value == mode then
      return
    end
    mode = value
    saved["alarm.output"] = mode
    state:save_after_timeout (saved)
    log:info ("nx809j-alarm-routing: alarm.output -> " .. mode)
    clear_extra_links ()
    reconcile_both_links ()
    trigger_rescan ()
  end)
end)

-- Android ACTION_AUDIO_BECOMING_NOISY: when the default output goes from
-- wired/Bluetooth/USB headphones to the phone speaker, pause the active MPRIS
-- players (Linux and LarksDroid Android apps). Like Android's AudioService,
-- media is muted first and for a short window, so nothing plays out of the
-- speaker while the players take their time to pause. Only the media role
-- loopback is muted; ringtones, alarms and notifications are untouched.
MEDIA_OUT_NODE = "output.loopback.sink.role.media"
NOISY_MUTE_MS = 1500

local noisy_generation = 0
local noisy_pending = false

media_om = ObjectManager {
  Interest {
    type = "node",
    Constraint { "node.name", "=", MEDIA_OUT_NODE },
  },
}
media_om:activate ()

local function set_media_mute (on)
  local node = media_om:lookup {
    Constraint { "node.name", "=", MEDIA_OUT_NODE },
  }
  if not node then
    return
  end
  node:set_param ("Props", Pod.Object {
    "Spa:Pod:Object:Param:Props", "Props",
    mute = on,
  })
end

local function is_headphone_sink (name)
  if not name or name == "" or name == SPEAKER_NODE then
    return false
  end
  return name:find ("^bluez_output%.") ~= nil
      or name:find ("Headphones") ~= nil
      or name:find ("headphone") ~= nil
      or name:find ("headset") ~= nil
      or name:find ("^alsa_output%.usb%-") ~= nil
end

local function becoming_noisy (why)
  noisy_generation = noisy_generation + 1
  local gen = noisy_generation
  set_media_mute (true)
  local mpris = Plugin.find ("mpris")
  if mpris then
    local players = mpris:call ("get-players")
    for _, player in ipairs (players) do
      log:info ("nx809j-alarm-routing: " .. why .. ", pausing " .. tostring (player["name"]))
      mpris:call ("pause", player["name"])
    end
  end
  Core.timeout_add (NOISY_MUTE_MS, function ()
    if gen == noisy_generation then
      set_media_mute (false)
    end
    return false
  end)
end

local function end_noisy ()
  -- Headphones came back inside the window: let media through at once.
  noisy_generation = noisy_generation + 1
  set_media_mute (false)
end

local function on_default_sink_changed (new_sink)
  if not new_sink or new_sink == "" or new_sink == last_default_sink then
    return
  end
  local prev = last_default_sink
  last_default_sink = new_sink
  if prev and is_headphone_sink (prev) and new_sink == SPEAKER_NODE then
    if not noisy_pending then
      becoming_noisy ("headphones -> speaker")
    end
  elseif is_headphone_sink (new_sink) then
    end_noisy ()
  end
  noisy_pending = false
  failures = 0
  reconcile_both_links ()
end

-- A Bluetooth headset node can vanish before the default sink is updated, and
-- its streams may be relinked to the speaker in between: mute on the removal.
headphone_om = ObjectManager {
  Interest {
    type = "node",
    Constraint { "media.class", "=", "Audio/Sink" },
  },
}
headphone_om:connect ("object-removed", function (_, node)
  local name = node.properties["node.name"]
  if name and name == last_default_sink and is_headphone_sink (name) then
    noisy_pending = true
    becoming_noisy ("headphones removed")
  end
end)
headphone_om:activate ()

default_meta_om = ObjectManager {
  Interest {
    type = "metadata",
    Constraint { "metadata.name", "=", "default" },
  },
}

default_meta_om:connect ("object-added", function (_, m)
  local val = m:find (0, "default.audio.sink")
  if val then
    local sink = val:match ('"name"%s*:%s*"([^"]+)"')
    if sink then
      last_default_sink = sink
      reconcile_both_links ()
    end
  end
  m:connect ("changed", function (_, subject, key, _, value)
    if subject ~= 0 or key ~= "default.audio.sink" or not value then
      return
    end
    local sink = value:match ('"name"%s*:%s*"([^"]+)"')
    if sink then
      on_default_sink_changed (sink)
    end
  end)
end)
default_meta_om:activate ()
