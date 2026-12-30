// node --test test/
import { test } from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const A = new Function(readFileSync(new URL("../Fishing.js", import.meta.url), "utf8").replace(".pragma library", "")
  + "; return { FISH, APPETITE, between, waterTemperatures, moon, rules, bite, calendar }")()

const LVIV = { country: "UA", latitude: 49.84, longitude: 24.02 }
const span = (from, n, meanC, more = {}) => Array.from({ length: n }, (_, i) => ({
  date: new Date(Date.parse(from + "T12:00:00Z") + i * 864e5).toISOString().slice(0, 10),
  meanC, pressure: 1015, wind: 10, rain: 0, rough: false, ...more }))
const last = (days, place = LVIV) => A.calendar(days, place)[days[days.length - 1].date]
const reasons = one => one.reasons.map(r => r[0])

test("winter: carp and crucian sleep, perch and pike still bite", () => {
  const { fish, water } = last(span("2026-12-01", 31, 0))
  assert.equal(water, 1)
  assert.deepEqual([fish.crucian.level, fish.carp.level], [0, 0])
  assert.ok(fish.perch.level >= 2 && fish.pike.level >= 2)
})

test("summer: the other way round", () => {
  const { fish, water } = last(span("2026-07-01", 31, 22))
  assert.ok(water > 22 && water < 26)
  assert.deepEqual([fish.crucian.level, fish.carp.level], [3, 3])
  assert.ok(fish.pike.level <= 1)
})

test("water follows the air slowly", () => {
  const days = [...span("2026-10-01", 20, 15), ...span("2026-10-21", 7, 5)]
  const w = A.waterTemperatures(days)
  assert.ok(w["2026-10-21"] > 13)
  assert.ok(w["2026-10-27"] < 11 && w["2026-10-27"] > 6)
  assert.deepEqual(A.waterTemperatures([{ date: "2026-10-01", meanC: null }]), {})
})

test("moon phases", () => {
  assert.equal(A.moon("2026-12-24").phase, "full")
  assert.ok(A.moon("2026-12-24").lit > 97)
  assert.equal(A.moon("2027-01-07").phase, "new")
  assert.equal(A.moon("2027-01-01").phase, "waning")
  assert.equal(A.moon("2027-01-14").phase, "waxing")
})

test("weather moves the score, and says why", () => {
  const calm = span("2026-09-01", 30, 14)
  const with_ = more => { const d = calm.map(x => ({ ...x })); Object.assign(d[29], more); return last(d).fish }
  const base = with_({})
  assert.ok(reasons(base.carp).includes("pressureSteady"))
  const jump = with_({ pressure: 1003 })
  assert.ok(reasons(jump.carp).includes("pressureJump") && jump.carp.score < base.carp.score && jump.pike.score < base.pike.score)
  assert.ok(reasons(with_({ pressure: 1009 }).pike).includes("pressureFall"))
  assert.ok(with_({ wind: 25, pressure: 1003 }).pike.score > jump.pike.score)
  assert.ok(with_({ wind: 55 }).pike.score < base.pike.score)
  assert.ok(with_({ rain: 20 }).carp.score < base.carp.score)
  const cold = with_({ meanC: 8 })
  assert.ok(reasons(cold.crucian).includes("cooling") && !reasons(cold.pike).includes("cooling"))
})

test("a rough day counts only the water and the moon", () => {
  const { fish } = last(span("2026-12-10", 29, 5, { rough: true, wind: 90, rain: 90 })) // 7 January, new moon
  assert.deepEqual(reasons(fish.pike), ["moon"])
  assert.deepEqual(reasons(fish.carp), [])
})

test("bans: pike, spring, wintering pits", () => {
  const on = (date, place = LVIV) => A.rules(date, place)
  assert.deepEqual(["02-14", "02-15", "03-31", "04-01"].map(d => on("2027-" + d).pike), [false, true, true, false])
  assert.deepEqual(["03-31", "04-01", "06-30", "07-01"].map(d => on("2027-" + d).spring), [false, true, true, false])
  assert.deepEqual(["10-31", "11-01", "12-31", "03-31", "04-01"].map(d => on("2026-" + d).winter), [false, true, true, true, false])
  assert.equal(on("2027-04-10", { country: "UA", latitude: 46.5, longitude: 30.7 }).spring, false)
  assert.equal(on("2027-03-01", { country: "PL", latitude: 50, longitude: 23 }).pike, false)
  const march = last(span("2027-02-01", 40, 6)).fish
  assert.ok(march.pike.banned && !march.perch.banned)
})

test("scores stay within 0-100 and nothing breaks without data", () => {
  for (const fish of A.FISH) for (let water = 0; water <= 35; water++) {
    const s = A.bite(fish, { date: "2027-01-07", pressure: 1015, wind: 20, rain: 1, meanC: water }, [{ pressure: 1015 }], water).score
    assert.ok(s >= 0 && s <= 100)
  }
  const day = A.calendar([{ date: "2027-01-07", meanC: null }], null)["2027-01-07"]
  assert.equal(day.water, null)
  assert.equal(day.fish.pike, null)
})
