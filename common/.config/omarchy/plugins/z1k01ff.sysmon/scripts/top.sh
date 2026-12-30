#!/bin/sh
# What each program takes now, processes of the same name together, one per line:
#   <CPU, % of one core> <RAM, KiB> <GPU, %> <video memory, KiB> <disk, bytes/s> <processes> <name>
# "-" is what the system doesn't tell: without root, graphics and disk are known
# only for one's own processes. Lists the leaders of every column.
export LC_ALL=C

# Looking through every open file is slow, so it is done once, before measuring.
fds=$(grep -alE '^drm-client-id' /proc/[0-9]*/fdinfo/* 2>/dev/null)

look() {
  echo "@ $(cut -d ' ' -f 1 /proc/uptime)"
  cat /proc/[0-9]*/stat
  grep -HE '^(read|write)_bytes' /proc/[0-9]*/io
  [ -z "$fds" ] || echo "$fds" | xargs grep -aHE '^drm-(client-id|pdev|engine-|resident-)'
}

{ look; sleep 1; look; } 2>/dev/null | awk -v hz="$(getconf CLK_TCK)" -v page="$(getconf PAGESIZE)" '
  # Some programs, such as Claude Code, call themselves by their version.
  function started_as(name, pid,   cmd, line) {
    if (name in real) return real[name]
    cmd = "tr \"\\000\" \"\\n\" </proc/" pid "/cmdline 2>/dev/null"
    line = ""; cmd | getline line; close(cmd)
    sub(/ .*/, "", line)
    sub(/(\/versions)?\/[0-9]+\.[^\/]*$/, "", line) # .../claude/versions/2.1.0
    sub(/.*\//, "", line)
    return real[name] = line == "" ? name : line
  }
  /^@/ { n++; at[n] = $2; next }
  /^[0-9]+ \(/ {
    pid = $1; rest = substr($0, index($0, "(") + 1)
    if (!match(rest, /\) [A-Za-z] -?[0-9]+ /)) next
    name = substr(rest, 1, RSTART - 1)
    split(substr(rest, RSTART + 2), f, " ")
    if (n == 1) { ticks[pid] = f[12] + f[13]; next }
    sub(/^kworker\/.*/, "kworker", name)
    if (name ~ /^[0-9]+\.[0-9]+/) name = started_as(name, pid)
    who[pid] = name; count[name]++
    cpu[name] += (f[12] + f[13] - ticks[pid]) * 100 / hz
    ram[name] += f[22] * page / 1024
    next
  }
  /^\/proc\/[0-9]+\/io:/ {
    split($1, p, "/")
    if (n == 1) io[p[3]] += $2
    else { now_io[p[3]] += $2; has_io[p[3]] = 1 }
    next
  }
  /^\/proc\/[0-9]+\/fdinfo\// {
    i = index($0, ":"); file = substr($0, 1, i - 1); $0 = substr($0, i + 1)
    if ($1 == "drm-client-id:") { client[file] = $2; if (n == 2) files[++many] = file }
    else if ($1 == "drm-pdev:") card[file] = $2
    # The core itself, without the parts that only play or copy video.
    else if ($1 ~ /^drm-engine-(gfx|compute|render):$/) engine[n, file] += $2
    else if (n == 2 && $1 ~ /^drm-resident-(vram[0-9]*|system0?):$/) {
      kib = $2 * ($3 == "MiB" ? 1024 : $3 == "GiB" ? 1048576 : $3 == "KiB" ? 1 : 1 / 1024)
      if ($1 ~ /vram/) { own[file] += kib; if (kib > 0) any_own = 1 } else lent[file] += kib
    }
  }
  # Marks the eight that take the most of something.
  function leaders(amount,   i, x, best) {
    for (i = 0; i < 8; i++) {
      best = ""
      for (x in amount) if (amount[x] > 0 && !((i_col, x) in taken) && (best == "" || amount[x] > amount[best])) best = x
      if (best == "") break
      taken[i_col, best] = 1; shown[best] = 1
    }
    i_col++
  }
  END {
    gone = at[2] - at[1]
    if (n < 2 || gone <= 0) exit
    for (pid in has_io) if (pid in who) {
      # One that has just started has no earlier count to compare with.
      moved = pid in io ? now_io[pid] - io[pid] : 0
      disk[who[pid]] += moved > 0 ? moved / gone : 0
    }
    # A program holds one DRM client through several descriptors, so each counts once.
    for (i = 1; i <= many; i++) {
      file = files[i]; key = card[file] " " client[file]
      split(file, p, "/")
      if (key in seen || !(p[3] in who)) continue
      seen[key] = 1; name = who[p[3]]
      spent = (1, file) in engine ? engine[2, file] - engine[1, file] : 0
      gpu[name] += spent > 0 ? spent / gone / 1e7 : 0
      video[name] += any_own ? own[file] : lent[file]
    }
    for (x in cpu) cpu[x] = cpu[x] > 0 ? cpu[x] / gone : 0
    leaders(cpu); leaders(ram); leaders(gpu); leaders(video); leaders(disk)
    for (x in shown)
      printf "%.1f %.0f %s %s %s %d %s\n", cpu[x], ram[x],
        x in gpu ? sprintf("%.1f", gpu[x] > 100 ? 100 : gpu[x]) : "-", x in video ? sprintf("%.0f", video[x]) : "-",
        x in disk ? sprintf("%.0f", disk[x]) : "-", count[x], x
  }'
