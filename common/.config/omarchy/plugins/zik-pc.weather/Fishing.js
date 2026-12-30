.pragma library

// How well four fish are likely to bite, day by day. An estimate from rules
// written down in README.md, not a measurement.

var FISH = ["crucian", "carp", "perch", "pike"]
var PREDATORS = { perch: true, pike: true }

// Appetite (0-1) by water temperature, straight lines between the points.
var APPETITE = {
  crucian: [[6, 0], [10, 0.3], [14, 0.7], [18, 1], [25, 1], [30, 0.5]],
  carp: [[5, 0], [8, 0.15], [12, 0.5], [16, 0.8], [20, 1], [26, 1], [30, 0.5]],
  perch: [[1, 0.5], [5, 0.65], [9, 0.9], [12, 1], [18, 1], [22, 0.7], [27, 0.3]],
  pike: [[1, 0.45], [5, 0.7], [8, 1], [15, 1], [19, 0.6], [23, 0.3], [27, 0.1]]
}

function between(points, x) {
  if (x <= points[0][0]) return points[0][1]
  for (var i = 1; i < points.length; i++) {
    var a = points[i - 1], b = points[i]
    if (x <= b[0]) return a[1] + (b[1] - a[1]) * (x - a[0]) / (b[0] - a[0])
  }
  return points[points.length - 1][1]
}

function dayOfYear(date) {
  return Math.round((Date.parse(date + "T00:00:00Z") - Date.parse(date.slice(0, 4) + "-01-01T00:00:00Z")) / 86400000) + 1
}

// Water of a pond or a slow river: it follows the air about a week late, and
// the sun keeps it up to 3° warmer in June. Under ice it stays near 1°.
// `days` runs oldest first; answers {date: °C}.
function waterTemperatures(days) {
  var out = {}, water = null
  for (var i = 0; i < days.length; i++) {
    if (days[i].meanC === null || days[i].meanC === undefined) continue
    var sun = 1.5 - 1.5 * Math.cos(2 * Math.PI * (dayOfYear(days[i].date) + 10) / 365)
    var target = days[i].meanC + sun
    water = Math.max(1, water === null ? target : water + (target - water) / 7)
    out[days[i].date] = water
  }
  return out
}

// Days from the nearest new or full moon, and the lit share of the disc.
function moon(date) {
  var month = 29.530588853
  var age = ((Date.parse(date + "T12:00:00Z") - Date.UTC(2000, 0, 6, 18, 14)) / 86400000) % month
  if (age < 0) age += month
  var half = month / 2, fromNew = Math.min(age, month - age), fromFull = Math.abs(age - half)
  var phase = fromNew <= 2 ? "new" : fromFull <= 2 ? "full" : age < half ? "waxing" : "waning"
  return { phase: phase, lit: Math.round(50 * (1 - Math.cos(2 * Math.PI * age / month))) }
}

// Bans on this date. The pike and winter ones cover Ukraine; the spring dates
// are those of the Lviv region, so elsewhere they stay out.
function rules(date, place) {
  var none = { pike: false, spring: false, winter: false }
  if (!place || place.country !== "UA") return none
  var day = date.slice(5)
  var lviv = place.latitude > 48.7 && place.latitude < 50.7 && place.longitude > 22.6 && place.longitude < 25.5
  return {
    pike: day >= "02-15" && day <= "03-31",
    spring: lviv && day >= "04-01" && day <= "06-30",
    winter: day >= "11-01" || day < "04-01"
  }
}

// What the day's weather adds or takes, as [reason, share] pairs.
function conditions(fish, day, before, water) {
  var predator = PREDATORS[fish] === true, out = []
  var yesterday = before.length ? before[before.length - 1] : null
  if (!day.rough) {
    if (yesterday && known(day.pressure) && known(yesterday.pressure)) {
      var change = day.pressure - yesterday.pressure
      if (Math.abs(change) >= 10) out.push(["pressureJump", predator ? -0.15 : -0.25])
      else if (Math.abs(change) <= 4) out.push(["pressureSteady", 0.1])
      else if (change < 0 && predator) out.push(["pressureFall", 0.1])
    }
    if (known(day.wind)) {
      if (day.wind > 40) out.push(["windStrong", -0.2])
      else if (predator && day.wind >= 15) out.push(["windGood", 0.1])
      else if (!predator && day.wind >= 8 && day.wind <= 25) out.push(["windGood", 0.05])
    }
    if (known(day.rain)) {
      if (day.rain > 10) out.push(["rainHeavy", -0.15])
      else if (!predator && water >= 12 && day.rain >= 0.5 && day.rain <= 5) out.push(["rainLight", 0.05])
    }
    var past = before.slice(-3).filter(function(d) { return known(d.meanC) })
    if (!predator && past.length === 3 && known(day.meanC)
        && day.meanC - (past[0].meanC + past[1].meanC + past[2].meanC) / 3 <= -4) out.push(["cooling", -0.2])
  }
  var phase = moon(day.date).phase
  if (predator && (phase === "new" || phase === "full")) out.push(["moon", fish === "pike" ? 0.1 : 0.05])
  return out
}

function known(value) { return typeof value === "number" && isFinite(value) }

function level(score) {
  return score < 15 ? 0 : score < 40 ? 1 : score < 70 ? 2 : 3
}

function bite(fish, day, before, water) {
  if (!known(water)) return null
  var reasons = conditions(fish, day, before, water), factor = 1
  for (var i = 0; i < reasons.length; i++) factor += reasons[i][1]
  var score = Math.min(100, Math.round(100 * between(APPETITE[fish], water) * factor))
  return { score: score, level: level(score), reasons: reasons }
}

// `days` are all known days, oldest first, past ones included; answers
// {date: {water, moon, rules, fish: {pike: {score, level, reasons, banned}}}}.
function calendar(days, place) {
  var out = {}, water = waterTemperatures(days)
  for (var i = 0; i < days.length; i++) {
    var date = days[i].date, ban = rules(date, place), fish = {}
    for (var f = 0; f < FISH.length; f++) {
      var one = bite(FISH[f], days[i], days.slice(Math.max(0, i - 3), i), water[date])
      if (one) one.banned = FISH[f] === "pike" && ban.pike
      fish[FISH[f]] = one
    }
    out[date] = { water: known(water[date]) ? water[date] : null, moon: moon(date), rules: ban, fish: fish }
  }
  return out
}
