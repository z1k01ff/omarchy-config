// node --test test/
import { test } from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const load = (file, names) => new Function(
  readFileSync(new URL("../" + file, import.meta.url), "utf8").replace(".pragma library", "") + `; return { ${names} }`)()
const F = load("Forecast.js", "MODELS, DAYS, LONG_DAYS, dailyUrl, longUrl, allDays, forecast, fromWttr, longRange, addDays, shown, quantile")

const span = (from, n) => Array.from({ length: n }, (_, i) => F.addDays(from, i))
const [icon, aifs, ifs] = F.MODELS

function report(n = 12) {
  const daily = { time: span("2026-12-30", n) }
  const fill = (name, model, value) => { daily[`${name}_${model}`] = Array(n).fill(value) }
  F.MODELS.forEach((m, i) => {
    fill("temperature_2m_max", m, 3 * i); fill("temperature_2m_min", m, -3 * i); fill("temperature_2m_mean", m, i)
    fill("precipitation_sum", m, i); fill("wind_speed_10m_max", m, 10 * i); fill("pressure_msl_mean", m, 1000 + i)
    fill("precipitation_probability_max", m, 50); fill("weather_code", m, 60 + i)
  })
  return { daily }
}

test("ten days from today, averaged over the models", () => {
  const days = F.forecast(report(), "2026-12-31")
  assert.equal(days.length, 10)
  assert.equal(days[0].date, "2026-12-31")
  assert.equal(days[9].date, "2027-01-09")
  assert.deepEqual([days[0].maxC, days[0].minC, days[0].rain, days[0].wind, days[0].pressure], [3, -3, 1, 10, 1001])
  assert.equal(days[0].code, 62) // from IFS
})

test("a model that ends early drops out of the average", () => {
  const r = report()
  r.daily["temperature_2m_max_" + icon] = r.daily.time.map((_, i) => i < 5 ? 0 : null)
  const days = F.forecast(r, "2026-12-31")
  assert.equal(days[0].maxC, 3)
  assert.equal(days[9].maxC, 4.5)
})

test("numbers that can't be weather, and markup, never get through", () => {
  const r = report()
  for (const m of [icon, aifs]) r.daily["temperature_2m_max_" + m].fill("<img src=x>")
  r.daily["temperature_2m_max_" + ifs].fill(999)
  r.daily.time[1] = "<b>2026</b>"
  assert.deepEqual(F.forecast(r, "2026-12-31"), [])
  for (const bad of [null, {}, { daily: {} }, { daily: { time: "x" } }, { error: true }])
    assert.deepEqual(F.allDays(bad), [])
})

const ensemble = () => {
  const daily = { time: span("2026-12-31", 31) }
  for (let m = 0; m <= 50; m++) {
    const key = m ? "_member" + String(m).padStart(2, "0") : ""
    daily["temperature_2m_max" + key] = Array(31).fill(m / 5)
    daily["temperature_2m_min" + key] = Array(31).fill(-m / 5)
    daily["precipitation_sum" + key] = Array(31).fill(m < 17 ? 0.9 : 2)
  }
  return { daily }
}

test("days 11 to 30 carry the average, the span and the odds, and are marked rough", () => {
  const days = F.longRange(ensemble(), "2026-12-31", "2027-01-09")
  assert.equal(days.length, 20)
  assert.deepEqual([days[0].date, days[19].date], ["2027-01-10", "2027-01-29"])
  const d = days[0]
  assert.deepEqual([d.maxC, d.minC, d.lowC, d.highC].map(v => Math.round(v * 10) / 10), [5, -5, 1, 9])
  assert.equal(Math.round(d.chance), 67)
  assert.ok(days.every(day => day.rough && day.code === null && day.wind === null))
})

test("too few members give no estimate", () => {
  const r = ensemble()
  for (const key of Object.keys(r.daily)) if (/member([1-9]\d|09)$/.test(key)) delete r.daily[key]
  assert.deepEqual(F.longRange(r, "2026-12-31", "2027-01-09"), [])
})

test("wttr.in stands in with its three days", () => {
  const days = F.fromWttr({ weather: [
    { date: "2026-12-30", maxtempC: "1", mintempC: "0" }, { date: "2026-12-31", maxtempC: "7", mintempC: "2" },
    { date: "2027-01-01", maxtempC: "x", mintempC: "2" }] }, "2026-12-31")
  assert.deepEqual(days.map(d => [d.date, d.maxC, d.minC]), [["2026-12-31", 7, 2]])
  assert.deepEqual(F.fromWttr(null, "2026-12-31"), [])
})

test("shown temperatures", () => {
  assert.ok(Object.is(F.shown(-0.4, false), 0))
  assert.equal(F.shown(10, true), 50)
  assert.equal(F.shown(null, false), null)
  assert.equal(F.quantile([1, 2, 3], 0.5), 2)
})

test("only coordinates leave the machine", () => {
  for (const url of [F.dailyUrl(49.83826, 24.02324), F.longUrl(49.83826, 24.02324)]) {
    const u = new URL(url)
    assert.equal(u.protocol, "https:")
    assert.deepEqual([...u.searchParams.keys()].filter(k => !["latitude", "longitude", "timezone", "models", "daily", "current", "past_days", "forecast_days"].includes(k)), [])
  }
})
