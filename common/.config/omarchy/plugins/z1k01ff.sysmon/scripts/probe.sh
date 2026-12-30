# Prints this machine's load as one JSON line every $EVERY seconds.
# Plain POSIX sh and awk: it also runs on the machines watched over ssh.
[ -r /proc/stat ] || exit 1
export LC_ALL=C GPU_MEM

chassis=$(hostnamectl chassis 2>/dev/null)
if [ -z "$chassis" ]; then
  for b in /sys/class/power_supply/BAT*; do [ -e "$b" ] && chassis=laptop; done
fi

cpu_temp=
for h in /sys/class/hwmon/hwmon*; do
  case $(cat "$h/name" 2>/dev/null) in
    k10temp | zenpower | coretemp | cpu_thermal) cpu_temp=$h/temp1_input; break ;;
  esac
done

disk=$(lsblk -dno KNAME "$(findmnt -nvo SOURCE / 2>/dev/null)" 2>/dev/null)

# The card with the most memory of its own: the processor's graphics may be there too.
card= vram=0
for d in /sys/class/drm/card*/device; do
  size=$(cat "$d/mem_info_vram_total" 2>/dev/null) || continue
  [ "$size" -gt "$vram" ] && vram=$size card=$d
done
sensors=
for h in "$card"/hwmon/hwmon*; do [ -r "$h/temp1_input" ] && sensors=$h && break; done

# NVIDIA has no such files. Asking a sleeping laptop card would wake it, so don't.
gpu=none
if [ -n "$card" ]; then gpu=amd
elif [ -e /dev/dri/renderD128 ]; then gpu=shared; fi
if [ "$vram" -lt 2147483648 ] && command -v nvidia-smi >/dev/null 2>&1; then gpu=nvidia; fi

# Intel counts how long its graphics slept; the rest of the time it was working.
asleep= clock= clock_max=
if [ $gpu = shared ]; then
  for c in /sys/class/drm/card*; do
    if [ -r "$c/gt/gt0/rc6_residency_ms" ]; then # i915
      asleep=$c/gt/gt0/rc6_residency_ms clock=$c/gt_act_freq_mhz clock_max=$c/gt_RP0_freq_mhz
    elif [ -r "$c/device/tile0/gt0/gtidle/idle_residency_ms" ]; then # xe
      asleep=$c/device/tile0/gt0/gtidle/idle_residency_ms
      clock=$c/device/tile0/gt0/freq0/act_freq clock_max=$c/device/tile0/gt0/freq0/rp0_freq
    else continue; fi
    card=$c/device
    break
  done
fi

# Radeon models share a device number, and only libdrm's list tells them apart.
name=
if [ $gpu = amd ]; then
  name=$(awk -F ',[ \t]*' -v d="$(cat "$card/device")" -v r="$(cat "$card/revision")" '
    toupper(substr(d, 3)) == $1 && toupper(substr(r, 3)) == $2 { print $3; exit }' /usr/share/libdrm/amdgpu.ids 2>/dev/null)
fi
if [ -z "$name" ] && [ -n "$card" ] && [ $gpu != nvidia ]; then
  # "Navi 21 [Radeon RX 6900 XT]" is known by the part in brackets.
  name=$(lspci -mm -s "$(basename "$(readlink -f "$card")")" 2>/dev/null | awk -F '"' '{
    maker = $4; sub(/ .*/, "", maker); if (maker == "Advanced") maker = "AMD"
    model = $6; if (match(model, /\[.*\]/)) model = substr(model, RSTART + 1, RLENGTH - 2)
    sub(/ *(Integrated )?Graphics Controller.*/, "", model)
    print maker " " model; exit }')
fi
NVIDIA='cat /sys/bus/pci/drivers/nvidia/*/power/runtime_status 2>/dev/null | grep -q suspended ||
  timeout 5 nvidia-smi --query-gpu=memory.used,memory.total,utilization.gpu,temperature.gpu,clocks.gr,clocks.max.gr,clocks.mem,utilization.memory,power.draw,power.limit,fan.speed,name --format=csv,noheader,nounits 2>/dev/null'
export NVIDIA

exec awk -v every="$EVERY" -v chassis="$chassis" -v cpu_temp="$cpu_temp" -v disk="$disk" \
  -v gpu="$gpu" -v card="$card" -v vram="$vram" -v sensors="$sensors" \
  -v asleep="$asleep" -v clock="$clock" -v clock_max="$clock_max" -v name="$name" '
  function first(file,   line) {
    if (file == "" || (getline line < file) < 0) line = ""
    if (file != "") close(file)
    return line
  }
  # Works for the total and for each core: load is what changed since last time.
  function cpu(   line, f, i, total, idle, pct) {
    cores = ""
    while ((getline line < "/proc/stat") > 0 && line ~ /^cpu/) {
      split(line, f, " ")
      total = 0
      for (i = 2; i <= 9; i++) total += f[i]    # guest time is already inside user time
      idle = f[5] + f[6]
      pct = total > was_total[f[1]] ? 100 * (1 - (idle - was_idle[f[1]]) / (total - was_total[f[1]])) : 0
      pct = pct < 0 ? 0 : pct > 100 ? 100 : pct
      was_total[f[1]] = total; was_idle[f[1]] = idle
      if (f[1] == "cpu") all = pct
      else cores = cores (cores == "" ? "" : ",") sprintf("%.0f", pct)
    }
    close("/proc/stat")
    return all
  }
  function memory(   line, f) {
    while ((getline line < "/proc/meminfo") > 0) { split(line, f, " "); m[f[1]] = f[2] }
    close("/proc/meminfo")
    cache = m["Cached:"] + m["Buffers:"] + m["SReclaimable:"] - m["Shmem:"]
    return sprintf("{\"total\":%.0f,\"used\":%.0f,\"cache\":%.0f,\"swapTotal\":%.0f,\"swapUsed\":%.0f}",
      m["MemTotal:"], m["MemTotal:"] - m["MemAvailable:"], cache > 0 ? cache : 0, m["SwapTotal:"], m["SwapTotal:"] - m["SwapFree:"])
  }
  function storage(   line, f, now, gone, busy, rd, wr, cmd) {
    now = first("/proc/uptime") + 0
    while (disk != "" && (getline line < "/proc/diskstats") > 0) {
      split(line, f, " ")
      if (f[3] != disk) continue
      gone = now - was_time
      if (was_time && gone > 0) {
        busy = (f[13] - was_busy) / gone / 10; rd = (f[6] - was_read) * 512 / gone; wr = (f[10] - was_write) * 512 / gone
      }
      was_busy = f[13]; was_read = f[6]; was_write = f[10]; was_time = now
    }
    close("/proc/diskstats")
    if (now >= next_space) {
      cmd = "df -Pk / 2>/dev/null"
      while ((cmd | getline line) > 0) split(line, space, " ")
      close(cmd)
      next_space = now + 60
    }
    return sprintf("{\"total\":%.0f,\"used\":%.0f,\"free\":%.0f,\"busy\":%.0f,\"read\":%.0f,\"write\":%.0f}",
      space[2] * 1024, space[3] * 1024, space[4] * 1024, busy > 100 ? 100 : busy, rd, wr)
  }
  # The clock marked with a star is the one in use; the last is the highest.
  function highest(file,   line, f, top) {
    while ((getline line < file) > 0) { split(line, f, " "); if (f[2] + 0 > top) top = f[2] + 0 }
    close(file)
    return top
  }
  # A value the card does not report is left out.
  function field(key, value) { return value == "" || value ~ /N\/A/ ? "" : sprintf(",\"%s\":%.0f", key, value) }
  function sensor(file, unit,   value) {
    value = first(sensors "/" file)
    return value == "" ? "" : value / unit
  }
  function label(text) {
    gsub(/[^A-Za-z0-9 .+()\/-]/, "", text)
    return ",\"name\":\"" substr(text, 1, 60) "\""
  }
  # Share of the time since the last look that the graphics were awake.
  function awake(   slept, now, pct) {
    slept = first(asleep); now = first("/proc/uptime") * 1000
    if (slept == "") return ""
    pct = was_awake && now > was_awake ? 100 * (1 - (slept - was_asleep) / (now - was_awake)) : 0
    was_asleep = slept; was_awake = now
    return pct < 0 ? 0 : pct > 100 ? 100 : pct
  }
  function graphics(   line, f, cmd, now, used, total, load, more, power) {
    if (gpu == "none") return "null"
    if (gpu == "amd") {
      if (!top_clock) top_clock = highest(card "/pp_dpm_sclk")
      power = sensor("power1_average", 1000000)
      if (power == "") power = sensor("power1_input", 1000000)
      return sprintf("{\"own\":true,\"used\":%.0f,\"total\":%.0f", first(card "/mem_info_vram_used"), vram) \
        field("load", first(card "/gpu_busy_percent")) field("bus", first(card "/mem_busy_percent")) \
        field("temp", sensor("temp1_input", 1000)) field("hot", sensor("temp2_input", 1000)) field("memTemp", sensor("temp3_input", 1000)) \
        field("clock", sensor("freq1_input", 1000000)) field("clockMax", top_clock) field("memClock", sensor("freq2_input", 1000000)) \
        field("power", power) field("powerMax", sensor("power1_cap", 1000000)) field("fan", sensor("fan1_input", 1)) label(name) "}"
    }
    # The rest has to be asked with a command, so less often.
    now = first("/proc/uptime") + 0
    if (gpu == "shared") more = field("load", awake()) field("clock", first(clock)) field("clockMax", first(clock_max)) label(name) "}"
    if (now < next_gpu) return last_gpu == "null" ? last_gpu : last_gpu more
    last_gpu = "null"
    if (gpu == "nvidia") {
      next_gpu = now + 5
      cmd = "sh -c \"$NVIDIA\""
      while ((cmd | getline line) > 0) {
        split(line, f, /, */)
        used += f[1]; total += f[2]
        if (more != "" && f[3] + 0 <= load) continue
        # Of several cards, the details are those of the busiest.
        load = f[3] + 0
        more = field("load", f[3]) field("temp", f[4]) field("clock", f[5]) field("clockMax", f[6]) field("memClock", f[7]) \
          field("bus", f[8]) field("power", f[9]) field("powerMax", f[10]) field("fanShare", f[11]) label(f[12])
      }
      close(cmd)
      if (total > 0) last_gpu = sprintf("{\"own\":true,\"used\":%.0f,\"total\":%.0f", used * 1048576, total * 1048576) more "}"
    } else {
      next_gpu = now + 30
      cmd = "sh -c \"$GPU_MEM\""
      while ((cmd | getline line) > 0) used += line + 0
      close(cmd)
      if (used > 0) last_gpu = sprintf("{\"own\":false,\"used\":%.0f,\"total\":%.0f", used * 1024, m["MemTotal:"] * 1024)
      if (last_gpu != "null") return last_gpu more
    }
    return last_gpu
  }
  BEGIN {
    gsub(/[^a-z]/, "", chassis)
    cpu(); storage(); awake()
    system("sleep 1")
    do {
      pct = cpu(); mem = memory(); split(first("/proc/loadavg"), load, " ")
      printf "{\"cpu\":%.0f,\"cores\":[%s],\"load\":[%.2f,%.2f,%.2f],\"temp\":%.0f,\"mem\":%s,\"disk\":%s,\"gpu\":%s,\"chassis\":\"%s\"}\n", \
        pct, cores, load[1], load[2], load[3], first(cpu_temp) / 1000, mem, storage(), graphics(), chassis
      fflush()
    } while (system("sleep " every) == 0)
  }'
