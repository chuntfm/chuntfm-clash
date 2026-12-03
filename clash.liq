#!/usr/bin/env liquidsoap

# ChuntFM clash server, written for Liquidsoap 2.1.2.
#
# DJs stream to the harbor mounts <prefix>1 to <prefix>N. All live slots are
# summed at a fixed gain and sent to the main mount while at least one slot is
# live. Each slot is also relayed to a monitor Icecast, and the state of the
# slots is posted to the ChuntFM API. Settings come from the environment, see
# .env.example.

settings.log.stdout.set(true)
settings.log.file.set(false)

def env(~default="", name) =
  getenv(default=default, name)
end

# Stops the script when a setting without a default is missing.
def required(name) =
  value = getenv(name)
  if value == "" then
    print("Missing setting #{name}, see .env.example")
    exit(1)
  end
  value
end

def env_int(~default, name) =
  int_of_string(default=default, env(default=string_of(default), name))
end

def env_float(~default, name) =
  float_of_string(default=default, env(default=string_of(default), name))
end

# Slots
slots = env_int(default=4, "CLASH_SLOTS")
mount_prefix = env(default="clash", "CLASH_MOUNT_PREFIX")
public_host = env(default="tigerserv.chunt.org", "CLASH_PUBLIC_HOST")
public_ip = env("CLASH_PUBLIC_IP")
harbor_port = env_int(default=9001, "CLASH_HARBOR_PORT")
harbor_user = env(default="source", "CLASH_HARBOR_USER")
harbor_password = required("CLASH_HARBOR_PASSWORD")
input_buffer = env_float(default=2., "CLASH_BUFFER")

# Mix
gain = lin_of_dB(env_float(default=-3., "CLASH_GAIN_DB"))
limit_threshold = env_float(default=-1., "CLASH_LIMIT_DB")

# Main output
main_host = env(default="fm.chunt.org", "MAIN_HOST")
main_port = env_int(default=42600, "MAIN_PORT")
main_mount = env(default="stream", "MAIN_MOUNT")
main_password = required("MAIN_PASSWORD")

# Monitor Icecast for the listen streams
monitor_host = env(default="icecast.chunt.org", "MONITOR_HOST")
monitor_port = env_int(default=42600, "MONITOR_PORT")
monitor_password = required("MONITOR_PASSWORD")
monitor_public_url = env(default="https://icecast.chunt.org", "MONITOR_PUBLIC_URL")

# Status posts to the API. No posts when API_URL is empty.
api_url = env("API_URL")
api_keyword = env("API_KEYWORD")
heartbeat = env_float(default=10., "API_HEARTBEAT")

# Set to the status post function once the slots exist.
report = ref(fun () -> ())

def report_async() =
  f = !report
  thread.run(fast=false, f)
end

# Creates slot number i + 1: harbor input, listen stream and the leg for the mix.
def make_slot(i) =
  n = i + 1
  mount = "#{mount_prefix}#{n}"
  connected = ref(false)

  def on_connect(_) =
    connected := true
    log("#{mount} connected")
    report_async()
  end

  def on_disconnect() =
    connected := false
    log("#{mount} disconnected")
    report_async()
  end

  input =
    input.harbor(
      mount,
      id=mount,
      port=harbor_port,
      user=harbor_user,
      password=harbor_password,
      buffer=input_buffer,
      max=input_buffer + 5.,
      on_connect=on_connect,
      on_disconnect=on_disconnect
    )

  ignore(
    output.icecast(
      %mp3(bitrate = 128, stereo = true),
      id="listen_#{mount}",
      fallible=true,
      host=monitor_host,
      port=monitor_port,
      password=monitor_password,
      mount=mount,
      name="ChuntFM Clash #{n}",
      public=false,
      input
    )
  )

  delay = env_float(default=0., "CLASH_DELAY_#{n}")
  leg = if delay > 0. then delay_line(delay, input) else input end

  {mount=mount, connected=connected, leg=amplify(gain, leg)}
end

slot_list = list.init(slots, make_slot)

# Sum of the live slots. Not available while no slot is live.
mix = add(normalize=false, list.map(fun (slot) -> slot.leg, slot_list))
mix = limit(threshold=limit_threshold, attack=5., release=150., mix)
mix = clip(mix)

# Connects to the main mount only while the mix is available.
ignore(
  output.icecast(
    %mp3(bitrate = 320, stereo = true),
    id="main",
    fallible=true,
    host=main_host,
    port=main_port,
    password=main_password,
    mount=main_mount,
    name="ChuntFM Clash",
    description="ChuntFM Clash",
    mix
  )
)

def slot_status(slot) =
  connected = slot.connected
  {
    mount=slot.mount,
    live=!connected,
    listen_url="#{monitor_public_url}/#{slot.mount}"
  }
end

# Posts host, IP, port, user and the state of every slot to the API.
def post_status() =
  data =
    json.stringify(
      compact=true,
      {
        keyword=api_keyword,
        host=public_host,
        ip=public_ip,
        port=harbor_port,
        user=harbor_user,
        slots=list.map(slot_status, slot_list)
      }
    )

  try
    response =
      http.post(
        api_url,
        headers=[("Content-Type", "application/json")],
        timeout_ms=5000,
        data=data
      )
    if response.status_code != 200 then
      log(level=2, "Status post answered #{response.status_code}")
    end
  catch err do
    log(level=2, "Status post failed: #{err}")
  end
end

if api_url != "" then
  report := post_status
  thread.run(fast=false, every=heartbeat, post_status)
end
