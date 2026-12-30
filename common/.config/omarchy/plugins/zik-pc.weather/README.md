# Weather and Fishing for Omarchy

Ten days of weather in the Omarchy bar, an outlook for 30 days, and a bite calendar for crucian carp, common carp, perch and pike.

![The panel with 30 days open](preview.png)

- **In the bar:** the sky and the temperature now.
- **Click:** ten days with the high, the low and the rain, and how each fish is likely to bite.
- **30 days:** the button, or the down key, opens days 11 to 30. They are an estimate, and the card says so.
- **Point at anything:** a day tells its rain, wind, pressure, water and moon. A fish tells its score and what raised (+) or lowered (−) it.
- **Bans:** a day when pike may not be caught shows ✕. Spawning and wintering-pit rules appear under the table while they apply.
- **Click the city, or press Enter:** choose another place.

It follows your Omarchy theme and language. English and Ukrainian are included.

## Install

It needs Omarchy 4.6 or newer. The plugin lives inside [omarchy-config](https://github.com/z1k01ff/omarchy-config), so copy its folder:

```bash
git clone https://github.com/z1k01ff/omarchy-config.git /tmp/omarchy-config
cp -r /tmp/omarchy-config/common/.config/omarchy/plugins/zik-pc.weather ~/.config/omarchy/plugins/
omarchy bar put zik-pc.weather --section centerEnd
```

## Where the forecast comes from

[Open-Meteo](https://open-meteo.com), free and without a key. The card averages three models: ICON (Germany), and IFS and the AI model AIFS (both ECMWF, Europe).

They were picked by checking a year of past forecasts for Lviv against what the weather station there (WMO 33393) measured: about 2,700 readings from January to December 2026. This is the average error of the temperature, in °C:

| Days ahead | **This mix** | AIFS | ICON | IFS | Open-Meteo's default | UK Met Office | GFS (USA) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | **1.27** | 1.36 | 1.39 | 1.44 | 1.72 | 1.83 | 1.81 |
| 3 | **1.48** | 1.55 | 1.68 | 1.71 | 1.71 | 2.07 | 2.14 |
| 5 | **1.79** | 1.91 | 2.14 | 2.14 | 2.15 | 2.56 | 2.66 |
| 7 | **2.46** | 2.52 | – | 2.94 | 2.93 | – | 3.24 |

- Google's WeatherNext 2 and NOAA's AI models were tried too. Adding them made no steady difference.
- Yr.no was not tested separately. Open-Meteo's version of its forecast matched IFS from the second day on.
- "Now" comes from ICON, which was closest for the current hour: 1.16° off, against 1.46° for the default.
- ICON ends after about a week, so days 8 to 10 rest on two models. Past forecasts that old are not archived, so their error is unknown.
- Rain was not checked: the station's data had no rain measurements.

In another place a different mix may be better. The models are listed at the top of `Forecast.js`.

**Days 11 to 30** come from ECMWF's EC46, which runs the same month 51 times. The card shows the average, the span that 8 runs out of 10 fall in, and the share of runs with at least 1 mm of rain or snow. No one can tell the weather of a single day that far ahead. Read it as "warmer or colder than usual".

If Open-Meteo does not answer, the card shows up to three days from wttr.in.

## How the bite is worked out

It is an estimate from the rules below, **not a measurement**. It has not been checked against real catches, and it knows nothing about your lake. The numbers are this plugin's own choice, guided by common fishing experience and the studies linked here.

**1. Water temperature.** Nobody publishes it for ponds, so it is worked out from the air: each day the water moves one seventh of the way to the day's average air temperature, plus up to 3° for the summer sun. It never drops below 1°.

**2. Appetite at that temperature**, from 0 to 100, with straight lines between the points:

| Fish | Water → appetite |
| --- | --- |
| Crucian carp | 6° → 0, 10° → 30, 14° → 70, 18–25° → 100, 30° → 50 |
| Common carp | 5° → 0, 8° → 15, 12° → 50, 16° → 80, 20–26° → 100, 30° → 50 |
| Perch | 1° → 50, 5° → 65, 9° → 90, 12–18° → 100, 22° → 70, 27° → 30 |
| Pike | 1° → 45, 5° → 70, 8–15° → 100, 19° → 60, 23° → 30, 27° → 10 |

This is what makes winter: both carp all but stop feeding, perch and pike do not.

**3. The day's weather** adds to that or takes from it:

| What | Crucian and common carp | Perch and pike |
| --- | --- | --- |
| Pressure within 4 hPa of yesterday's | +10% | +10% |
| Pressure down by 4 to 10 hPa | – | +10% |
| Pressure changed by 10 hPa or more | −25% | −15% |
| Wind | 8–25 km/h: +5% | 15–40 km/h: +10% |
| Wind over 40 km/h | −20% | −20% |
| 0.5–5 mm of rain, water 12° or warmer | +5% | – |
| More than 10 mm of rain or snow | −15% | −15% |
| 4° colder than the last three days | −20% | – |
| New or full moon, two days either side | – | pike +10%, perch +5% |

**4. The result:** under 15 is no bite, under 40 poor, under 70 fair, and 70 or more good.

Anglers on a German lake caught more pike in the cold, in strong wind and around a new or full moon: [Kuparinen and others, 2010](https://www.agrar.hu-berlin.de/de/institut/departments/dntw/jp_bfm/publ_html/kuparinen-et-al-2010). For the other fish the evidence on the moon is weak, so it counts for little or nothing.

From day 11 on only the water and the moon count, because wind and pressure cannot be known that early. Those bars are paler.

## Fishing bans

| When | What | Where |
| --- | --- | --- |
| 15 February – 31 March | [Pike may not be caught](https://www.kmu.gov.ua/news/derzhrybahentstvo-u-vodoimakh-ukrainy-rozpochynaietsia-nerestova-zaborona-na-vylov-shchuky) | Ukraine |
| From 1 April to 20 May on rivers, 10 June on reservoirs and ponds, 30 June on river side waters | [Spawning](https://nta.ua/strafi_ta_obmezennia_iak_i_de_dozvoleno_loviti_ribu_na_lvivshhini_z_1_kvitnia_80707): from the bank only, outside spawning grounds, two hooks at most | Lviv region |
| 1 November until spawning starts | [No fishing in wintering pits](https://www.kmu.gov.ua/news/derzhrybahentstvo-z-1-lystopada-v-ukraini-zaboroniaietsia-vylov-ryby-u-zymuvalnykh-iamakh) | Ukraine |

The dates are those announced for 2026. Regions can set their own, so check before you go. Outside Ukraine the card shows no bans, and outside the Lviv region no spawning dates.

## What it sends and runs

- Every 15 minutes it asks Open-Meteo and wttr.in for the weather, by `curl`. They get the coordinates, or the city name you typed, and nothing else about you.
- With no city chosen, Omarchy's own `geo.omarchy.org` finds the place from your network address.
- The 30 days are fetched only when you open them, at most once in 3 hours.

## Remove

```bash
omarchy plugin remove zik-pc.weather
```

## Development

```bash
node --test test/
omarchy agent look plugin .
```

`Forecast.js` holds the forecast and `Fishing.js` the bite and the bans, both without QML. To add a language, copy `i18n/en.json` to its Omarchy code, such as `i18n/de.json`, and translate the values.

## License

[MIT](LICENSE). It grew from Omarchy's own weather widget.
