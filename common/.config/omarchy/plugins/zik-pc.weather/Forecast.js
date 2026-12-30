.pragma library

// Daily forecast from several weather models at once, and the long-range
// estimate from an ensemble. README.md says why these models.

// The first one also answers for "now": Open-Meteo takes `current` from it.
var MODELS = ["icon_seamless", "ecmwf_aifs025_single", "ecmwf_ifs025"]
// Sky codes come from a model with full physics; the AI one only guesses them.
var SKY_ORDER = ["ecmwf_ifs025", "icon_seamless", "ecmwf_aifs025_single"]
var LONG_MODEL = "ecmwf_ec46"
var DAYS = 10
var LONG_DAYS = 30
// Pond water remembers about a month of air temperature.
var PAST_DAYS = 30

function place(latitude, longitude) {
  return "?latitude=" + encodeURIComponent(String(latitude)) + "&longitude=" + encodeURIComponent(String(longitude)) + "&timezone=auto"
}

function dailyUrl(latitude, longitude) {
  return "https://api.open-meteo.com/v1/forecast" + place(latitude, longitude)
    + "&models=" + MODELS.join(",")
    + "&daily=weather_code,temperature_2m_max,temperature_2m_min,temperature_2m_mean,precipitation_sum,precipitation_probability_max,wind_speed_10m_max,pressure_msl_mean"
    + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day"
    + "&past_days=" + PAST_DAYS + "&forecast_days=" + (DAYS + 1)
}

function longUrl(latitude, longitude) {
  return "https://seasonal-api.open-meteo.com/v1/seasonal" + place(latitude, longitude)
    + "&models=" + LONG_MODEL
    + "&daily=temperature_2m_max,temperature_2m_min,precipitation_sum&forecast_days=" + (LONG_DAYS + 1)
}

function number(value, low, high) {
  return typeof value === "number" && isFinite(value) && value >= low && value <= high ? value : null
}

function mean(values) {
  var sum = 0, count = 0
  for (var i = 0; i < values.length; i++)
    if (values[i] !== null) { sum += values[i]; count++ }
  return count ? sum / count : null
}

function isDate(value) {
  return typeof value === "string" && /^\d{4}-\d{2}-\d{2}$/.test(value)
}

function dates(report) {
  var time = report && report.daily ? report.daily.time : null
  return Array.isArray(time) ? time.slice(0, 100) : []
}

// The mean of the models that have this day; ICON ends after a week.
function blended(daily, name, i, low, high) {
  return mean(MODELS.map(function(model) {
    var column = daily[name + "_" + model]
    return Array.isArray(column) ? number(column[i], low, high) : null
  }))
}

function skyCode(daily, i) {
  for (var m = 0; m < SKY_ORDER.length; m++) {
    var column = daily["weather_code_" + SKY_ORDER[m]]
    var code = Array.isArray(column) ? number(column[i], 0, 99) : null
    if (code !== null) return code
  }
  return null
}

// Every day the report holds, past ones included, oldest first.
function allDays(report) {
  var out = [], time = dates(report)
  for (var i = 0; i < time.length; i++) {
    if (!isDate(time[i])) continue
    var d = report.daily
    out.push({
      date: time[i],
      maxC: blended(d, "temperature_2m_max", i, -80, 60),
      minC: blended(d, "temperature_2m_min", i, -80, 60),
      meanC: blended(d, "temperature_2m_mean", i, -80, 60),
      rain: blended(d, "precipitation_sum", i, 0, 1000),
      chance: blended(d, "precipitation_probability_max", i, 0, 100),
      wind: blended(d, "wind_speed_10m_max", i, 0, 400),
      pressure: blended(d, "pressure_msl_mean", i, 850, 1100),
      code: skyCode(d, i),
      rough: false
    })
  }
  return out
}

function forecast(report, today) {
  return allDays(report).filter(function(day) {
    return day.date >= today && day.maxC !== null && day.minC !== null
  }).slice(0, DAYS)
}

// wttr.in's three days, shown while Open-Meteo doesn't answer.
function fromWttr(report, today) {
  var days = report && Array.isArray(report.weather) ? report.weather.slice(0, 5) : []
  return days.map(function(day) {
    var max = number(parseFloat(day.maxtempC), -80, 60), min = number(parseFloat(day.mintempC), -80, 60)
    return { date: day.date, maxC: max, minC: min, meanC: mean([max, min]), rain: null, chance: null,
      wind: null, pressure: null, code: null, wttr: day, rough: false }
  }).filter(function(day) { return isDate(day.date) && day.date >= today && day.maxC !== null && day.minC !== null })
}

// The value below which `share` of the sorted list lies.
function quantile(sorted, share) {
  if (!sorted.length) return null
  var at = (sorted.length - 1) * share, low = Math.floor(at)
  return sorted[low] + (sorted[Math.min(low + 1, sorted.length - 1)] - sorted[low]) * (at - low)
}

function members(daily, name, i, low, high) {
  var out = []
  for (var key in daily) {
    if (key !== name && key.indexOf(name + "_member") !== 0) continue
    var value = Array.isArray(daily[key]) ? number(daily[key][i], low, high) : null
    if (value !== null) out.push(value)
  }
  return out.sort(function(a, b) { return a - b })
}

// Days after `last`, up to LONG_DAYS from `today`: an average of the ensemble,
// the span eight members out of ten fall in, and the share of them with rain.
function longRange(report, today, last) {
  var out = [], time = dates(report), end = addDays(today, LONG_DAYS - 1)
  for (var i = 0; i < time.length; i++) {
    if (!isDate(time[i]) || time[i] <= last || time[i] > end) continue
    var max = members(report.daily, "temperature_2m_max", i, -80, 60)
    var min = members(report.daily, "temperature_2m_min", i, -80, 60)
    var rain = members(report.daily, "precipitation_sum", i, 0, 1000)
    // A handful of members says nothing about the odds.
    if (max.length < 10 || min.length < 10) continue
    var maxC = mean(max), minC = mean(min)
    out.push({
      date: time[i], maxC: maxC, minC: minC, meanC: (maxC + minC) / 2,
      lowC: quantile(max, 0.1), highC: quantile(max, 0.9),
      rain: null,
      chance: rain.length ? 100 * rain.filter(function(mm) { return mm >= 1 }).length / rain.length : null,
      wind: null, pressure: null, code: null, rough: true
    })
  }
  return out
}

function addDays(date, days) {
  var d = new Date(date + "T12:00:00Z")
  d.setUTCDate(d.getUTCDate() + days)
  return d.toISOString().slice(0, 10)
}

function shown(celsius, imperial) {
  if (celsius === null || celsius === undefined) return null
  // Math.round(-0.4) is -0, which prints as "-0".
  return Math.round(imperial ? celsius * 9 / 5 + 32 : celsius) + 0
}
