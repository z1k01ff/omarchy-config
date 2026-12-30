.pragma library

// Everything read from a command passes through here before it is shown:
// numbers become finite numbers, names are cut, lists are bounded. No QML.

function number(value, max) {
  var n = Number(value)
  if (!isFinite(n) || n < 0) return 0
  return max === undefined ? n : Math.min(n, max)
}

function share(part, whole) { return whole > 0 ? Math.min(100, Math.round(100 * part / whole)) : 0 }

// What a card doesn't report stays at -1, since 0 is a reading too: a fan stands still.
var gpuDetails = { load: 100, bus: 100, temp: 200, hot: 200, memTemp: 200, clock: 20000, clockMax: 20000,
  memClock: 50000, power: 5000, powerMax: 5000, fan: 50000, fanShare: 100 }
function graphics(raw) {
  var out = { own: raw.own === true, used: number(raw.used), total: number(raw.total),
    name: typeof raw.name === "string" ? raw.name.replace(/[^A-Za-z0-9 .+()\/-]/g, "").trim().slice(0, 40) : "" }
  for (var key in gpuDetails) out[key] = typeof raw[key] === "number" ? Math.round(number(raw[key], gpuDetails[key])) : -1
  return out
}

// A line of probe.sh, or null when it isn't one. Sizes come out in bytes.
function reading(line) {
  if (typeof line !== "string" || line.length > 16000 || line.charAt(0) !== "{") return null
  var raw
  try { raw = JSON.parse(line) } catch (e) { return null }
  if (!raw || !raw.mem || !raw.disk || !Array.isArray(raw.cores) || !Array.isArray(raw.load)) return null

  var out = {
    cpu: Math.round(number(raw.cpu, 100)),
    cores: raw.cores.slice(0, 256).map(function(c) { return number(c, 100) }),
    load: raw.load.slice(0, 3).map(function(l) { return number(l) }),
    temp: Math.round(number(raw.temp, 200)),
    mem: {
      total: number(raw.mem.total) * 1024,
      used: number(raw.mem.used) * 1024,
      cache: number(raw.mem.cache) * 1024,
      swapTotal: number(raw.mem.swapTotal) * 1024,
      swapUsed: number(raw.mem.swapUsed) * 1024
    },
    disk: {
      total: number(raw.disk.total),
      used: number(raw.disk.used),
      free: number(raw.disk.free),
      busy: Math.round(number(raw.disk.busy, 100)),
      read: number(raw.disk.read),
      write: number(raw.disk.write)
    },
    gpu: raw.gpu ? graphics(raw.gpu) : null,
    kind: ["laptop", "convertible", "tablet"].indexOf(raw.chassis) >= 0 ? "laptop"
      : raw.chassis === "desktop" ? "desktop" : "server"
  }
  out.ram = share(out.mem.used, out.mem.total)
  out.vram = out.gpu ? share(out.gpu.used, out.gpu.total) : 0
  // Counted the way df does: rounded up, without the space kept from ordinary users.
  var room = out.disk.used + out.disk.free
  out.space = room > 0 ? Math.ceil(100 * out.disk.used / room) : 0
  return out
}

// 0 fine, 1 running low, 2 almost out
var limits = { cpu: [101, 85], ram: [80, 90], vram: [80, 90], space: [85, 95] }
function severity(metric, pct) {
  return pct >= limits[metric][1] ? 2 : (pct >= limits[metric][0] ? 1 : 0)
}
function worst(view) {
  return Math.max(severity("cpu", view.cpu), severity("ram", view.ram), severity("space", view.space),
    view.gpu && view.gpu.own ? severity("vram", view.vram) : 0)
}

// Output of run.sh programs, see top.sh. CPU becomes a share of the whole machine,
// sizes bytes, and what the system doesn't tell -1.
function programs(text, cores) {
  var out = []
  String(text || "").slice(0, 16384).split("\n").forEach(function(line) {
    var m = line.match(/^([\d.]+) (\d+) ([\d.]+|-) (\d+|-) (\d+|-) (\d+) (\S.*)$/)
    if (!m || out.length >= 64) return
    function known(value, times) { return value === "-" ? -1 : number(value) * times }
    out.push({ name: m[7].slice(0, 40), count: number(m[6]), cpu: number(m[1]) / Math.max(1, cores), ram: known(m[2], 1024),
      gpu: known(m[3], 1), vram: known(m[4], 1024), disk: known(m[5], 1) })
  })
  return out
}
// The first few by a column; those equal in it go by memory.
function leading(list, column, count) {
  return list.slice().sort(function(a, b) { return b[column] - a[column] || b.ram - a.ram }).slice(0, count)
}

function hosts(text) {
  return String(text || "").split("\n").filter(isHost).slice(0, 32)
}
function isHost(name) { return typeof name === "string" && /^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$/.test(name) }

// The "machines" setting against what ~/.ssh/config has: a list, or "all".
function chosen(setting, known) {
  if (setting === "all") return known
  if (!setting || typeof setting !== "object") return []
  return known.filter(function(h) { return Array.prototype.indexOf.call(setting, h) >= 0 })
}

function remember(history, view, size) {
  var h = history || { cpu: [], ram: [], gpu: [], vram: [], busy: [] }
  function add(list, value) { return list.concat([value]).slice(-size) }
  return { cpu: add(h.cpu, view.cpu), ram: add(h.ram, view.ram), gpu: add(h.gpu, view.gpu ? Math.max(0, view.gpu.load) : 0),
    vram: add(h.vram, view.vram), busy: add(h.busy, view.disk.busy) }
}

function withKey(map, key, value) {
  var out = {}
  for (var k in map) out[k] = map[k]
  out[key] = value
  return out
}
