import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "Forecast.js" as Forecast
import "Fishing.js" as Fishing

Panel {
  id: root
  moduleName: "omarchy.weather"
  ipcTarget: "omarchy.weather"
  manageIpc: false

  property var anchorItem: null
  property bool openedFromHotkey: false

  // The bar tracks the widget mounted in its slot — BarWidget.qml — not this
  // nested panel. Everything the bar identifies a panel by has to be that
  // widget: the popout coordinator (and with it the open-panel dot under the
  // pill) compares against `slot.activeItem`, and switchPanelFrom looks the
  // slot up the same way.
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  // Open-Meteo's API answers curl's default User-Agent with 403 Forbidden,
  // which leaves the forecast fetch failing and the bar widget hidden.
  // Identify the caller the way the API asks and the same query answers 200.
  readonly property string openMeteoUserAgent: "omarchy-shell (+https://github.com/omacom/omarchy)"

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function open() {
    openedFromHotkey = false
    expanded = false
    root.controller.show()
    locationFile.reload()
    root.refresh()
  }

  function openFromHotkey() {
    openedFromHotkey = true
    expanded = false
    root.controller.show()
    locationFile.reload()
    root.refresh()
  }

  function close() {
    if (root.editingLocation) root.cancelEditingLocation()
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.openFromHotkey()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  // Parsed wttr.in j1 response. Kept on failure so stale data stays visible.
  property var report: null
  property string reportQuery: ""
  property string forecastRequestQuery: ""
  property var dailyForecastReport: null

  // Configured location, read from the weather.json state file (owned by
  // omarchy-weather-location). The watch makes hand edits take effect live.
  property var configuredLocationState: ({ name: "", latitude: null, longitude: null, country: "" })
  readonly property string configuredLocation: configuredLocationState.name

  // A place saved by name alone (weather.json may hold just "lviv") gets its
  // coordinates from Open-Meteo's geocoder; until then, or if it doesn't know
  // the name, wttr.in finds the place as before.
  property var geocodedPlace: null
  readonly property var placedLocationState: configuredLocationState.latitude === null && geocodedPlace && geocodedPlace.asked === configuredLocation
    ? geocodedPlace.found : configuredLocationState
  onConfiguredLocationStateChanged: geocodeConfigured()

  function geocodeConfigured() {
    if (configuredLocation === "" || configuredLocationState.latitude !== null || placeProc.running) return
    if (geocodedPlace && geocodedPlace.asked === configuredLocation) return
    placeProc.asked = configuredLocation
    placeProc.command = ["curl", "-fsS", "--max-time", "8", "--max-filesize", "200000", "-A", root.openMeteoUserAgent,
      "https://geocoding-api.open-meteo.com/v1/search?name=" + encodeURIComponent(configuredLocation) + "&count=1&language=en&format=json"]
    placeProc.running = true
  }

  // With nothing configured, where geo.omarchy.org places this network, in the
  // same shape. Kept when a later lookup fails.
  property var detectedLocationState: ({ name: "", latitude: null, longitude: null, country: "" })
  property bool detectingLocation: false
  readonly property bool autoLocation: Model.isAutoLocation(configuredLocationState)
  onAutoLocationChanged: if (autoLocation) detectLocation()

  // The query is the wttr.in path segment (coordinates when known, else the
  // encoded name); empty means wttr.in's own IP auto-detect, used only when
  // geo.omarchy.org could not answer.
  readonly property var locationState: Model.effectiveLocation(placedLocationState, detectedLocationState)
  readonly property string locationQuery: Model.wttrLocationQuery(locationState.name, locationState.latitude, locationState.longitude)

  // Keep the previous report visible while the new location loads. The
  // editor remains open with a spinner, so stale data is never presented
  // under the newly configured location label.
  onLocationQueryChanged: {
    if (savingLocation) savingLocationQueryStarted = true
    forecastRetries = 0
    dailyForecastRetries = 0
    forecastProc.running = false
    dailyForecastProc.running = false
    longProc.running = false
    longReport = null
    Qt.callLater(refresh)
  }

  property FileView locationFile: FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/settings/weather.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.configuredLocationState = Model.parseLocationFile(text())
    onLoadFailed: root.configuredLocationState = Model.parseLocationFile("")
  }

  // The first read can race shell startup (observed sporadically), leaving a
  // stored location unhonored until the next file write. One delayed reload
  // self-corrects; if the first read was fine it's a no-op, since identical
  // state doesn't change locationQuery and so triggers no refetch.
  Timer {
    interval: 1500
    running: true
    onTriggered: locationFile.reload()
  }

  property int forecastRetries: 0
  property int dailyForecastRetries: 0

  // Click-to-edit state for the location label.
  property bool editingLocation: false
  property bool savingLocation: false
  property bool savingLocationQueryStarted: false
  property var locationSuggestions: []
  property int suggestionIndex: 0
  property string geocodePendingQuery: ""
  property string geocodeActiveQuery: ""

  // Shared hero/bar icon state, updated with each successful weather response.
  property string label: ""

  // wttr's current conditions when available; open-meteo's (bundled with the
  // much faster daily forecast fetch) fill the hero while wttr is in flight.
  readonly property bool hasConfiguredCoordinates: !isNaN(parseFloat(String(configuredLocationState.latitude))) && !isNaN(parseFloat(String(configuredLocationState.longitude)))
  readonly property bool hasCoordinates: !isNaN(parseFloat(String(locationState.latitude))) && !isNaN(parseFloat(String(locationState.longitude)))
  readonly property var openMeteoCurrent: Model.openMeteoCurrentCondition(dailyForecastReport)
  readonly property var current: (hasCoordinates && openMeteoCurrent) ? openMeteoCurrent : ((report && report.current_condition && report.current_condition[0]) ? report.current_condition[0] : openMeteoCurrent)
  readonly property var areaInfo: (report && reportQuery === locationQuery && report.nearest_area && report.nearest_area[0]) ? report.nearest_area[0] : null
  // The location's own calendar day, as far as this computer knows it.
  property string today: Qt.formatDate(new Date(), "yyyy-MM-dd")
  readonly property var openMeteoDays: Forecast.forecast(dailyForecastReport, today)
  readonly property var forecastDays: openMeteoDays.length > 0 ? openMeteoDays : Forecast.fromWttr(report, today)

  // ---- Days 11 to 30, fetched only once the card is unfolded.
  property bool expanded: false
  property var longReport: null
  property double longFetchedAt: 0
  property bool longFailed: false
  readonly property var longDays: expanded && openMeteoDays.length > 0
    ? Forecast.longRange(longReport, today, openMeteoDays[openMeteoDays.length - 1].date) : []
  readonly property var calendar: Fishing.calendar(Forecast.allDays(dailyForecastReport).filter(function(day) {
    return openMeteoDays.length > 0 && day.date <= openMeteoDays[openMeteoDays.length - 1].date
  }).concat(longDays), locationState)

  function setExpanded(value) {
    expanded = value
    if (expanded) refreshLong()
  }

  // The ensemble runs once a day, so an answer a few hours old is still current.
  function refreshLong() {
    if (longProc.running || !hasCoordinates) return
    if (longReport && Date.now() - longFetchedAt < 3 * 3600 * 1000) return
    longFailed = false
    longProc.command = ["curl", "-fsS", "--max-time", "20", "--max-filesize", "2000000", "-A", root.openMeteoUserAgent,
      Forecast.longUrl(locationState.latitude, locationState.longitude)]
    longProc.running = true
  }

  // ---- The line under the table: what the pointer is on, else the legend.
  property var pointedDay: null
  property string pointedFish: ""
  readonly property string pointedText: pointedDay ? describe(pointedDay, pointedFish) : ""

  function dayLabel(date) {
    return new Date(date + "T12:00:00").toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "ddd, d MMMM")
  }

  function degrees(celsius) {
    return Model.formatTemp(Forecast.shown(celsius, useImperial), useImperial, Commons.I18n.formatNumber)
  }

  function describe(day, fish) {
    var number = Commons.I18n.formatNumber, bites = calendar[day.date], parts = []
    var water = bites && bites.water !== null ? strings.t("water").arg(degrees(bites.water)) : ""
    if (fish !== "") {
      var bite = bites ? bites.fish[fish] : null
      if (!bite) return ""
      var name = strings.t("fish." + fish)
      if (bite.banned) return strings.t("banned").arg(name).arg(dayLabel(day.date))
      parts = bite.reasons.map(function(reason) { return strings.t("reason." + reason[0]) })
      if (water !== "") parts.unshift(water)
      return strings.t("score").arg(name).arg(dayLabel(day.date)).arg(strings.t("level." + bite.level)).arg(number(bite.score))
        + ": " + parts.join(", ")
    }
    if (day.rain !== null && day.chance !== null) parts.push(strings.t("dayRain").arg(number(day.rain, 1)).arg(number(Math.round(day.chance))))
    else if (day.chance !== null) parts.push(strings.t("dayRainOdds").arg(number(Math.round(day.chance))))
    if (day.wind !== null) parts.push(strings.t("dayWind").arg(windText(Math.round(useImperial ? day.wind * 0.621371 : day.wind))))
    if (day.pressure !== null) parts.push(strings.t("dayPressure").arg(number(Math.round(day.pressure))))
    if (water !== "") parts.push(water)
    if (bites) parts.push(strings.t("moon." + bites.moon.phase))
    return strings.t("dayTitle").arg(dayLabel(day.date)) + " " + parts.join(", ")
  }

  // Bans that touch any of the days on show.
  readonly property string rulesText: {
    var shown = forecastDays.concat(longDays), out = []
    var keys = ["pike", "spring", "winter"]
    for (var k = 0; k < keys.length; k++)
      if (shown.some(function(day) { return calendar[day.date] && calendar[day.date].rules[keys[k]] })) out.push(strings.t("rule." + keys[k]))
    return out.join(" ")
  }
  readonly property string reportCountry: areaInfo && areaInfo.country && areaInfo.country[0] ? areaInfo.country[0].value : ""

  // The country the units follow: the pinned place's own, which weather.json
  // and geo.omarchy.org both carry, so a wttr.in failure cannot flip a foreign
  // location to US units. wttr.in's report answers next, then the locale.
  readonly property string unitCountry: String(locationState.country || "") || reportCountry
  readonly property string unitLocale: Model.measurementLocale(Quickshell.env("LC_ALL"), Quickshell.env("LC_MEASUREMENT"), Quickshell.env("LANG") || Qt.locale().name)

  readonly property bool useImperial: Model.shouldUseImperial(setting("unit", ""), unitLocale, unitCountry)

  // Auto-refresh interval in minutes; clamped to a sane minimum.
  readonly property int refreshMinutes: Math.max(1, parseInt(setting("refreshMinutes", 15), 10) || 15)

  readonly property string reportLocation:  configuredLocation || (autoLocation ? detectedLocationState.name : "") || (areaInfo && areaInfo.areaName && areaInfo.areaName[0] ? areaInfo.areaName[0].value : "")
  readonly property string reportTempNum:   current ? displayNumber(useImperial ? current.temp_F : current.temp_C) : ""
  readonly property string tempUnit:        "°" + (useImperial ? "F" : "C")
  readonly property string reportFeels:     current ? formatTemp(useImperial ? current.FeelsLikeF : current.FeelsLikeC) : ""
  readonly property string reportWind:      current ? windText(useImperial ? current.windspeedMiles : current.windspeedKmph) : ""
  readonly property string reportHumidity:  current ? (displayNumber(current.humidity) + "%") : ""

  // The report's numbers arrive as strings ("13"), and blank when missing.
  function displayNumber(value) {
    if (value === undefined || value === null || value === "") return ""
    return Commons.I18n.formatNumber(value)
  }

  function windText(value) {
    return value === "" ? "" : strings.t(useImperial ? "mph" : "kmh").arg(displayNumber(value))
  }

  function refresh() {
    // Each full refresh cycle gets a fresh retry budget, so an earlier
    // exhausted round (e.g. waking with the network still down) doesn't
    // starve retries for the rest of the session.
    forecastRetries = 0
    dailyForecastRetries = 0
    // Until geo.omarchy.org answers there is nothing to ask for: wait for it
    // rather than have wttr.in look this machine up. Its answer, or its
    // failure, refreshes again.
    if (detectingLocation && locationQuery === "") return
    startForecast()
    // With coordinates this fetches open-meteo right away — no need to wait
    // for the slow wttr response. Without them it's a no-op until wttr
    // reports the area.
    refreshDailyForecast(null)
  }

  function detectLocation() {
    if (locationProc.running) return
    detectingLocation = true
    locationProc.running = true
  }

  function refreshDailyForecast(sourceReport) {
    if (dailyForecastProc.running) return

    var lat = parseFloat(String(root.locationState.latitude))
    var lon = parseFloat(String(root.locationState.longitude))
    if (isNaN(lat) || isNaN(lon)) {
      var area = sourceReport && sourceReport.nearest_area && sourceReport.nearest_area[0] ? sourceReport.nearest_area[0] : root.areaInfo
      if (!area) return
      lat = parseFloat(String(area.latitude || ""))
      lon = parseFloat(String(area.longitude || ""))
    }
    if (isNaN(lat) || isNaN(lon)) return

    dailyForecastProc.command = ["curl", "-fsS", "--max-time", "10", "--max-filesize", "1000000", "-A", root.openMeteoUserAgent,
      Forecast.dailyUrl(lat, lon)]
    dailyForecastProc.running = true
  }

  // ---- Location editing. Clicking the location label swaps it for a search
  //      field; picking a geocoded suggestion persists name + coordinates to
  //      the module's shell.json entry. An empty commit returns to auto.
  // The search field lives in the panel's lazily built content.
  function locationInput() {
    return panel.loadedContent ? panel.loadedContent.locationField : null
  }

  function startEditingLocation() {
    editingLocation = true
    savingLocation = false
    savingLocationQueryStarted = false
    locationSuggestions = []
    suggestionIndex = 0
    Qt.callLater(function() {
      var locationField = root.locationInput()
      if (!locationField) return
      locationField.text = root.configuredLocation
      locationField.selectAll()
      locationField.forceActiveFocus()
    })
  }

  function cancelEditingLocation() {
    editingLocation = false
    savingLocation = false
    savingLocationQueryStarted = false
    locationSuggestions = []
    geocodeDebounce.stop()
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
  }

  function commitLocation() {
    var locationField = root.locationInput()
    if (!locationField) return
    var location = Model.locationCommit(locationField.text, locationSuggestions, suggestionIndex)
    if (location.name === "") {
      clearLocation()
      return
    }
    savingLocation = true
    savingLocationQueryStarted = false
    configuredLocationState = {
      name: location.name,
      latitude: location.latitude,
      longitude: location.longitude,
      country: location.country || ""
    }
    persistLocation(location.name, location.latitude, location.longitude, location.country)
  }

  function clearLocation() {
    persistLocation("", null, null)
    cancelEditingLocation()
  }

  function pickSuggestion(suggestion) {
    if (!suggestion) return
    savingLocation = true
    savingLocationQueryStarted = false
    configuredLocationState = {
      name: suggestion.name,
      latitude: suggestion.latitude,
      longitude: suggestion.longitude,
      country: suggestion.country || ""
    }
    persistLocation(suggestion.name, suggestion.latitude, suggestion.longitude, suggestion.country)
  }

  function finishSavingLocation() {
    if (savingLocation && savingLocationQueryStarted) cancelEditingLocation()
  }

  // The country rides along so the panel can pick units from the place itself
  // rather than whichever provider happens to answer first.
  function persistLocation(name, latitude, longitude, country) {
    var args = ["omarchy-weather-location"]
    if (name && latitude !== null && longitude !== null)
      args = args.concat(["--set", name, latitude + "," + longitude])
    else if (name)
      args = args.concat(["--set", name])
    else
      args.push("--clear")
    if (name && country) args = args.concat(["--country", country])

    locationSaveProc.command = args
    locationSaveProc.running = true
  }

  // Debounced geocoding. Only one curl runs at a time; if the query moved on
  // while a fetch was in flight, the latest query is fetched right after.
  function requestGeocode() {
    var locationField = root.locationInput()
    var query = locationField ? locationField.text.trim() : ""
    if (query.length < 2) {
      locationSuggestions = []
      return
    }
    geocodePendingQuery = query
    if (!geocodeProc.running) startGeocode()
  }

  function startGeocode() {
    geocodeActiveQuery = geocodePendingQuery
    geocodeProc.command = ["curl", "-fsS", "--max-time", "5", "-A", root.openMeteoUserAgent,
      "https://geocoding-api.open-meteo.com/v1/search?name=" + encodeURIComponent(geocodeActiveQuery) + "&count=5&language=en&format=json"]
    geocodeProc.running = true
  }

  function formatTemp(value) {
    return Model.formatTemp(value, useImperial, Commons.I18n.formatNumber)
  }

  function startForecast() {
    if (forecastProc.running) return
    forecastRequestQuery = locationQuery
    forecastProc.running = true
  }

  Process {
    id: forecastProc
    command: ["curl", "-fsS", "--max-time", "10", "https://wttr.in/" + root.forecastRequestQuery + "?format=j1"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.forecastRequestQuery !== root.locationQuery) {
          Qt.callLater(root.startForecast)
          return
        }
        var raw = String(text || "").trim()
        if (!raw) {
          root.scheduleForecastRetry()
          return
        }
        try {
          var parsed = JSON.parse(raw)
          root.report = parsed
          root.reportQuery = root.forecastRequestQuery
          if (!root.hasConfiguredCoordinates)
            root.label = Model.provisionalCurrentIcon(parsed.current_condition && parsed.current_condition[0], root.label)
          root.forecastRetries = 0
          if (Model.weatherResponseCompletesSave(root.hasConfiguredCoordinates, "wttr"))
            root.finishSavingLocation()
          // Known coordinates already drove the fast open-meteo fetch from
          // refresh(); only a name, or wttr's own IP lookup, needs the area
          // wttr reported.
          if (!root.hasCoordinates)
            root.refreshDailyForecast(parsed)
        } catch (e) {
          // Keep last-good report visible, but try again shortly.
          root.scheduleForecastRetry()
        }
      }
    }
  }

  // wttr.in can be slow or flaky, especially for a location it hasn't
  // cached yet. Retry a few times before leaving it to the refresh timer.
  function scheduleForecastRetry() {
    if (forecastRetries >= 3) return
    forecastRetries++
    forecastRetryTimer.restart()
  }

  Timer {
    id: forecastRetryTimer
    interval: 2500
    onTriggered: root.startForecast()
  }

  // With configured coordinates this fetch is the only thing that updates the
  // bar icon, so a dropped response (e.g. waking before the network is back)
  // must retry rather than wait out the refresh timer with a stale icon.
  function scheduleDailyForecastRetry() {
    if (dailyForecastRetries >= 3) return
    dailyForecastRetries++
    dailyForecastRetryTimer.restart()
  }

  Timer {
    id: dailyForecastRetryTimer
    interval: 2500
    onTriggered: root.refreshDailyForecast(null)
  }

  Process {
    id: dailyForecastProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "").trim()
        if (!raw) {
          root.scheduleDailyForecastRetry()
          return
        }
        try {
          var parsed = JSON.parse(raw)
          var parsedCurrent = Model.openMeteoCurrentCondition(parsed)
          root.today = Qt.formatDate(new Date(), "yyyy-MM-dd")
          root.dailyForecastReport = parsed
          root.label = Model.currentIcon(parsedCurrent, root.label)
          root.dailyForecastRetries = 0
          if (Model.weatherResponseCompletesSave(root.hasConfiguredCoordinates, "open-meteo"))
            root.finishSavingLocation()
        } catch (e) {
          // Keep last-good daily forecast visible, but try again shortly.
          root.scheduleDailyForecastRetry()
        }
      }
    }
  }

  Process {
    id: longProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var parsed = JSON.parse(String(text || ""))
          if (!parsed.daily) throw new Error("no days")
          root.longReport = parsed
          root.longFetchedAt = Date.now()
        } catch (e) {
          // The days already on show stay; unfolding again asks again.
          root.longFailed = true
        }
      }
    }
  }

  Process {
    id: placeProc
    property string asked: ""
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var found = Model.parseGeocodingResults(text)[0]
        if (found) root.geocodedPlace = { asked: placeProc.asked, found: found }
        // The name may have changed while this one was being looked up.
        if (placeProc.asked !== root.configuredLocation) Qt.callLater(root.geocodeConfigured)
      }
    }
  }

  Process {
    id: geocodeProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.locationSuggestions = root.editingLocation ? Model.parseGeocodingResults(text) : []
        root.suggestionIndex = 0
        if (root.geocodePendingQuery !== root.geocodeActiveQuery) Qt.callLater(root.startGeocode)
      }
    }
  }

  Timer {
    id: geocodeDebounce
    interval: 300
    onTriggered: root.requestGeocode()
  }

  Process {
    id: locationSaveProc
    onExited: function(exitCode) {
      if (exitCode !== 0 || !root.savingLocation) return

      // FileView handles changed locations. Explicitly refresh here too so
      // saving the already-active location cannot strand the spinner.
      locationFile.reload()
      if (!root.savingLocationQueryStarted) {
        root.savingLocationQueryStarted = true
        root.forecastRetries = 0
        root.dailyForecastRetries = 0
        forecastProc.running = false
        dailyForecastProc.running = false
        Qt.callLater(root.refresh)
      }
    }
  }

  // Omarchy's own lookup: city and coordinates from Cloudflare's view of
  // this network, in weather.json's shape.
  Process {
    id: locationProc
    command: ["curl", "-fsS", "--max-time", "4", "https://geo.omarchy.org/"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.detectingLocation = false
        var detected = Model.parseLocationFile(text)
        var query = Model.wttrLocationQuery(detected.name, detected.latitude, detected.longitude)
        // A new place changes locationQuery, which refreshes. An unchanged
        // one was already fetched; a failure keeps the last place, or with
        // none falls back to wttr.in's own lookup.
        if (query !== "" && query !== root.locationQuery)
          root.detectedLocationState = detected
        else if (root.locationQuery === "")
          root.refresh()
      }
    }
  }

  // Refetch the moment NetworkManager reports full internet connectivity, so a
  // slow Wi-Fi join at boot or wake doesn't leave the bar empty until the next
  // scheduled refresh. Restarting the timer fetches at once (triggeredOnStart)
  // and counts the next scheduled refresh from there.
  readonly property bool online: Networking.connectivity === NetworkConnectivity.Full
  onOnlineChanged: if (online) refreshTimer.restart()

  Timer {
    id: refreshTimer
    interval: root.refreshMinutes * 60 * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      if (root.autoLocation) root.detectLocation()
      root.geocodeConfigured()
      root.refresh()
    }
  }

  ShellIpc {
    target: root.ipcTarget

    function open(): void { root.openFromHotkey() }
    function close(): void { root.close() }
    function show(): void { root.openFromHotkey() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function edit(): void { root.openFromHotkey(); root.startEditingLocation() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    // Anchor under the widget rather than the middle of the bar, so the
    // popup follows wherever the widget is placed.
    centerOnBar: false
    focusTarget: panel.loadedContent
    // Grow past the stock width when translated labels need it; at a fixed
    // width the stats column overlaps the temperature.
    contentWidth: panel.fittedContentWidth(Math.max(Style.space(480), panel.loadedContent ? panel.loadedContent.neededWidth + panel.verticalContentInset : 0))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias locationField: locationField
      readonly property real neededWidth: Math.ceil(Math.max(
        heroLeft.anchors.leftMargin + heroLeft.implicitWidth + Style.space(28) + heroRight.width + heroRight.anchors.rightMargin,
        tenDays.implicitWidth))
      implicitHeight: weatherColumn.implicitHeight
      anchors.fill: parent
      blocked: root.editingLocation
      onReturnRequested: root.startEditingLocation()
      // Down unfolds the thirty days, up folds them back. On a screen too low
      // for the whole card they scroll it first.
      onMoveRequested: function(dx, dy) {
        var bottom = Math.max(0, weatherScroll.contentHeight - weatherScroll.height)
        if (dy > 0 && !root.expanded) root.setExpanded(true)
        else if (dy > 0) weatherScroll.contentY = Math.min(bottom, weatherScroll.contentY + Style.space(80))
        else if (dy < 0 && weatherScroll.contentY > 0) weatherScroll.contentY = Math.max(0, weatherScroll.contentY - Style.space(80))
        else if (dy < 0) root.setExpanded(false)
      }
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Flickable {
        id: weatherScroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: weatherColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: weatherColumn
          width: weatherScroll.width
          spacing: Style.space(14)

      // ---- Hero row: big icon + temp on the left; location and stats stacked on the right.
      Item {
        width: parent.width
        height: Math.max(heroLeft.height, heroRight.height)

        Row {
          id: heroLeft
          anchors.left: parent.left
          anchors.leftMargin: Style.space(16)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(16)

          Text {
            id: heroIcon
            textFormat: Text.PlainText
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: 5
            text: root.label || "—"
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            // Decorative condition emoji; intentionally larger than the
            // Style.font.* scale's displayLarge (28).
            font.pixelSize: 64
          }

          Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)
            // A reading and its unit ("13 °C") stay in that order in a
            // right-to-left layout too, the way bidi text keeps them.
            LayoutMirroring.enabled: false

            Text {
              id: tempBig
              textFormat: Text.PlainText
              text: root.reportTempNum || "—"
              color: root.bar.foreground
              font.family: root.bar.fontFamily
              // Hero temperature read-out; deliberately oversized, outside
              // the Style.font.* scale.
              font.pixelSize: 56
              font.bold: true
            }
            Text {
              textFormat: Text.PlainText
              text: root.current ? root.tempUnit : ""
              color: root.bar.foreground
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.display
              anchors.top: tempBig.top
              anchors.topMargin: Style.space(10)
            }
          }
        }

        Column {
          id: heroRight
          width: Math.max(Style.space(190), weatherStats.implicitWidth)
          anchors.right: parent.right
          anchors.rightMargin: Style.space(20)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(12)

          Row {
            visible: !root.editingLocation && root.reportLocation !== ""
            spacing: Style.space(6)

            TapHandler {
              onTapped: root.startEditingLocation()
            }
            HoverHandler {
              cursorShape: Qt.PointingHandCursor
            }

            Text {
              text: ""  // nf-fa-map_marker
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.body
              anchors.verticalCenter: parent.verticalCenter
            }
            Text {
              textFormat: Text.PlainText
              text: (root.reportLocation || "").toUpperCase()
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.body
              font.letterSpacing: 1
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          TextField {
            id: locationField
            visible: root.editingLocation
            width: parent.width
            trailingPadding: locationEditActions.width + Style.space(8)
            enabled: !root.savingLocation
            placeholderText: Commons.I18n.t("weather.searchCity")
            foreground: root.bar.foreground
            font.family: root.bar.fontFamily

            onTextChanged: if (root.editingLocation && !root.savingLocation) geocodeDebounce.restart()

            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Escape) {
                root.cancelEditingLocation()
                event.accepted = true
              } else if (event.key === Qt.Key_Down) {
                if (root.suggestionIndex < root.locationSuggestions.length - 1) root.suggestionIndex++
                event.accepted = true
              } else if (event.key === Qt.Key_Up) {
                if (root.suggestionIndex > 0) root.suggestionIndex--
                event.accepted = true
              } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                root.commitLocation()
                event.accepted = true
              }
            }

            // Reset a saved city back to IP auto-detect or cancel editing
            // without changing it. While a committed location is loading, the
            // spinner occupies the same box.
            Row {
              id: locationEditActions
              visible: !root.savingLocation
              anchors.right: parent.right
              anchors.rightMargin: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)

              PanelActionButton {
                visible: root.configuredLocation !== ""
                iconText: "󰆤"
                tooltipText: Commons.I18n.t("weather.useAutoLocation")
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                onClicked: root.clearLocation()
              }

              PanelActionButton {
                iconText: "✕"
                fontSize: Style.font.bodySmall
                tooltipText: Commons.I18n.t("common.cancel")
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                onClicked: root.cancelEditingLocation()
              }
            }

            Text {
              visible: root.savingLocation
              textFormat: Text.PlainText
              anchors.centerIn: locationEditActions
              text: "󰦖"
              font.family: root.bar.fontFamily
              color: Qt.darker(root.bar.foreground, 1.4)
              font.pixelSize: Style.font.bodySmall

              RotationAnimator on rotation {
                running: root.savingLocation && !Style.reduceMotion
                from: 0; to: 360
                duration: Style.duration(800)
                loops: Animation.Infinite
              }
            }
          }

          Row {
            id: weatherStats
            visible: !!root.current
            spacing: Style.space(36)

            Column {
              spacing: Style.space(5)
              Text {
                text: Commons.I18n.t("weather.feels")
                textFormat: Text.PlainText
                color: Qt.darker(root.bar.foreground, 1.5)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: 1
              }
              Text {
                textFormat: Text.PlainText
                text: root.reportFeels
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.title
              }
            }

            Column {
              spacing: Style.space(5)
              Text {
                text: Commons.I18n.t("weather.wind")
                textFormat: Text.PlainText
                color: Qt.darker(root.bar.foreground, 1.5)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: 1
              }
              Text {
                textFormat: Text.PlainText
                text: root.reportWind
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.title
              }
            }

            Column {
              spacing: Style.space(5)
              Text {
                text: Commons.I18n.t("weather.humid")
                textFormat: Text.PlainText
                color: Qt.darker(root.bar.foreground, 1.5)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: 1
              }
              Text {
                textFormat: Text.PlainText
                text: root.reportHumidity
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.title
              }
            }
          }
        }
      }

      // ---- Geocoding suggestions while the location is being edited.
      Column {
        visible: root.editingLocation && !root.savingLocation && root.locationSuggestions.length > 0
        width: parent.width
        spacing: 0

        Repeater {
          model: root.locationSuggestions

          Rectangle {
            required property var modelData
            required property int index
            width: parent.width
            height: suggestionRow.implicitHeight + Style.space(12)
            radius: Style.cornerRadius
            color: index === root.suggestionIndex ? Style.hoverFillFor(root.bar.foreground, Commons.Color.accent) : "transparent"

            Row {
              id: suggestionRow
              anchors.left: parent.left
              anchors.leftMargin: Style.space(16)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(8)

              Text {
                textFormat: Text.PlainText
                text: modelData.name
                color: index === root.suggestionIndex ? Style.hoverStateColor(root.bar.foreground, Commons.Color.accent) : root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.body
              }
              Text {
                textFormat: Text.PlainText
                visible: text !== ""
                text: modelData.description
                color: Qt.darker(root.bar.foreground, 1.5)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.bodySmall
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onPositionChanged: root.suggestionIndex = index
              onClicked: root.pickSuggestion(modelData)
            }
          }
        }
      }

      Text {
        visible: !root.current
        text: Commons.I18n.t("weather.fetching")
        textFormat: Text.PlainText
        color: Qt.darker(root.bar.foreground, 1.5)
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.italic: true
      }

      // ---- Divider between current conditions and forecast.
      Rectangle {
        visible: root.forecastDays.length > 0
        width: parent.width
        height: Style.spacing.hairline
        color: root.bar.foreground
        opacity: 0.12
      }

      // ---- Ten days of forecast, with the bite of each fish below.
      DayStrip {
        id: tenDays
        visible: root.forecastDays.length > 0
        anchors.horizontalCenter: parent.horizontalCenter
        days: root.forecastDays
        calendar: root.calendar
        imperial: root.useImperial
        catalog: strings
        today: root.today
        foreground: root.bar.foreground
        fontFamily: root.bar.fontFamily
        onPointed: function(day, fish) { root.pointedDay = day; root.pointedFish = fish }
        onUnpointed: root.pointedDay = null
      }

      // ---- Days 11 to 30: an estimate, and it says so.
      Note {
        visible: root.expanded
        text: root.longDays.length > 0 ? strings.t("longNote")
          : root.longFailed || !root.hasCoordinates ? strings.t("longFailed") : strings.t("longLoading")
      }

      Repeater {
        model: root.longDays.length > 0 ? [root.longDays.slice(0, 10), root.longDays.slice(10)] : []

        DayStrip {
          required property var modelData
          x: tenDays.x
          days: modelData
          calendar: root.calendar
          imperial: root.useImperial
          catalog: strings
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
          onPointed: function(day, fish) { root.pointedDay = day; root.pointedFish = fish }
          onUnpointed: root.pointedDay = null
        }
      }

      Rectangle {
        visible: root.forecastDays.length > 0
        width: parent.width
        height: Style.spacing.hairline
        color: root.bar.foreground
        opacity: 0.12
      }

      // ---- Legend, or what the pointer is on; and the button for 30 days.
      Item {
        visible: root.forecastDays.length > 0
        width: parent.width
        height: Math.max(longButton.height, Style.space(34))

        Row {
          visible: root.pointedText === ""
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(10)

          Note { width: implicitWidth; text: strings.t("legendTitle") }
          Repeater {
            model: [1, 2, 3]
            Row {
              required property int modelData
              spacing: Style.space(5)
              BiteBars {
                anchors.verticalCenter: parent.verticalCenter
                level: parent.modelData
                foreground: root.bar.foreground
              }
              Note { width: implicitWidth; text: strings.t("level." + parent.modelData) }
            }
          }
        }

        Note {
          visible: root.pointedText !== ""
          anchors.left: parent.left
          anchors.right: longButton.left
          anchors.rightMargin: Style.space(12)
          anchors.verticalCenter: parent.verticalCenter
          maximumLineCount: 2
          elide: Text.ElideRight
          text: root.pointedText
          color: root.bar.foreground
        }

        Button {
          id: longButton
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          bordered: true
          enabled: root.hasCoordinates
          text: strings.t(root.expanded ? "showShort" : "showLong")
          iconText: root.expanded ? "󰅃" : "󰅀"
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
          onClicked: root.setExpanded(!root.expanded)
        }
      }

      Note {
        visible: root.rulesText !== "" && root.forecastDays.length > 0
        text: root.rulesText
      }
    }
  }
  }
  }

  component Note: Text {
    width: parent ? parent.width : 0
    textFormat: Text.PlainText
    wrapMode: Text.WordWrap
    color: Qt.darker(root.bar.foreground, 1.4)
    font.family: root.bar.fontFamily
    font.pixelSize: Style.font.bodySmall
  }
}
