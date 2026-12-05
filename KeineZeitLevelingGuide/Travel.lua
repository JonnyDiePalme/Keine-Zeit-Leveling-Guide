local ADDON, ns = ...
local TR = ns.TR

-- Reisen mit Schiff und Zeppelin
-- Feste Verbindungen (Hafen und Turm Positionen), Fahrzeit und Takt.
-- Wenn NauticusClassic geladen ist und den Takt kennt, nehmen wir die echte Abfahrtszeit,
-- sonst rechnen wir mit der mittleren Wartezeit (halber Takt).

local LOAD = 15 -- Ladebildschirm, ein und aussteigen

-- id = Nauticus Nummer, pa/pb = Nauticus Plattform auf Seite a/b
-- Koordinaten nil = unbekannt, werden ueber Hafen NPCs gesucht oder beim ersten Mitfahren gelernt
local LINKS = {
  { id = 1,  kind = TR"Zeppelin", a = { 1411, 0.509, 0.139, "Orgrimmar" }, b = { 1420, 0.607, 0.588, TR"Unterstadt" }, pa = 1, pb = 2, rtt = 356.3, faction = "Horde" },
  { id = 2,  kind = TR"Zeppelin", a = { 1411, 0.506, 0.126, "Orgrimmar" }, b = { 1434, 0.316, 0.291, TR"Grom'gol" }, pa = 1, pb = 2, rtt = 303.5, faction = "Horde" },
  { id = 3,  kind = TR"Zeppelin", a = { 1420, 0.619, 0.592, TR"Unterstadt" }, b = { 1434, 0.316, 0.291, TR"Grom'gol" }, pa = 1, pb = 2, rtt = 335.3, faction = "Horde" },
  { id = 4,  kind = TR"Schiff",   a = { 1413, 0.637, 0.386, ns.EN and "Ratchet" or "Ratschet" }, b = { 1434, 0.259, 0.731, TR"Beutebucht" }, pa = 1, pb = 2, rtt = 350.8 },
  -- 1.5.00102 (A504 1 und 3, S Log 02.12. 20:00): Steg Positionen fehlten (keine Steg Punkte in Ka Punkte.lua fuer 1446 und 2548,
  -- nichts gelernt), darum war die Linie fuer Navi und Abfahrt Anzeige unsichtbar. Werte aus der Fahrt im Log (Abfahrt Tanaris,
  -- erster Ort nach dem Laden in den Flusslanden)
  { id = 14, kind = TR"Schiff",   a = { 2548, 0.828, 0.521, TR"Powderfuse Port" }, b = { 1446, 0.685, 0.231, TR"Steamwheedle Port" }, pa = 1, pb = 2, rtt = 271.4 },
  -- Zephras Isle (Forever, Skyborne): Himmelsschiff laut Questtext der letzten Startquest. Steg Positionen unbekannt,
  -- 5. und 6. Feld = Schaetzung (Questgeber auf Zephras, Abgabe NPC am Ziel), bis der Steg gelernt ist
  { id = 12, kind = TR"Himmelsschiff", a = { 2521, nil, nil, "Zephras", 0.5915, 0.7973 }, b = { 1412, nil, nil, "Mulgore", 0.334, 0.225 }, pa = 1, pb = 2, rtt = 347, faction = "Horde" },
  -- 1.5.00030 (A231): Nauticus Linie 13 (High Order Dock, Zephras Isle zu Dalaran City), Umlauf 353 s laut Nauticus Messung
  -- (Zephras nach Dalaran 186 s, zurueck 167 s, gemessen, geprueft). Vorher eigene id "zephA" ohne Nauticus Takt
  { id = 13, kind = TR"Himmelsschiff", a = { 2521, nil, nil, "Zephras", 0.6659, 0.7991 }, b = { 1416, nil, nil, "Dalaran", 0.1224, 0.5654 }, pa = 1, pb = 2, rtt = 353, faction = "Alliance" },
  -- 1.5.00041r (A383, S 21:10): Allianz Portal in Dalaran (Violette Zitadelle nahe Dock) nach Sturmwind (Magierturm). Nur Hinweg
  -- (das Portal Sturmwind nach Dalaran fehlt auf Live), darum oneway. Koordinaten ungefaehr, kein Takt (rtt 0), Ride = Laden
  { id = "dalsw", kind = TR"Portal", a = { 1416, 0.125, 0.518, "Dalaran" }, b = { 1453, 0.396, 0.796, TR"Sturmwind" }, rtt = 0, ride = 5, oneway = true, faction = "Alliance" },
  -- Allianz (Forever: das Menethil Schiff faehrt ueber Suederstade nach Auberdine)
  { id = 5,  kind = TR"Schiff", a = { 1437, 0.046, 0.571, "Menethil" }, b = { 1439, 0.324, 0.438, "Auberdine" }, pa = 1, pb = 3, rtt = 486.2, faction = "Alliance" },
  { id = 5,  kind = TR"Schiff", a = { 1437, 0.046, 0.571, "Menethil" }, b = { 1424, nil, nil, TR"Süderstade" }, pa = 1, pb = 2, rtt = 486.2, faction = "Alliance" },
  { id = 5,  kind = TR"Schiff", a = { 1424, nil, nil, TR"Süderstade" }, b = { 1439, 0.324, 0.438, "Auberdine" }, pa = 2, pb = 3, rtt = 486.2, faction = "Alliance" },
  { id = 6,  kind = TR"Schiff", a = { 1437, 0.050, 0.635, "Menethil" }, b = { 1445, 0.716, 0.564, "Theramore" }, pa = 1, pb = 2, rtt = 329.3, faction = "Alliance" },
  { id = 7,  kind = TR"Schiff", a = { 1438, 0.553, 0.930, TR"Rut'theran" }, b = { 1439, 0.332, 0.403, "Auberdine" }, pa = 1, pb = 2, rtt = 316.3, faction = "Alliance" },
  { id = 11, kind = TR"Schiff", a = { 1453, nil, nil, TR"Sturmwind Hafen" }, b = { 1439, nil, nil, "Auberdine" }, pa = 1, pb = 2, rtt = 246.5, faction = "Alliance" },
  -- 17.9: Tiefenbahn Sturmwind und Eisenschmiede (Nauticus 9 Nord und 10 Sued, Takt 143 s, Fahrt 60 s).
  -- Eingaenge wie bei Questie (Zwergenviertel und Tueftlerstadt). Gleicher Kontinent: zaehlt nur, wenn sie schneller ist als laufen
  { id = 9,  kind = TR"Tiefenbahn", a = { 1453, 0.7198, 0.2761, TR"Sturmwind" }, b = { 1455, 0.841, 0.531, TR"Eisenschmiede" }, pa = 1, pb = 2, rtt = 143.3, ride = 60, faction = "Alliance", tram = true },
  { id = 10, kind = TR"Tiefenbahn", a = { 1453, 0.7198, 0.2761, TR"Sturmwind" }, b = { 1455, 0.841, 0.531, TR"Eisenschmiede" }, pa = 1, pb = 2, rtt = 143.3, ride = 60, faction = "Alliance", tram = true },
}
ns.travelLinks = LINKS
for i, l in ipairs(LINKS) do l.idx = i end
local function MyFaction() return UnitFactionGroup and UnitFactionGroup("player") or "Horde" end
-- 1.5.00105 (A504 2, S Ja 03.12.): nach Ja im Popup Gegenfraktion (Navi.lua) darf das Navi bis zum naechsten Wegpunkt auch
-- Schiffe und Zeppeline der anderen Fraktion nehmen (keine Tiefenbahn, keine Portale). Ohne Ja genau wie vorher
local function Usable(l)
  if not l.faction or l.faction == MyFaction() then return true end
  return ns.navGegen and not l.tram and not l.oneway and true or false
end

------------------------------------------------------------
-- Positionen
------------------------------------------------------------
local function World(map, x, y)
  if ns.MapWorld then return ns.MapWorld(map, x, y) end
  if not (map and x and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return end
  local ok, cont, w = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
  if not ok or not w then return end
  local wx, wy = w:GetXY()
  return cont, wx, wy
end

-- Hafen NPCs (aus dem Questie Index in Services.lua)
ns.dockNpcs = ns.dockNpcs or {}

-- Zonen, fuer die wir noch keine Hafen Position haben
function ns.TravelNeedDocks()
  local need
  for _, l in ipairs(LINKS) do
    for _, e in ipairs(Usable(l) and { l.a, l.b } or {}) do
      if not e[2] then need = need or {}; need[e[1]] = true end
    end
  end
  return need
end

local epCache = {}
local cacheRev = 0
-- 1.4l (K 11:15, Pr 16:05: Nauticus Linie 14 Powderfuse Port nach Steamwheedle Port): Steg ohne feste Koordinaten aus
-- Ka Punkte.lua (Art s Steg, z Turm, ziel_ui = Karte der anderen Seite), wenn nichts gelernt ist. Allgemein fuer jede Linie
local function PunktSteg(map, other)
  local P = rawget(_G, "FWW_AUTO_PUNKTE")
  local F = type(P) == "table" and type(P.forever) == "table" and P.forever
  local best
  for _, p in ipairs(F and F[map] or {}) do
    if type(p) == "table" and (p[3] == "s" or p[3] == "z") and p[1] and p[2] then
      if other and p[6] == other then return p[1], p[2] end
      best = best or p
    end
  end
  if best then return best[1], best[2] end
end
local function Endpoint(e, other)
  local c = epCache[e]
  if c and c.rev == cacheRev then return c.ok and c or nil end
  local map, x, y = e[1], e[2], e[3]
  if not x then
    local learned = ns.db and ns.db.docks and ns.db.docks[map]
    local px, py = PunktSteg(map, other)
    if learned then x, y = learned[1], learned[2]
    elseif px then x, y = px, py
    else
      local d = ns.dockNpcs[map] and ns.dockNpcs[map][1]
      if d then x, y = d[1], d[2]
      elseif e[5] then x, y = e[5], e[6] end -- Schaetzung
    end
  end
  local cont, wx, wy = World(map, x, y)
  c = { rev = cacheRev, ok = cont ~= nil, map = map, x = x, y = y, cont = cont, wx = wx, wy = wy, name = e[4] }
  epCache[e] = c
  return c.ok and c or nil
end
function ns.TravelResetCache() cacheRev = cacheRev + 1 end
ns.TravelEndpoint = Endpoint

-- 19.18 (Sascha: "viele springen vom Zeppelin, von unterschiedlichsten Stellen"): liegt eine Stelle beim Steg oder beim
-- Zeppelin Turm (r Yards, ohne Tiefenbahn)? Wer dort vom Deck oder vom Turm springt, faellt nicht von einer Klippe.
function ns.NearDock(map, x, y, r)
  if not (map and x and y and ns.WorldDist) then return false end
  r = r or 60
  for _, l in ipairs(LINKS) do
    if not l.tram then
      for _, e in ipairs({ l.a, l.b }) do
        local ep = Endpoint(e)
        if ep and ep.x then
          local d = ns.WorldDist({ map, x, y }, { ep.map, ep.x, ep.y })
          if d and d < r then return true end
        end
      end
    end
  end
  return false
end

local CONT = { [0] = TR"Östliche Königreiche", [1] = "Kalimdor" }
function ns.ContName(c) return CONT[c] or TR"Insel" end

------------------------------------------------------------
-- Nauticus: echte Abfahrtszeiten
------------------------------------------------------------
local function Naut()
  local n = rawget(_G, "NauticusClassic")
  if type(n) == "table" and type(n.platforms) == "table" and type(n.rtts) == "table" and n.GetKnownCycle then return n end
end

-- Sekunden bis zur naechsten Abfahrt auf Seite side ("a"/"b"), Fahrzeit bis zur anderen Seite
local function NautTimes(l, side)
  local N = Naut()
  if not N then return end
  local id = l.id
  local okH, has = pcall(N.HasKnownCycle, N, id)
  if not (okH and has) then return end
  local plats = N.platforms[id]
  local p = plats and plats[side == "a" and l.pa or l.pb]
  local q = plats and plats[side == "a" and l.pb or l.pa]
  local rtt = N.rtts[id]
  if not (p and p.index and rtt and rtt > 0) then return end
  local okC, since = pcall(N.GetKnownCycle, N, id)
  local okD, off = pcall(N.GetCycleByIndex, N, id, p.index)
  if not (okC and okD and type(since) == "number" and type(off) == "number") then return end
  local cycle = math.fmod(since, rtt)
  local wait = math.fmod(off - cycle, rtt)
  if wait < 0 then wait = wait + rtt end
  -- 1.3v (P105 Punkt 3, S 03:04 "Timer der Schiff Abfahrt stimmt nicht"): rohe Nauticus Werte merken, das Navi schreibt
  -- sie mit der Vorschau ins Log (since = Nauticus GetKnownCycle, off = Zeit der Plattform im Umlauf, rtt = Umlauf)
  -- 1.3za: dazu die Zeit der anderen Plattform (q), um zu sehen, ob Seite a und b vertauscht sind
  local okQ, offQ = false, nil
  if q and q.index then okQ, offQ = pcall(N.GetCycleByIndex, N, id, q.index) end
  ns.lastNautRaw = { id = id, side = side, idx = p.index, since = since, off = off, rtt = rtt, wait = wait, at = GetTime(),
    idxQ = q and q.index, offQ = okQ and type(offQ) == "number" and offQ or nil,
    sync = (type(N.lastSync) == "number" and N.lastSync) or (type(N.syncTime) == "number" and N.syncTime) or nil }
  local ride
  if q and q.index then
    local okA, arr = pcall(N.GetCycleByIndex, N, id, q.index - 1)
    if okA and type(arr) == "number" then
      ride = math.fmod(arr - off, rtt)
      if ride < 0 then ride = ride + rtt end
    end
  end
  return wait, ride, rtt
end

local function Rtt(l)
  local N = Naut()
  local r = N and N.rtts[l.id]
  return (type(r) == "number" and r > 0) and r or l.rtt
end

-- Fahrzeit ohne Warten (Nauticus wenn bekannt, sonst Schaetzung)
local rideCache = {}
local function Ride(l, side)
  local key = (l.idx or l.id) .. side -- die Menethil Verbindungen teilen sich eine id
  local r = rideCache[key]
  if r and GetTime() - r[2] < 60 then return r[1] end
  local _, ride = NautTimes(l, side)
  ride = ride or l.ride or Rtt(l) * 0.42
  rideCache[key] = { ride, GetTime() }
  return ride
end

-- live: wann faehrt das naechste ab (nil wenn Nauticus den Takt nicht kennt)
function ns.TravelDeparts(linkId, side, li)
  -- 1.3zu (P123): dazu Fahrzeit und Umlauf (fuer die Abfahrt bei spaeterer Ankunft)
  if li and LINKS[li] then return NautTimes(LINKS[li], side) end
  -- 1.3zz (Pr 02:33, Block Abfahrten leer am Steg): Navi Abschnitte geben die Verbindung selbst mit
  if type(linkId) == "table" then return NautTimes(linkId, side) end
  for _, l in ipairs(LINKS) do
    if l.id == linkId then
      return NautTimes(l, side)
    end
  end
end

------------------------------------------------------------
-- Kosten fuer die Planung
------------------------------------------------------------
-- Alle Wege von a nach b ueber eine Verbindung: liefert die beste
-- Rueckgabe: Zeit in Sekunden, Abfahrt Endpunkt, Ankunft Endpunkt, Verbindung, Seite
local PATH = 1.2
local function Air(a, e)
  return math.sqrt((a.wx - e.wx) ^ 2 + (a.wy - e.wy) ^ 2) * PATH
end
-- 19.24 (Sascha Teil 1 Punkt 4): Weg zum Flugmeister und zum Steg ueber das Netz wie in der Route (ns.WalkYards)
local function Dist(a, e)
  return (ns.WalkYards and ns.WalkYards(a, e)) or Air(a, e)
end

------------------------------------------------------------
-- Fluege: bekannte Flugpunkte auf dem gleichen Kontinent
------------------------------------------------------------
local FLY_SPEED, FLY_OVER = 32, 25 -- Yards pro Sekunde, Sekunden fuer Reden, Starten, Landen
local FLY = { id = "fly", kind = TR"Flug" }
local fpList, fpRev, fpAt, fpReady = nil, -1, 0, nil
local function FlightPoints()
  -- 1.4zzd (P206 fp): Rev mit der Szenario Liste (ns.KnownFPRev)
  local rev = ns.KnownFPRev and ns.KnownFPRev() or (ns.db and ns.db.knownFPRev or 0)
  -- 1.5.00001 (Pr BER 20:25, M64 Rest: nach dem Login 1 bis 2 Min "0 Flugpunkte im Plan"): die Liste war leer, solange der
  -- Dienste Index noch rechnet, und blieb so 60 s gemerkt. Jetzt gilt die gemerkte Liste nur mit demselben Index Stand
  local ready = ns.svcReady and true or false
  if fpList and fpRev == rev and fpReady == ready and GetTime() - fpAt < 60 then return fpList end
  fpList, fpRev, fpAt, fpReady = {}, rev, GetTime(), ready
  for _, f in ipairs(ns.KnownFlightMasters and ns.KnownFlightMasters() or {}) do
    local c, wx, wy = World(f.map, f.x, f.y)
    if c then table.insert(fpList, { map = f.map, x = f.x, y = f.y, cont = c, wx = wx, wy = wy, name = f.name, id = f.id }) end
  end
  return fpList
end

-- schnellster Flug von a nach b (gleicher Kontinent), nil wenn keiner hilft
local function FlyBest(a, b, speed)
  if ns.db and ns.db.useFlights == false then return end
  if a.cont ~= b.cont then return end
  -- 19.21: die 3 naechsten Flugmeister bei a und bei b probieren (mit den Flugdaten gibt es nicht jede Strecke)
  local ca, cb = {}, {}
  local function Keep(t, f, d)
    t[#t + 1] = { f = f, d = d }
    table.sort(t, function(x, y) return x.d < y.d end)
    if #t > 3 then t[4] = nil end
  end
  for _, f in ipairs(FlightPoints()) do
    if f.cont == a.cont then
      Keep(ca, f, Air(a, f))
      Keep(cb, f, Air(b, f))
    end
  end
  -- die 3 naechsten nach Luftlinie, fuer die dann der echte Weg
  for _, x in ipairs(ca) do x.d = Dist(a, x.f) end
  for _, y in ipairs(cb) do y.d = Dist(b, y.f) end
  local best, bfa, bfb
  for _, x in ipairs(ca) do
    for _, y in ipairs(cb) do
      local fa, fb = x.f, y.f
      if fa ~= fb then
        -- 17.4: gemessene Flugzeit (eigene oder geteilte) zuerst, 19.21: dann die Zeit aus den Spieldaten (Strecke ueber
        -- deine Flugpunkte, mehrere hintereinander), ohne Daten die Schaetzung ueber die Luftlinie
        local air = ns.FlightTime and ns.FlightTime(fa.id, fb.id)
        local tx = (not air) and ns.TaxiTime and ns.TaxiTime(fa.id, fb.id)
        if air or tx ~= false then
          local fly = air or tx or (math.sqrt((fa.wx - fb.wx) ^ 2 + (fa.wy - fb.wy) ^ 2) * 1.15 / FLY_SPEED)
          local t = x.d / speed + fly + FLY_OVER + y.d / speed
          if not best or t < best then best, bfa, bfb = t, fa, fb end
        end
      end
    end
  end
  if not best then return end
  return best, bfa, bfb
end

-- 20.3k (S Test 20.3g Punkt 19b): eigene Teleports (Magier) wie Flug in der Route: nehmen, wenn schneller. Ziel wie im
-- Navi (NaviFlug PORTS, gemessene Ankunft db.naviPortal). Nur mit gelerntem Zauber und Rune der Teleportation
local TELE = { id = "tele", kind = TR"Teleport" }
local TELE_CAST = 10
local TELES = {
  { spell = 3567, fac = "Horde", cont = 1, wx = 1469.85, wy = -4221.52, map = 1454 },
  { spell = 3563, fac = "Horde", cont = 0, wx = 1773.47, wy = 61.12, map = 1458 },
  { spell = 3566, fac = "Horde", cont = 1, wx = -964.98, wy = 283.43, map = 1456 },
  { spell = 3561, fac = "Alliance", cont = 0, wx = -9003.46, wy = 870.03, map = 1453 },
  { spell = 3562, fac = "Alliance", cont = 0, wx = -4613.62, wy = -915.38, map = 1455 },
  { spell = 3565, fac = "Alliance", cont = 1, wx = 9660.81, wy = 2513.64, map = 1457 },
}
local teleCache, teleAt = nil, -99
local function OwnTeles()
  if teleCache and GetTime() - teleAt < 30 then return teleCache end
  teleCache, teleAt = {}, GetTime()
  local fac = UnitFactionGroup and UnitFactionGroup("player")
  local runes = ns.Api.GetItemCount and ns.Api.GetItemCount(17031) or 0
  if runes <= 0 then return teleCache end
  for _, p in ipairs(TELES) do
    local known = p.fac == fac and ((IsPlayerSpell and IsPlayerSpell(p.spell)) or (IsSpellKnown and IsSpellKnown(p.spell)))
    if known then
      local m = ns.db and type(ns.db.naviPortal) == "table" and ns.db.naviPortal[p.spell]
      local node
      if type(m) == "table" and m[1] and m[2] and m[3] then
        local c, wx, wy = World(m[1], m[2], m[3])
        if c then node = { map = m[1], x = m[2], y = m[3], cont = c, wx = wx, wy = wy } end
      end
      if not node and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D then
        local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, p.cont, CreateVector2D(p.wx, p.wy), p.map)
        if ok and pos then
          local x, y = pos:GetXY()
          local c, wx, wy = World(p.map, x, y)
          if c then node = { map = p.map, x = x, y = y, cont = c, wx = wx, wy = wy } end
        end
      end
      if node then
        node.name = (ns.ZoneName and ns.ZoneName(p.map)) or "?"
        node.spell = p.spell -- 20.3o (Log 20.3m M4): Zauber fuer den Klick Knopf unter dem Pfeil
        teleCache[#teleCache + 1] = node
      end
    end
  end
  return teleCache
end

function ns.TravelBest(a, b, speed)
  speed = speed or (ns.PlanSpeed and ns.PlanSpeed()) or ns.speed or 7
  local best, bf, bt, bl, bs
  local ft, ffa, ffb = FlyBest(a, b, speed)
  if ft then best, bf, bt, bl, bs = ft, ffa, ffb, FLY, "a" end
  -- Teleport: am Ort zaubern (Abflug = a), dann vom Ziel der Stadt weiter
  for _, tn in ipairs(OwnTeles()) do
    if tn.cont == b.cont then
      local t = TELE_CAST + LOAD + Dist(b, tn) / speed
      if not best or t < best then
        local from = { map = a.map, x = a.x, y = a.y, cont = a.cont, wx = a.wx, wy = a.wy, name = TR"hier" }
        best, bf, bt, bl, bs = t, from, tn, TELE, "a"
      end
    end
  end
  for _, l in ipairs(LINKS) do
    local ea, eb
    if Usable(l) then ea, eb = Endpoint(l.a, l.b[1]), Endpoint(l.b, l.a[1]) end
    if ea and eb then
      for s = 1, (l.oneway and 1 or 2) do
        local from, to, side = ea, eb, "a"
        if s == 2 then from, to, side = eb, ea, "b" end
        if from.cont == a.cont and to.cont == b.cont then
          local t = Dist(a, from) / speed + Rtt(l) / 2 + Ride(l, side) + LOAD + Dist(b, to) / speed
          if not best or t < best then best, bf, bt, bl, bs = t, from, to, l, side end
        end
      end
    end
  end
  return best, bf, bt, bl, bs
end

-- als Laufstrecke in Yards (fuer Rechnungen, die Strecke durch Tempo teilen)
function ns.TravelYards(a, b, speed)
  speed = speed or ns.speed or 7
  local t = ns.TravelBest(a, b, speed)
  return t and t * speed or nil
end

-- von welchen Kontinenten kommt man wohin
function ns.TravelReach(fromCont)
  local out = { [fromCont] = true }
  local changed = true
  while changed do
    changed = false
    for _, l in ipairs(LINKS) do
      local ea, eb
      if Usable(l) then ea, eb = Endpoint(l.a, l.b[1]), Endpoint(l.b, l.a[1]) end
      if ea and eb then
        if out[ea.cont] and not out[eb.cont] then out[eb.cont] = true; changed = true end
        if not l.oneway and out[eb.cont] and not out[ea.cont] then out[ea.cont] = true; changed = true end
      end
    end
  end
  return out
end

-- 17.9 Tiefenbahn Rattenjagd (Monty, Wunsch Sascha): nur mitnehmen, wenn die Route sowieso mit der Bahn faehrt und
-- das Level passt. Monty steht am Bahnsteig Eisenschmiede (Nipsy laut Questtext am Depot Sturmwind). Questie kennt in
-- der Bahn keine Koordinaten, darum gibt es dort keinen Pfeil: die Schritte sagen genau, wo es ist.
local TRAM_Q = 6661
local function QDone(q)
  local c = Questie and Questie.db and Questie.db.char and Questie.db.char.complete
  if c and c[q] then return true end
  if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
    local ok, v = pcall(C_QuestLog.IsQuestFlaggedCompleted, q)
    if ok and v then return true end
  end
  return false
end
local function QInLog(q)
  if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
    local ok, i = pcall(C_QuestLog.GetLogIndexForQuestID, q)
    if ok and i and i > 0 then return true end
  end
  if GetQuestLogIndexByID then
    local ok, i = pcall(GetQuestLogIndexByID, q)
    if ok and i and i > 0 then return true end
  end
  return false
end
-- Aktionen fuer den Bahn Schritt (vor der Fahrt selbst), dazu Quest Nummer und Quest Level. nil: passt nicht
function ns.TramQuestActs(L, used)
  if used and used[TRAM_Q] then return nil end
  if MyFaction() ~= "Alliance" then return nil end
  local qdb = ns.QDBAccess and ns.QDBAccess()
  if not (qdb and qdb.QueryQuestSingle) then return nil end
  local function Q(k) local ok, v = pcall(qdb.QueryQuestSingle, TRAM_Q, k); if ok then return v end end
  local name = Q("name")
  if not name then return nil end
  local rl, ql = tonumber(Q("requiredLevel")) or 10, tonumber(Q("questLevel")) or 12
  L = math.floor(L or 1)
  if L < rl or L > ql + 3 then return nil end
  if QDone(TRAM_Q) then return nil end
  local acts = {}
  if not QInLog(TRAM_Q) then acts[#acts + 1] = { k = "A", qid = TRAM_Q, quest = name, who = "Monty", tram = true } end
  acts[#acts + 1] = { k = "O", qid = TRAM_Q, quest = name, tram = true }
  acts[#acts + 1] = { k = "T", qid = TRAM_Q, quest = name, who = "Monty", tram = true }
  return acts, TRAM_Q, ql
end
-- in der Tiefenbahn (eigene Karte ohne Position, Instanz 369)
function ns.InTram()
  if not GetInstanceInfo then return false end
  local _, _, _, _, _, _, _, id = GetInstanceInfo()
  return id == 369
end

-- Beschreibung einer Reise: Art, von, nach
function ns.TravelDesc(l, side, from, to)
  if l and l.id == "fly" then return TR"Flug", from and from.name or "?", to and to.name or "?" end
  if l and l.id == "tele" then return TR"Teleport", from and from.name or "?", to and to.name or "?" end
  if l and l.a then
    local f, t = l.a, l.b
    if side == "b" then f, t = l.b, l.a end
    return l.kind, f[4], t[4]
  end
  return ns.TravelText(l.id, side)
end

function ns.TravelText(linkId, side)
  for _, l in ipairs(LINKS) do
    if l.id == linkId then
      local from, to = l.a, l.b
      if side == "b" then from, to = l.b, l.a end
      return l.kind, from[4], to[4], to[1]
    end
  end
end

function ns.HasNauticus() return Naut() ~= nil end

------------------------------------------------------------
-- Haefen lernen: beim Mitfahren merken, wo man eingestiegen und ausgestiegen ist
------------------------------------------------------------
local lastInst, lastTyp, idle, idleSince, lastPos = nil, nil, {}, 0, nil
local arriveMap, arriveUntil -- nach der Ankunft: erster kurzer Halt in der Zone ist der Steg
local function Inst()
  local _, typ, _, _, _, _, _, id = GetInstanceInfo()
  return id, typ
end
-- Ruhestein, Rueckruf oder Portal: dann war der Wechsel keine Fahrt mit Schiff oder Zeppelin
local portedAt = -999
do
  local pf = CreateFrame("Frame")
  ns.RegEv(pf, "UNIT_SPELLCAST_SUCCEEDED")
  pf:SetScript("OnEvent", function(_, _, unit, _, spellID)
    if unit == "player" and (spellID == 8690 or spellID == 556 or spellID == 3567 or spellID == 3566 or spellID == 3563
      or spellID == 3565 or spellID == 3562 or spellID == 3561 or spellID == 18960) then portedAt = GetTime() end
  end)
end

local function Learn(map, x, y)
  if not (ns.db and map and x) then return end
  local need = ns.TravelNeedDocks()
  if not (need and need[map]) then return end
  ns.db.docks = ns.db.docks or {}
  if ns.db.docks[map] then return end
  ns.db.docks[map] = { x, y }
  ns.TravelResetCache()
  ns.Print((TR"Hafen gelernt: %s"):format(ns.ZoneName and ns.ZoneName(map) or tostring(map)))
end

ns.Ticker(1, function()
  if not ns.db then return end
  local map = ns.PlayerMap and ns.PlayerMap()
  local pos = map and C_Map.GetPlayerMapPosition(map, "player")
  if not pos then return end
  local x, y = pos:GetXY()
  if lastPos and lastPos[1] == map and math.abs(lastPos[2] - x) < 0.001 and math.abs(lastPos[3] - y) < 0.001 then
    idleSince = idleSince + 1
    if idleSince >= 5 then idle[map] = { x, y } end -- steht still, z.B. am Steg
    if arriveMap == map and idleSince >= 3 and GetTime() < arriveUntil then
      Learn(map, x, y)
      arriveMap = nil
    end
  else
    idleSince = 0
  end
  lastPos = { map, x, y }
end)

local f = CreateFrame("Frame")
ns.RegEv(f, "PLAYER_ENTERING_WORLD")
f:SetScript("OnEvent", function()
  local inst, typ = Inst()
  local fromMap = lastPos and lastPos[1]
  -- nur zwischen Kontinenten in der offenen Welt (kein Dungeon, keine Tiefenbahn, kein Ruhestein oder Portal)
  local world = (typ == nil or typ == "none") and (lastTyp == nil or lastTyp == "none")
  local ported = GetTime() - portedAt < 60
  -- offene Welt: Kalimdor, Oestliche Koenigreiche und die neuen Forever Inseln (eigene Karten), nur die Tiefenbahn nicht
  local tram = { [369] = true }
  if world and not ported and lastInst and inst and inst ~= lastInst and fromMap and not tram[inst] and not tram[lastInst] then
    -- Kontinent gewechselt: wo wir zuletzt gewartet haben, war der Hafen
    local w = idle[fromMap]
    if w then Learn(fromMap, w[1], w[2]) end
    C_Timer.After(2, function()
      arriveMap = ns.PlayerMap and ns.PlayerMap()
      arriveUntil = GetTime() + 180
    end)
  end
  lastInst, lastTyp = inst, typ
end)

-- Abklingzeit vom Ruhestein messen (Forever kann sie anders haben als Classic)
local hf = CreateFrame("Frame")
ns.RegEv(hf, "UNIT_SPELLCAST_SUCCEEDED")
hf:SetScript("OnEvent", function(_, _, unit, _, spellID)
  if unit ~= "player" then return end
  spellID = ns.Api.Num(spellID)
  -- 1.2i (P68): Ruhestein oder Rueckruf benutzt (fuer das Navi: erst dann ist der Ruhestein Schritt erledigt)
  if spellID == 556 or spellID == 8690 then ns.portUsedAt = GetTime() end
  if spellID == 556 then
    -- Astraler Rueckruf (Schamane): eigene Abklingzeit messen
    C_Timer.After(1, function()
      if not (ns.db and ns.Api.GetSpellCooldown) then return end
      local _, dur = ns.Api.GetSpellCooldown(556)
      if dur and dur > 60 then ns.db.recallCD = dur end
    end)
    return
  end
  if spellID ~= 8690 then return end
  -- selbst merken, wann er benutzt wurde: manche Clients melden die Abklingzeit nicht (Tester: Route wollte den Ruhestein auf Abklingzeit)
  if ns.db then ns.db.hearthUsedAt = time and time() or nil end
  C_Timer.After(1, function()
    if not (ns.db and ns.Api.GetItemCooldown) then return end
    local _, dur = ns.Api.GetItemCooldown(6948)
    if dur and dur > 60 then ns.db.hearthCD = dur end
  end)
end)

-- Ruhestein: wie lange noch Abklingzeit (Sekunden). Vom Spiel und selbst gemerkt, der laengere Wert zaehlt
function ns.HearthLeft()
  local left = 0
  -- 1.2i (P68): Abklingzeit nur ueber ns.Api (geheime Werte werden 0, dann zaehlt die eigene Messung unten)
  if ns.Api.GetItemCooldown then
    local st, dur = ns.Api.GetItemCooldown(6948)
    if st and st > 0 and dur and dur > 1.5 then left = math.max(0, st + dur - GetTime()) end
  end
  local db = ns.db
  local used = db and db.hearthUsedAt
  if used and time then
    local own = used + (db.hearthCD or 3600) - time()
    if own > left then left = own end
  end
  return math.max(0, left)
end

------------------------------------------------------------
-- 1.5.00030 (A221 c und A230, S 08:17): Fahrten erkennen, auch ohne Ladebildschirm (Himmelsschiffe, Fahrten auf einem
-- Kontinent). Merkmal: die Position aendert sich deutlich, das eigene Tempo ist 0 und du bist nicht auf einem Flug.
-- Nur Log Zeilen, das Navi lernt daraus nichts (Verbindungen tragen K und Bau nach Pruefung fest ein):
--   TRANSPORT "Abfahrt gesehen": bei einer bekannten Linie mit der Nauticus Vorhersage (wie weit lag sie daneben)
--   REISE_NEU: jede Fahrt mit Ort A (letzter Stillstand), Ort B (erster Stillstand danach), Dauer und Linie oder unbekannt
------------------------------------------------------------
local FAHRT = { MIN_YD = 8, TICKS = 2, HALT_S = 3, DOCK_YD = 90 }
ns.FAHRT = FAHRT
local fz = { still = 0, roll = 0, eigen = 0 }   -- Zustand: letzter Ort, Stillstand s, letzter eigener Ort (fuss), Fahrt
local function NaechsteLinie(map, x, y)
  if not (ns.WorldDist and map and x) then return end
  local best, bd, bs
  for _, l in ipairs(LINKS) do
    if not l.tram then
      for _, sd in ipairs({ "a", "b" }) do
        local ep = Endpoint(sd == "a" and l.a or l.b, (sd == "a" and l.b or l.a)[1])
        if ep and ep.x then
          local d = ns.WorldDist({ map, x, y }, { ep.map, ep.x, ep.y })
          if d and d < FAHRT.DOCK_YD and (not bd or d < bd) then best, bd, bs = l, d, sd end
        end
      end
    end
  end
  return best, bs, bd
end
local function Fz(n) return n and ("%.3f"):format(n) or "?" end
ns.Ticker(1, function()
  if not (ns.db and ns.TestLog and ns.WorldDist) then return end
  local map = ns.PlayerMap and ns.PlayerMap()
  local pos = map and C_Map.GetPlayerMapPosition(map, "player")
  if not pos then return end
  local x, y = pos:GetXY()
  local P = ns.Plain or function(v) return v end
  -- 1.5.00031 (A250): im Kampf ist das Tempo geheim (ns.Api gibt nil). Dann weiss man nicht, ob du selbst laeufst: Takt auslassen,
  -- sonst sah ein Lauf im Kampf wie eine Fahrt aus
  local spd = ns.Api.GetUnitSpeed and tonumber(P(ns.Api.GetUnitSpeed("player")))
  if spd == nil then fz.p = nil; fz.roll = 0; fz.eigen = 0; return end
  local taxi = UnitOnTaxi and ns.Api.U(UnitOnTaxi, "player")
  local now = GetTime()
  local d = fz.p and ns.WorldDist({ fz.p[1], fz.p[2], fz.p[3] }, { map, x, y })
  fz.p = { map, x, y }
  if d and d < 1 then fz.still = fz.still + 1 else fz.still = 0 end
  -- eigene Bewegung: steht oder die Strecke passt zum eigenen Tempo (zu Fuss, beritten). Das ist der letzte Ort vor einer Fahrt
  local selbst = d and (d < 1 or ((spd or 0) > 0 and d <= (spd or 0) * 1.3 + 1))
  if selbst then fz.eigen = fz.eigen + 1 else fz.eigen = 0 end
  if selbst and not fz.fahrt then fz.fuss = { map, x, y, now } end
  if taxi then fz.roll = 0; return end
  -- faehrt: weit bewegt ohne eigenes Tempo (zwei Takte hintereinander, damit Rueckstoss oder Teleport nicht zaehlen)
  if d and d >= FAHRT.MIN_YD and d < 400 and (spd or 0) == 0 then fz.roll = fz.roll + 1 else fz.roll = 0 end
  if fz.roll >= FAHRT.TICKS and not fz.fahrt and fz.fuss then
    local a = fz.fuss
    local l, sd = NaechsteLinie(a[1], a[2], a[3])
    fz.fahrt = { a = a, t0 = now - FAHRT.TICKS, l = l, sd = sd }
    if l then
      -- 1.5.00104 (A504 4, S Log 02.12.): vorher kam der Vergleich aus ns.lastNautRaw, das oft von einer anderen Linie war (Vorschau),
      -- 5 von 6 Abfahrten ohne Vergleich, und einmal schon nach der Abfahrt gelesen (genau ein Umlauf daneben). Jetzt: Nauticus fuer
      -- genau diese Linie und Seite jetzt fragen und die Abfahrt davor ausrechnen (Abfahrt = jetzt + warten, minus ein Umlauf, wenn
      -- die naechste schon mehr als einen halben Umlauf weg ist). Abweichung = gerechnete Abfahrt minus gesehene Abfahrt
      local raw = ns.lastNautRaw
      local w, _, rtt = NautTimes(l, sd)
      local jetzt = GetTime()
      local erw
      if w and rtt and rtt > 0 then
        erw = jetzt + w
        if w > rtt / 2 then erw = erw - rtt end
      end
      raw = (erw and ns.lastNautRaw) or nil
      ns.TestLog("TRANSPORT", ("Abfahrt gesehen: %s %s Seite %s, %s | Nauticus: naechste in %s s, also Abfahrt um %s, Abweichung %s s (plus = Nauticus spaeter als gesehen) | off %s, Umlauf %s"):format(
        tostring(l.kind), tostring(l.id), tostring(sd), tostring((sd == "a" and l.a or l.b)[4]),
        w and ("%.1f"):format(w) or "-", erw and ("%.0f"):format(erw) or "-", erw and ("%.0f"):format(erw - fz.fahrt.t0) or "- (Nauticus kennt den Takt nicht)",
        raw and tostring(raw.off) or "-", rtt and ("%.1f"):format(rtt) or "-"))
    end
  end
  -- angekommen: HALT_S Takte hintereinander nur eigene Bewegung (stehen oder laufen, das Tempo erklaert die Strecke).
  -- Laufen auf dem Deck zaehlt nicht, dort ist die Strecke groesser als das eigene Tempo
  local f = fz.fahrt
  if f and fz.eigen >= FAHRT.HALT_S and now - f.t0 > 10 then
    fz.fahrt = nil
    local a = f.a
    local da = ns.WorldDist({ a[1], a[2], a[3] }, { map, x, y })
    local lb, sb = NaechsteLinie(map, x, y)
    ns.TestLog("REISE_NEU", ("Fahrt von %s %s,%s nach %s %s,%s, %d s, Luftlinie %s yd, Linie %s | Start Steg %s, Ziel Steg %s"):format(
      tostring(a[1]), Fz(a[2]), Fz(a[3]), tostring(map), Fz(x), Fz(y), math.floor(now - f.t0),
      (da and da < 1e6) and tostring(math.floor(da)) or "anderer Kontinent", f.l and (tostring(f.l.kind) .. " " .. tostring(f.l.id)) or "unbekannt",
      f.l and tostring(f.sd) or "-", lb and (tostring(lb.id) .. " " .. sb) or "-"))
    fz.fuss = { map, x, y, now }
  end
end)
-- Ladebildschirm mitten in der Fahrt: Ort springt, die Fahrt laeuft weiter (Kontinent Wechsel hat eigene Zeile REISE)

-- 17.4 fuer das Navi (Navi.lua): dieselben Bausteine wie die Planung
ns.TravelNautTimes, ns.TravelRide, ns.TravelRtt, ns.TravelUsable, ns.TravelFlightPoints = NautTimes, Ride, Rtt, Usable, FlightPoints
ns.TRAVEL = { LOAD = LOAD, FLY_SPEED = FLY_SPEED, FLY_OVER = FLY_OVER, PATH = PATH }
