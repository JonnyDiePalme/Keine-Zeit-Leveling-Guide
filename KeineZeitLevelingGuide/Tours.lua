local ADDON, ns = ...
local TR = ns.TR

-- Touren: alle fehlenden Flugpunkte, alles entdecken
-- Kuerzeste Reihenfolge ueber alle Punkte (naechster Nachbar, dann 2-opt),
-- ueber Kontinente mit Schiff und Zeppelin. Laeuft in Haeppchen, damit nichts ruckelt.

local PATH, LONG = 1.2, 2500

local function World(map, x, y)
  if ns.MapWorld then return ns.MapWorld(map, x, y) end
  if not (map and x and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return end
  local ok, cont, w = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
  if not ok or not w then return end
  local wx, wy = w:GetXY()
  return cont, wx, wy
end

local busy
local SPEED = 7

-- Reisezeit in Sekunden zwischen zwei Punkten
local function T(a, b)
  if a.cont ~= b.cont then
    local t = ns.TravelBest and ns.TravelBest(a, b, SPEED)
    return t or 1e6
  end
  -- 19.24 (Sascha Teil 1 Punkt 4): Laufweg ueber das Netz wie in der Route
  local d = (ns.WalkYards and ns.WalkYards(a, b)) or math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) * PATH
  if d > LONG and ns.TravelBest then
    local t = ns.TravelBest(a, b, SPEED)
    if t and t < d / SPEED then return t end
  end
  return d / SPEED
end

-- Zeitbudget pro Frame (ms), damit nichts ruckelt
local function Budget()
  local t0 = debugprofilestop and debugprofilestop()
  local ms = (InCombatLockdown and InCombatLockdown()) and 3 or 8
  return function(n) if not t0 then return n < 10 end return n < 1 or debugprofilestop() - t0 < ms end
end

-- Zeiten zwischen allen Punkten einmal rechnen (Kontinentwechsel sind teuer zu rechnen)
local function Matrix(pts, done)
  local m, i = {}, 0
  local function Step()
    local n = 0
    local more = Budget()
    while i < #pts and more(n) do
      i = i + 1
      n = n + 1
      m[i] = {}
      for j = 1, #pts do
        if j < i then m[i][j] = m[j][i] elseif j == i then m[i][j] = 0 else m[i][j] = T(pts[i], pts[j]) end
      end
    end
    if i < #pts then C_Timer.After(0, Step); return end
    done(m)
  end
  Step()
end

-- Tour: Punkt 1 ist der Start (Spieler), Ende offen
local function Solve(pts, done)
  Matrix(pts, function(m)
    -- naechster Nachbar, auch in Haeppchen
    local order, used = { 1 }, { [1] = true }
    local TwoOpt
    local function NN()
      local more, k = Budget(), 0
      while #order < #pts and more(k) do
        k = k + 1
        local last, best, bd = order[#order], nil, nil
        for j = 2, #pts do
          if not used[j] and (not bd or m[last][j] < bd) then best, bd = j, m[last][j] end
        end
        used[best] = true
        table.insert(order, best)
      end
      if #order < #pts then C_Timer.After(0, NN); return end
      TwoOpt()
    end
    TwoOpt = function()
    -- 2-opt (offenes Ende), in Haeppchen
    local n = #order
    local improved, rounds, a = true, 0, 1
    local function Cost(i, j) return (order[i] and order[j]) and m[order[i]][order[j]] or 0 end
    local function Step()
      local work = 0
      while a < n - 1 and work < 4000 do
        a = a + 1
        for b = a + 1, n do
          work = work + 1
          -- Kante (a-1,a) und (b,b+1) tauschen gegen (a-1,b) und (a,b+1)
          local before = Cost(a - 1, a) + (b < n and Cost(b, b + 1) or 0)
          local after = Cost(a - 1, b) + (b < n and Cost(a, b + 1) or 0)
          if after + 0.5 < before then
            local i, j = a, b
            while i < j do order[i], order[j] = order[j], order[i]; i = i + 1; j = j - 1 end
            improved = true
          end
        end
      end
      if a < n - 1 then C_Timer.After(0, Step); return end
      rounds = rounds + 1
      if improved and rounds < 8 then improved = false; a = 1; C_Timer.After(0, Step); return end
      local total = 0
      for k = 2, n do total = total + m[order[k - 1]][order[k]] + (pts[order[k]].dur or 0) end
      done(order, total)
    end
    Step()
    end
    NN()
  end)
end

-- Viele Punkte (zb Alles entdecken): erst die Zonen in eine Reihenfolge bringen, dann jede Zone fuer sich.
-- Spart die riesige Tabelle mit allen Zeiten und rechnet in kleinen Stuecken.
local function SolveGrouped(pts, done)
  local groups, byKey = {}, {}
  for i = 2, #pts do
    local p = pts[i]
    local k = (ns.cityParent and ns.cityParent[p.map]) or p.map or 0
    local g = byKey[k]
    if not g then g = { idx = {}, sx = 0, sy = 0, cont = p.cont }; byKey[k] = g; groups[#groups + 1] = g end
    g.idx[#g.idx + 1] = i
    g.sx, g.sy = g.sx + p.wx, g.sy + p.wy
  end
  for _, g in ipairs(groups) do g.c = { wx = g.sx / #g.idx, wy = g.sy / #g.idx, cont = g.cont } end
  local order, cur, left = { 1 }, pts[1], {}
  for k = 1, #groups do left[k] = true end
  local function NextGroup()
    local best, bd
    for k in pairs(left) do
      local d = T(cur, groups[k].c)
      if not bd or d < bd then best, bd = k, d end
    end
    if not best then
      local total = 0
      for k = 2, #order do total = total + T(pts[order[k - 1]], pts[order[k]]) + (pts[order[k]].dur or 0) end
      done(order, total)
      return
    end
    left[best] = nil
    local g = groups[best]
    local sub = { cur }
    for _, i in ipairs(g.idx) do sub[#sub + 1] = pts[i] end
    Solve(sub, function(o)
      for k = 2, #o do order[#order + 1] = g.idx[o[k] - 1] end
      cur = pts[order[#order]]
      C_Timer.After(0, NextGroup)
    end)
  end
  NextGroup()
end

-- Schritte bauen, mit Reise Schritten am Hafen
local function Steps(pts, order)
  local steps, t = {}, 0
  local prev = pts[order[1]]
  for k = 2, #order do
    local p = pts[order[k]]
    local direct = (prev.cont == p.cont) and ((ns.WalkYards and ns.WalkYards(prev, p)) or math.sqrt((prev.wx - p.wx) ^ 2 + (prev.wy - p.wy) ^ 2) * PATH) or math.huge
    local tt, from, to, l, side
    if ns.TravelBest and (prev.cont ~= p.cont or direct > LONG) then tt, from, to, l, side = ns.TravelBest(prev, p, SPEED) end
    if tt and (prev.cont ~= p.cont or tt < direct / SPEED) then
      local kind, _, toName = ns.TravelDesc(l, side, from, to)
      local fromName = select(2, ns.TravelDesc(l, side, from, to))
      table.insert(steps, { map = from.map, x = from.x, y = from.y, t = t, travel = true, lvl = UnitLevel("player"),
        acts = { { k = "R", link = l.id, li = l.idx, side = side, kind = kind, quest = toName, dest = toName, toMap = to.map, toX = to.x, toY = to.y, toCont = to.cont, cross = prev.cont ~= p.cont,
          who = (l.id == "fly") and fromName or nil } } })
      t = t + tt
    else
      t = t + direct / SPEED
    end
    t = t + (p.dur or 0)
    table.insert(steps, { map = p.map, x = p.x, y = p.y, t = t, lvl = UnitLevel("player"), acts = { p.act } })
    prev = p
  end
  return steps, t
end

local function Start()
  local map = ns.PlayerMap and ns.PlayerMap()
  local pos = map and C_Map.GetPlayerMapPosition(map, "player")
  if not pos then return end
  local x, y = pos:GetXY()
  local c, wx, wy = World(map, x, y)
  if not c then return end
  return { map = map, x = x, y = y, cont = c, wx = wx, wy = wy, dur = 0 }
end

local busyAt = 0
local function Run(title, pts, extra, tour)
  -- haengt eine Rechnung (Fehler im Hintergrund), nach einer Minute nicht mehr blockieren
  if busy and GetTime() - busyAt < 60 then ns.Print(TR"Tour wird schon berechnet ..."); return end
  local s = Start()
  if not s then ns.Print(TR"Keine Position gefunden"); return end
  if #pts == 0 then ns.Print(title .. TR": nichts mehr offen " .. (extra or "")); return end
  SPEED = ns.PlanSpeed and ns.PlanSpeed() or ns.speed or 7
  table.insert(pts, 1, s)
  busy, busyAt = true, GetTime()
  ns.Print((TR"%s: rechne die kürzeste Reihenfolge für %d Punkte ..."):format(title, #pts - 1))
  local solver = (#pts > 150) and SolveGrouped or Solve
  -- 20.4b (K 19:06 a, S "Neu rechnen hat die Tour nicht neu gerechnet"): sie wird neu gerechnet, ab deinem Standort.
  -- Kommt dieselbe Reihenfolge heraus, sagt der Chat das jetzt, statt dass es aussieht, als waere nichts passiert
  local function Sig(list, from)
    local t = {}
    for i = from or 1, #list do local st = list[i]; t[#t + 1] = ("%s:%.3f:%.3f"):format(tostring(st.map), st.x or 0, st.y or 0) end
    return table.concat(t, "|")
  end
  local old = ns.db and ns.db.opt
  local oldSig = (old and old.tour == tour and old.steps) and Sig(old.steps, old.idx or 1) or nil
  solver(pts, function(order)
    local steps, total = Steps(pts, order)
    busy = false
    ns.OptLoad(steps, { title = title, sec = total, quests = 0, tour = tour })
    if oldSig and oldSig == Sig(steps) then
      ns.Print((TR"%s neu gerechnet: die Reihenfolge ab hier ist schon die kürzeste, nichts geändert."):format(title))
    end
    ns.Print((TR"%s: %d Punkte, ca %s %s"):format(title, #pts - 1, ns.Clock(total), extra or ""))
    if ns.RefreshBig then ns.RefreshBig() end
  end)
end

-- Tour zu beliebigen Punkten (z.B. Buecher): Punkte auf erreichbaren Kontinenten
function ns.TourPoints(title, list, tour)
  local s = Start()
  if not s then ns.Print(TR"Keine Position gefunden"); return end
  local reach = ns.TravelReach and ns.TravelReach(s.cont) or { [s.cont] = true }
  local pts = {}
  for _, p in ipairs(list) do
    local c, wx, wy = World(p.map, p.x, p.y)
    if c and reach[c] then
      p.cont, p.wx, p.wy = c, wx, wy
      table.insert(pts, p)
    end
  end
  Run(title, pts, "", tour)
end

------------------------------------------------------------
-- Flugpunkte
------------------------------------------------------------
function ns.TourFlights()
  if not ns.svcReady then ns.Print(TR"Flugmeister werden noch eingelesen, gleich nochmal versuchen."); return end
  local s = Start()
  local reach = s and ns.TravelReach and ns.TravelReach(s.cont) or {}
  local pts, seen = {}, {}
  local L = UnitLevel("player")
  local danger = 0
  for ui in pairs(ns.svc or {}) do
    for _, e in ipairs(ns.FlightMasters(ui)) do
      if not seen[e[6]] then
        seen[e[6]] = true
        local c, wx, wy = World(ui, e[1], e[2])
        if c and reach[c] then
          local z = ns.zones and ns.zones[ui]
          if z and z.min and z.min > L + 10 then danger = danger + 1 end
          table.insert(pts, { map = ui, x = e[1], y = e[2], cont = c, wx = wx, wy = wy, dur = 10,
            act = { k = "F", npc = e[6], who = e[3], quest = TR"Flugpunkt " .. (e[3] or "?"), lvl = z and z.min } })
        end
      end
    end
  end
  Run(TR"Alle Flugpunkte", pts, danger > 0 and ("(" .. danger .. TR" davon in Zonen deutlich über deinem Level, vorsichtig)") or "", "TourFlights")
end

------------------------------------------------------------
-- Entdecken
------------------------------------------------------------
-- 1.5.00041e (A366), 00041g: mit Gebiets Nummer (area) zaehlt nur genau dieses Gebiet als entdeckt
-- 1.5.00062 (A418 5, S 21:15 "schon erkundete Gebiete soll der Entdecker erkennen"): der echte Karten Stand des Charakters.
-- C_MapExplorationInfo.GetExploredMapTextures(uiMap) liefert die aufgedeckten Kartenstuecke (Groesse und Versatz). Daten\FWW_Entdecken.lua
-- hat je Gebiet die Kartenstuecke aus WorldMapOverlay (6. Feld "w:h:ox:oy|..."). Passt ein aufgedecktes Stueck, ist das Gebiet erkundet,
-- auch wenn es vor dem Addon, ohne Meldung oder vor einem Reload war. Je Karte 10 s gemerkt.
local OV, ovMap, texCache = nil, nil, {}
local function OvIndex()
  if OV then return end
  OV, ovMap = {}, {}
  if type(FWW_ENTDECKEN) ~= "table" then return end
  for map, list in pairs(FWW_ENTDECKEN) do
    for _, e in ipairs(list) do
      if type(e[6]) == "string" and e[6] ~= "" then OV[e[1]] = e[6]; ovMap[e[1]] = map end
    end
  end
end
local function MapTex(map)
  local c = texCache[map]
  local now = GetTime and GetTime() or 0
  if c and now - c.t < 10 then return c.set end
  local set = false
  if C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures then
    local ok, list = pcall(C_MapExplorationInfo.GetExploredMapTextures, map)
    if ok and type(list) == "table" then
      set = {}
      for _, t in ipairs(list) do
        -- nur der Versatz zaehlt (die Groesse steht in den Daten teils doppelt, 190x180 und 256x256 fuer dasselbe Stueck)
        if t.offsetX then set[("%d:%d"):format(t.offsetX, t.offsetY or 0)] = true end
      end
    end
  end
  texCache[map] = { t = now, set = set }
  return set
end
local function ExploredOv(area)
  OvIndex()
  local ov, map = area and OV[area], area and ovMap[area]
  if not (ov and map) then return nil end
  local set = MapTex(map)
  if not set then return nil end   -- Abfrage gibt es nicht: unbekannt
  for ox, oy in ov:gmatch("%d+:%d+:(%d+):(%d+)") do if set[ox .. ":" .. oy] then return true end end
  return false
end
ns.ExploredOv = ExploredOv
local function Explored(map, x, y, name, area)
  local db = ns.db
  if db and db.learned and db.learned[map] and name and db.learned[map][name] then return true end
  if area and db and db.learnedArea and db.learnedArea[area] then return true end   -- 1.5.00041g: vom Spiel gemeldet
  if area and ExploredOv(area) then return true end   -- 1.5.00062 (A418 5): Karten Stand
  if C_MapExplorationInfo and C_MapExplorationInfo.GetExploredAreaIDsAtPosition and CreateVector2D then
    local ok, ids = pcall(C_MapExplorationInfo.GetExploredAreaIDsAtPosition, map, CreateVector2D(x, y))
    if ok and type(ids) == "table" and #ids > 0 then
      if not area then return true end
      for _, id in ipairs(ids) do if id == area then return true end end
    end
  end
  return false
end
ns.TourExplored = Explored

-- 1.5.00041d (A365): Weg einer Tour Strecke fuer die Karte, ueber das Netz (Karte.PathPts, sonst das Raster), je Strecke
-- gemerkt. Rueckgabe: Punkte, oder nil, false (Luftlinie ist frei), oder nil, true (kein Weg, keine Linie zeichnen)
local legCache, legN = {}, 0
function ns.TourLegPath(m, fx, fy, tx, ty)
  local key = ("%d:%.3f:%.3f:%.3f:%.3f:%d"):format(m, fx, fy, tx, ty, ns.blockRev or 0)
  local c = legCache[key]
  if c then return c.p, c.no end
  local p, no = nil, false
  local K = ns.Karte
  if K and K.PathPts and K.HasZone and K.HasZone(m) then
    local ok, pts, why = pcall(K.PathPts, m, fx, fy, tx, ty)
    if ok and type(pts) == "table" and #pts > 0 then p = pts
    elseif ok and why == "free" then p = nil
    else
      local ok2, g = pcall(ns.WalkPath or function() end, m, fx, fy, tx, ty)
      if ok2 and type(g) == "table" and #g > 0 then p = g else no = true end
    end
  elseif ns.WalkPath then
    local ok2, g = pcall(ns.WalkPath, m, fx, fy, tx, ty)
    if ok2 and type(g) == "table" and #g > 0 then p = g end
  end
  if no and ns.TestLog then ns.TestLog("KARTE", ("Tour Strecke ohne Netz Weg: Karte %d %.3f,%.3f nach %.3f,%.3f"):format(m, fx, fy, tx, ty)) end
  legN = legN + 1
  if legN > 400 then legCache, legN = {}, 0 end
  legCache[key] = { p = p, no = no }
  return p, no
end

-- 00041c (A358 1, S Ja 21:09): Restzeit der Entdecker Tour fuers Mini Fenster, nur wenn diese Tour laeuft. Zeit aus den
-- Schritt Zeiten der Tour (Laufweg wie bei der Quest Route), Zahl = offene E Schritte ab dem jetzigen. Hoechstens alle 10 s neu
local exCache = {}
function ns.ExploreRest()
  local opt = ns.db and ns.db.opt
  if not (opt and opt.tour == "TourExplore" and opt.steps) then return nil end
  local i0 = opt.idx or 1
  local key = ("%s:%d:%d:%d"):format(tostring(opt), i0, #opt.steps, math.floor((GetTime and GetTime() or 0) / 10))
  if exCache.key == key then return exCache.txt end
  local n = 0
  for i = i0, #opt.steps do
    for _, a in ipairs(opt.steps[i].acts or {}) do
      if a.k == "E" and not (ns.OptActDone and ns.OptActDone(a)) then n = n + 1 end
    end
  end
  local last, before = opt.steps[#opt.steps], opt.steps[i0 - 1]
  local rest = math.max(0, (last and last.t or 0) - (before and before.t or 0))
  local h, m = math.floor(rest / 3600), math.floor(rest % 3600 / 60)
  local zeit = h > 0 and ("%d h %02d"):format(h, m) or ("%d min"):format(math.max(1, m))
  local txt = n > 0 and (TR"Entdecken: noch %s für %d Orte"):format(zeit, n) or nil
  exCache.key, exCache.txt = key, txt
  return txt
end

function ns.TourExplore()
  local s = Start()
  if not s then ns.Print(TR"Keine Position gefunden"); return end
  local reach = ns.TravelReach and ns.TravelReach(s.cont) or { [s.cont] = true }
  local L = UnitLevel("player")
  local pts, skipped, moved, schon = {}, 0, 0, 0
  local learned = (ns.db and ns.db.learned) or {}
  -- 1.5.00041e (A366, S 02:55 "die Punkte loesen das Entdecken nicht aus"): Orte aus den eigenen Spieldaten
  -- (Daten\FWW_Entdecken.lua: je Gebiet ein Punkt IM Gebiet, mit Gebiets Nummer). Fehlt die Datei: alte Liste ns.routes
  local quelle = ns.routes or {}
  if type(FWW_ENTDECKEN) == "table" and next(FWW_ENTDECKEN) then
    quelle = {}
    for map, list in pairs(FWW_ENTDECKEN) do
      local l = {}
      local la = ns.db and ns.db.learnedArea
      for _, e in ipairs(list) do
        -- 1.5.00041g (A371 6): wo das Spiel die Entdeckung wirklich ausgeloest hat, ist der bessere Punkt
        local g = la and la[e[1]]
        local x, y = e[2], e[3]
        if g and g[1] == map then x, y = g[2], g[3] end
        l[#l + 1] = { x, y, (ns.EN and e[5] ~= "" and e[5]) or e[4], area = e[1] }
      end
      quelle[map] = l
    end
  end
  for map, list in pairs(quelle) do
    local z = ns.zones and ns.zones[map]
    local tooHigh = z and z.min and z.min > L + 8
    -- Zonen der anderen Fraktion (Startgebiete, Hauptstaedte) nicht zum Entdecken schicken
    local enemy = ns.EnemyZone and ns.EnemyZone((ns.cityParent and ns.cityParent[map]) or map)
    for _, p in ipairs(enemy and {} or list) do
      local lp = learned[map] and learned[map][p[3]]
      local x, y = lp and lp[1] or p[1], lp and lp[2] or p[2]
      if Explored(map, x, y, p[3], p.area) then schon = schon + 1 else
        -- 1.5.00041d (A365 2 und 3): Punkt nicht vom Netz erreichbar (Berg, Wasser, abseits): auf den naechsten erreichbaren
        -- Punkt ziehen, hoechstens 120 yd weit (sonst bleibt er, der Pfeil fuehrt dann so nah wie moeglich)
        local K = ns.Karte
        if K and K.ReachOK and K.ReachPoint and K.HasZone and K.HasZone(map) then
          local okR, reach = pcall(K.ReachOK, map, x, y)
          if okR and reach == false then
            local okP, rx, ry, rd = pcall(K.ReachPoint, map, x, y)
            -- 1.5.00062 (A418): hoechstens 60 yd (vorher 120), weiter weg liegt der Punkt oft schon im Nachbar Gebiet und zaehlt nicht
            if okP and rx and rd and rd <= 60 then x, y, moved = rx, ry, moved + 1 end
          end
        end
        if tooHigh then
          skipped = skipped + 1
        else
          local c, wx, wy = World(map, x, y)
          if c and reach[c] then
            table.insert(pts, { map = map, x = x, y = y, cont = c, wx = wx, wy = wy, dur = 3,
              act = { k = "E", name = p[3], quest = p[3], x = x, y = y, map = map, area = p.area } })
          end
        end
      end
    end
  end
  if moved > 0 and ns.TestLog then ns.TestLog("KARTE", ("Entdecken: %d Punkte auf den naechsten erreichbaren Punkt gezogen"):format(moved)) end
  -- 1.5.00062 (A418): wie viele schon erkundet sind (Karten Stand, Meldungen) und ob die Abfrage des Karten Stands geht
  if ns.TestLog then
    OvIndex()
    local s0 = Start()
    local geht = s0 and MapTex(s0.map)
    ns.TestLog("ENTDECKEN", ("Tour: %d offen, %d schon erkundet, Karten Stand Abfrage %s"):format(#pts, schon, geht and "ja" or (geht == false and "nein" or "?")))
  end
  Run(TR"Alles entdecken", pts, skipped > 0 and ("(" .. skipped .. TR" Gebiete in zu hohen Zonen ausgelassen)") or "", "TourExplore")
end

-- 1.5.00041g (A371 8, R Review 7 und 8, ersetzt die laufende Route aus 00041e): fester Rundgang, unterwegs nur repariert.
-- Alle 5 s nur Luftlinie zum Ziel pruefen (billig), kein Neu Rechnen. Reparaturen:
--   nicht erreichbar: 60 s lang nicht 5 yd naeher -> Ort ans Ende, als uebersprungen gemerkt (am Ende gelistet)
--   weit abgewichen: ein spaeterer offener Ort derselben Karte ist nach Luftlinie halb so weit wie das Ziel und nach Laufzeit
--   mindestens 20 Prozent schneller -> ab dort weiter, die uebersprungenen Orte dazwischen ans Ende (Reihenfolge bleibt)
-- Entdeckt zaehlt nur, was das Spiel sagt (Karten Stand C_MapExplorationInfo oder die Entdeckt Meldung, Core.lua OnExplored).
local LIVE = { ziel = nil, best = nil, seit = 0, wechsel = 0 }
local function ExploreLive()
  local opt = ns.db and ns.db.opt
  if busy or not (opt and opt.tour == "TourExplore" and opt.steps) then return end
  local now = GetTime()
  local i0 = opt.idx or 1
  local cur = opt.steps[i0]
  local ca = cur and cur.acts and cur.acts[1]
  -- Ende der Tour: einmal sagen, was offen blieb (A371 11)
  if not cur and not opt.offenGesagt then
    opt.offenGesagt = true
    local o = ns.ExploreOffen() or {}
    if #o > 0 and ns.Print then ns.Print((TR"Entdecken fertig, offen: %s"):format(table.concat(o, ", "))) end
    if ns.TestLog then ns.TestLog("PFEIL", ("Entdecken fertig, offen %d: %s"):format(#o, table.concat(o, ", "))) end
    return
  end
  -- 1.5.00062 (A418 5): Orte, die inzwischen erkundet sind (unterwegs, vor einem Reload, beim Zonen Wechsel), aus dem Rest nehmen
  do
    local weg = 0
    for i = #opt.steps, i0 + 1, -1 do
      local st = opt.steps[i]
      local a = st.acts and st.acts[1]
      if a and a.k == "E" and Explored(a.map, a.x, a.y, a.name, a.area) then table.remove(opt.steps, i); weg = weg + 1 end
    end
    if weg > 0 then
      if ns.TestLog then ns.TestLog("ENTDECKEN", ("%d Orte schon erkundet, aus der Tour genommen"):format(weg)) end
      if ns.Draw then ns.Draw() end
    end
  end
  if not (ca and ca.k == "E") or Explored(ca.map, ca.x, ca.y, ca.name, ca.area) then LIVE.ziel = nil; return end
  local s = Start()
  if not s or s.map ~= cur.map then return end
  local c0, wx0, wy0 = World(cur.map, cur.x, cur.y)
  if not c0 then return end
  local d0 = math.sqrt((s.wx - wx0) ^ 2 + (s.wy - wy0) ^ 2)
  -- nicht erreichbar
  if LIVE.ziel ~= cur then LIVE.ziel, LIVE.best, LIVE.seit = cur, d0, now end
  if d0 < LIVE.best - 5 then LIVE.best, LIVE.seit = d0, now end
  if now - LIVE.seit > 60 and d0 > 30 then
    table.remove(opt.steps, i0)
    if cur.uebersprungen then
      -- zweites Mal nicht erreicht: raus, kommt in die Offen Liste (kein Kreisen am Ende)
      opt.offen = opt.offen or {}
      opt.offen[#opt.offen + 1] = tostring(ca.name)
    else
      cur.uebersprungen = true
      table.insert(opt.steps, cur)
    end
    LIVE.ziel = nil
    if ns.TestLog then ns.TestLog("PFEIL", ("Entdecken: %s 60 s nicht naeher (%d yd), %s"):format(tostring(ca.name), math.floor(d0), cur.uebersprungen and opt.offen and opt.offen[#opt.offen] == tostring(ca.name) and "raus, offen" or "ans Ende")) end
    if ns.Draw then ns.Draw() end
    return
  end
  -- weit abgewichen
  if d0 < 300 then return end
  local j, dj = nil, nil
  for i = i0 + 1, math.min(#opt.steps, i0 + 10) do
    local st = opt.steps[i]
    local a = st.acts and st.acts[1]
    if not (a and a.k == "E") then break end
    if st.map == s.map and not st.uebersprungen and not Explored(a.map, a.x, a.y, a.name, a.area) then
      local c, wx, wy = World(st.map, st.x, st.y)
      if c then
        local d = math.sqrt((s.wx - wx) ^ 2 + (s.wy - wy) ^ 2)
        if d < d0 * 0.5 and (not dj or d < dj) then j, dj = i, d end
      end
    end
  end
  if not j then return end
  SPEED = ns.PlanSpeed and ns.PlanSpeed() or ns.speed or 7
  local cj, wxj, wyj = World(opt.steps[j].map, opt.steps[j].x, opt.steps[j].y)
  local tj = T(s, { map = opt.steps[j].map, x = opt.steps[j].x, y = opt.steps[j].y, cont = cj, wx = wxj, wy = wyj })
  local tc = T(s, { map = cur.map, x = cur.x, y = cur.y, cont = c0, wx = wx0, wy = wy0 })
  if not (tj < tc * 0.8) then return end
  local hinten = {}
  for _ = i0, j - 1 do hinten[#hinten + 1] = table.remove(opt.steps, i0) end
  for _, st in ipairs(hinten) do table.insert(opt.steps, st) end
  LIVE.ziel, LIVE.wechsel = nil, LIVE.wechsel + 1
  if ns.TestLog then ns.TestLog("PFEIL", ("Entdecken: abgewichen, weiter bei %s (%d s statt %d s), %d Orte ans Ende"):format(tostring(opt.steps[i0].acts[1].name), math.floor(tj), math.floor(tc), #hinten)) end
  if ns.Draw then ns.Draw() end
  if ns.RefreshHud then ns.RefreshHud() end
end
ns.ExploreLive = ExploreLive
-- am Ende der Tour: was offen blieb und warum (A371 11)
function ns.ExploreOffen()
  local opt = ns.db and ns.db.opt
  if not (opt and opt.tour == "TourExplore" and opt.steps) then return nil end
  local out = {}
  for _, n in ipairs(opt.offen or {}) do out[#out + 1] = ("%s (%s)"):format(n, TR"nicht erreicht") end
  for _, st in ipairs(opt.steps) do
    local a = st.acts and st.acts[1]
    if a and a.k == "E" and not Explored(a.map, a.x, a.y, a.name, a.area) then
      out[#out + 1] = ("%s (%s)"):format(tostring(a.name), st.uebersprungen and TR"nicht erreicht" or TR"offen")
    end
  end
  return out
end
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(5, function() pcall(ExploreLive) end) end

------------------------------------------------------------
-- Alle Quests und Speed Leveling gibt es nicht mehr als Tour: das macht jetzt der Tempo Regler.
-- Alte Aufrufe (Makros, /klg Befehle) stellen den Regler um.
------------------------------------------------------------
function ns.TourAllQuests() if ns.SetLevelStep then ns.SetLevelStep(1) end end
function ns.TourSpeed() if ns.SetLevelStep then ns.SetLevelStep(3) end end

------------------------------------------------------------
-- Questlog Route: fragt, ob eine Zone oder alle Quests im Log
------------------------------------------------------------
local pick
function ns.TourQuestLogRun(zone, qids, n)
  local L = UnitLevel("player")
  ns.Optimize(L + 3, function(opt)
    if opt and ns.db then
      ns.db.optMode = true
      if n then opt.title = (TR"Questlog: %d Quests"):format(n) end
    end
    if ns.RefreshBig then ns.RefreshBig() end
  end, { logOnly = true, zone = zone, qids = qids })
end

-- Fenster: Quests aus dem Log anhaken, dann Route berechnen
local ROW = 18
function ns.TourQuestLog()
  local log = (ns.ReadLog and ns.ReadLog()) or {}
  local byZone, zones = {}, {}
  for qid, p in pairs(log) do
    local z = p.zone or TR"Sonstige"
    if not byZone[z] then byZone[z] = {}; table.insert(zones, z) end
    table.insert(byZone[z], { id = qid, title = p.title or (TR"Quest " .. qid), level = p.level, done = p.complete })
  end
  if #zones == 0 then ns.Print(TR"Dein Questlog ist leer."); return end
  table.sort(zones)
  for _, z in ipairs(zones) do table.sort(byZone[z], function(a, b) return (a.level or 0) < (b.level or 0) end) end
  local db = ns.db
  db.logPick = db.logPick or {}
  local sel = db.logPick
  -- neue Quests sind angehakt, abgegebene fallen raus
  for qid in pairs(sel) do if not log[qid] then sel[qid] = nil end end
  for qid in pairs(log) do if sel[qid] == nil then sel[qid] = true end end

  if not pick then
    local f = CreateFrame("Frame", "TaurenRouteLogPick", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(380, 460)
    f:SetClampedToScreen(true) -- 1.3zk (Pr 13:00 Layout WIN_NOCLAMP)
    f:SetPoint("CENTER", 0, 40)
    f:SetFrameStrata("FULLSCREEN")
    if ns.Skin then ns.Skin(f, "window") end
    local stripe = f:CreateTexture(nil, "ARTWORK")
    stripe:SetPoint("TOPLEFT", 1, -1); stripe:SetPoint("TOPRIGHT", -1, -1); stripe:SetHeight(2)
    stripe:SetColorTexture(0.5, 0.82, 0.73, 1)
    f:EnableMouse(true); f:SetMovable(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f.title = f:CreateFontString(nil, "OVERLAY", ns.FontName("GameFontNormal"))
    f.title:SetPoint("TOPLEFT", 12, -10)
    f.title:SetText(TR"Questlog Route: Quests anhaken")
    f.count = f:CreateFontString(nil, "OVERLAY", ns.FontName("GameFontDisableSmall"))
    f.count:SetPoint("TOPRIGHT", -12, -12)
    local sf = CreateFrame("ScrollFrame", "TaurenRouteLogPickScroll", f, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 10, -32); sf:SetPoint("BOTTOMRIGHT", -30, 74)
    local child = CreateFrame("Frame", nil, sf)
    child:SetSize(330, 10)
    sf:SetScrollChild(child)
    f.child, f.rows = child, {}
    local function Btn(text, w, x, y, fn)
      local b = (ns.T and ns.T.Button(f) or CreateFrame("Button", nil, f, "UIPanelButtonTemplate"))
      b:SetSize(w, 22); b:SetPoint("BOTTOMLEFT", x, y); b:SetText(text); b:SetScript("OnClick", fn)
      return b
    end
    Btn(TR"Alle", 60, 12, 42, function() for qid in pairs(f.log) do sel[qid] = true end; f.Fill() end)
    Btn(TR"Keine", 60, 76, 42, function() for qid in pairs(f.log) do sel[qid] = false end; f.Fill() end)
    Btn(TR"Nur fertige", 90, 140, 42, function() for qid, p in pairs(f.log) do sel[qid] = p.complete and true or false end; f.Fill() end)
    -- 1.4zzf (M49, K 13:55): die angehakten Quests mit der Gruppe teilen. Ohne Gruppe grau mit Tip
    f.share = Btn(TR"Mit Gruppe teilen", 136, 234, 42, function()
      local list = {}
      for qid in pairs(f.log) do if sel[qid] then list[#list + 1] = qid end end
      if #list == 0 then ns.Print(TR"Keine Quest angehakt."); return end
      table.sort(list)
      if ns.ShareRouteQuests then ns.ShareRouteQuests(list) end
    end)
    if ns.ShareButtonSetup then ns.ShareButtonSetup(f.share, TR"Mit Gruppe teilen", TR"Teilt die angehakten Quests, die teilbar sind, der Reihe nach mit der Gruppe. Am Ende steht, was bei wem nicht ankam.") end
    Btn(TR"Route berechnen", 170, 12, 12, function()
      local set, n = {}, 0
      for qid in pairs(f.log) do if sel[qid] then set[qid] = true; n = n + 1 end end
      if n == 0 then ns.Print(TR"Keine Quest angehakt."); return end
      f:Hide()
      ns.TourQuestLogRun(nil, set, n)
    end)
    Btn(TR"Schliessen", 70, 190, 12, function() f:Hide() end)
    Btn(TR"Aufräumen", 90, 264, 12, function() ns.ShowLogCleanup() end)
    pick = f
  end
  local f = pick
  f.log = log
  function f.Fill()
    local y, i = 0, 0
    local nSel = 0
    for qid in pairs(log) do if sel[qid] then nSel = nSel + 1 end end
    f.count:SetText((TR"%d von %d angehakt"):format(nSel, (function() local c = 0 for _ in pairs(log) do c = c + 1 end return c end)()))
    local function Row()
      i = i + 1
      local r = f.rows[i]
      if not r then
        r = CreateFrame("CheckButton", nil, f.child, "UICheckButtonTemplate")
        r:SetSize(20, 20)
        r.text = r:CreateFontString(nil, "OVERLAY", ns.FontName("GameFontHighlightSmall"))
        r.text:SetPoint("LEFT", r, "RIGHT", 2, 0)
        r.text:SetWidth(300); r.text:SetJustifyH("LEFT"); r.text:SetWordWrap(false)
        f.rows[i] = r
      end
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", 0, -y)
      r:Show()
      y = y + ROW
      return r
    end
    for _, z in ipairs(zones) do
      -- Zone: Haken setzt oder loescht alle Quests der Zone
      local all = true
      for _, q in ipairs(byZone[z]) do if not sel[q.id] then all = false end end
      local r = Row()
      r:SetChecked(all)
      r.text:SetText(("|cffffd100%s|r |cff9d9d9d(%d)|r"):format(z, #byZone[z]))
      r:SetScript("OnClick", function(self)
        local on = self:GetChecked() and true or false
        for _, q in ipairs(byZone[z]) do sel[q.id] = on end
        f.Fill()
      end)
      for _, q in ipairs(byZone[z]) do
        local rq = Row()
        rq:SetPoint("TOPLEFT", 18, -(y - ROW))
        rq:SetChecked(sel[q.id] and true or false)
        rq.text:SetText(("%s|cff9d9d9d[%d]|r %s%s"):format("", q.level or 0, q.title, q.done and TR" |cff40ff40(fertig)|r" or ""))
        rq:SetScript("OnClick", function(self) sel[q.id] = self:GetChecked() and true or false; f.Fill() end)
      end
      y = y + 4
    end
    for k = i + 1, #f.rows do f.rows[k]:Hide() end
    f.child:SetHeight(y + 10)
  end
  f.Fill()
  f:Show()
  if f.share and ns.ShareButtonState then ns.ShareButtonState(f.share) end
end

------------------------------------------------------------
-- Zeit Budget: Route fuer x Stunden, am Ende ins Gasthaus
------------------------------------------------------------
function ns.TourBudget(hours)
  local L = UnitLevel("player")
  local sec = hours * 3600
  -- 17.4: im Test Log als Anlass sichtbar (stand vorher als "ohne bekannten Anlass")
  if ns.TestLogWhy then ns.TestLogWhy("Stunden Budget") end
  ns.Optimize(math.min(60, L + 5), function(opt)
    if opt and ns.db then ns.db.optMode = true end
    if ns.RefreshBig then ns.RefreshBig() end
  end, { endInn = true, maxTime = sec - 300, budget = sec })
end

------------------------------------------------------------
-- Questlog aufraeumen: welche Quests lohnen sich am wenigsten
------------------------------------------------------------
local function GrayLevel(L)
  if L <= 5 then return 0 end
  if L <= 39 then return L - 5 - math.floor(L / 10) end
  return L - 1 - math.floor(L / 5)
end

function ns.LogCleanup()
  local log = (ns.ReadLog and ns.ReadLog()) or {}
  local L = UnitLevel("player")
  local gray = GrayLevel(L)
  local inRoute = {}
  local opt = ns.db and ns.db.opt
  if opt and opt.steps and not (opt.opts and opt.opts.logOnly) then
    for k = opt.idx or 1, #opt.steps do
      for _, a in ipairs(opt.steps[k].acts) do if a.qid then inRoute[a.qid] = true end end
    end
    -- Fahrplan: auch Quests, die erst ein spaeterer Abschnitt abgibt, sind "in der Route"
    local pl = ns.db.plan60
    if pl and pl.secs then
      for k = math.max(1, pl.cur or 1), #pl.secs do
        for _, st in ipairs(pl.secs[k].steps or {}) do
          for _, a in ipairs(st.acts or {}) do if a.qid then inRoute[a.qid] = true end end
        end
      end
    end
  end
  local out = {}
  for qid, p in pairs(log) do
    if not p.complete then
      local why
      if p.level and p.level <= gray then why = TR"grau, gibt kaum noch XP"
      elseif ns.skippedFar and ns.skippedFar[qid] then why = TR"Abgabe sehr weit weg"
      elseif ns.IsEliteQuest and ns.IsEliteQuest(qid) and not (IsInGroup and IsInGroup()) then why = TR"Gruppenquest, du bist solo"
      -- 19.11: Gegner noch 3 oder mehr Level ueber dir (die Route macht sie erst spaeter, im vollen Log blockieren sie)
      elseif ns.optLogMob and ns.optLogMob[qid] then
        local fl = ns.optLogMob[qid]
        why = (fl and fl > 0) and (TR"Gegner noch zu hoch (Level %d), später wieder annehmen"):format(fl) or TR"Gegner noch zu hoch, später wieder annehmen"
      elseif next(inRoute) and not inRoute[qid] then why = TR"lohnt sich laut Route nicht" end
      if why then table.insert(out, { id = qid, title = p.title or (TR"Quest " .. qid), level = p.level, why = why }) end
    end
  end
  table.sort(out, function(a, b) return (a.level or 0) < (b.level or 0) end)
  return out
end

local function Abandon(qid)
  -- 1.5.00031 (A250): Forever hat SelectQuestLogEntry, SetAbandonQuest und AbandonQuest nur noch als C_QuestLog
  if not GetQuestLogTitle and C_QuestLog and C_QuestLog.SetAbandonQuest and C_QuestLog.AbandonQuest then
    if not (ns.QLogSelect and ns.QLogSelect(qid)) then return end
    ns.Api.Prot("SetAbandonQuest", C_QuestLog.SetAbandonQuest)
    ns.Api.Prot("AbandonQuest", C_QuestLog.AbandonQuest)
    return true
  end
  local n = (GetNumQuestLogEntries and GetNumQuestLogEntries()) or 0
  for i = 1, n do
    local _, _, _, isHeader, _, _, _, id = GetQuestLogTitle(i)
    if not isHeader and id == qid then
      SelectQuestLogEntry(i)
      if SetAbandonQuest then ns.Api.Prot("SetAbandonQuest", SetAbandonQuest) end
      if AbandonQuest then ns.Api.Prot("AbandonQuest", AbandonQuest) end
      return true
    end
  end
end

-- 1.5.00121: fuer die Questlog voll Frage der Route (Optimizer, Knopf Ablehnen)
ns.LogAbandonQuest = Abandon

local clean
-- 19.11: "Questlog aufräumen" (Hinweis, Warnung, Meine Route) oeffnet das Fenster mit Haken (ns.AutoLogCleanup)
function ns.ShowLogCleanup()
  if ns.AutoLogCleanup then return ns.AutoLogCleanup(true) end
  return ns.ShowLogCleanupOld()
end
function ns.ShowLogCleanupOld()
  local list = ns.LogCleanup()
  if #list == 0 then ns.Print(TR"Nichts zum Aufräumen, alle Quests im Log lohnen sich."); return end
  if not clean then
    local f = CreateFrame("Frame", "TaurenRouteCleanup", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetFrameStrata("FULLSCREEN")
    f:SetPoint("CENTER", 0, 40)
    if ns.Skin then ns.Skin(f, "window") end
    f:EnableMouse(true); f:SetMovable(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f.title = f:CreateFontString(nil, "OVERLAY", ns.FontName("GameFontNormal"))
    f.title:SetPoint("TOPLEFT", 12, -10)
    f.title:SetText(TR"Questlog aufräumen")
    f.rows = {}
    f.close = (ns.T and ns.T.Button(f) or CreateFrame("Button", nil, f, "UIPanelButtonTemplate"))
    f.close:SetSize(100, 22); f.close:SetPoint("BOTTOM", 0, 10); f.close:SetText(TR"Fertig")
    f.close:SetScript("OnClick", function() f:Hide() end)
    f.all = (ns.T and ns.T.Button(f, "", 140, 22, true) or CreateFrame("Button", nil, f, "UIPanelButtonTemplate"))
    f.all:SetSize(160, 22); f.all:SetPoint("BOTTOMLEFT", 12, 10); f.all:SetText(TR"Alle unnötigen abbrechen")
    f.close:ClearAllPoints(); f.close:SetPoint("BOTTOMRIGHT", -12, 10)
    clean = f
  end
  local f = clean
  for i, q in ipairs(list) do
    local r = f.rows[i]
    if not r then
      r = CreateFrame("Frame", nil, f)
      r:SetSize(420, 22)
      r.text = r:CreateFontString(nil, "OVERLAY", ns.FontName("GameFontHighlightSmall"))
      r.text:SetPoint("LEFT", 0, 0); r.text:SetWidth(320); r.text:SetJustifyH("LEFT"); r.text:SetWordWrap(false)
      r.btn = (ns.T and ns.T.Button(r) or CreateFrame("Button", nil, r, "UIPanelButtonTemplate"))
      r.btn:SetSize(90, 20); r.btn:SetPoint("RIGHT", 0, 0); r.btn:SetText(TR"Abbrechen")
      f.rows[i] = r
    end
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", 12, -34 - (i - 1) * 24)
    r.text:SetText(("|cff9d9d9d[%d]|r %s  |cffff9030%s|r"):format(q.level or 0, q.title, q.why))
    r.btn:Enable()
    r.btn:SetScript("OnClick", function(self)
      if Abandon(q.id) then
        ns.Print(TR"Abgebrochen: " .. q.title)
        self:Disable()
        r.text:SetText("|cff6d6d6d" .. q.title .. TR" (abgebrochen)|r")
      end
    end)
    r:Show()
  end
  for k = #list + 1, #f.rows do f.rows[k]:Hide() end
  f.all:SetScript("OnClick", function()
    -- abbrechen laesst sich nicht rueckgaengig machen: erst fragen
    ns.Confirm((TR"Alle %d Quests in der Liste abbrechen?\n\nDas lässt sich nicht rückgängig machen."):format(#list), TR"Abbrechen", function()
      local n = 0
      for i, q in ipairs(list) do
        if Abandon(q.id) then
          n = n + 1
          local r = f.rows[i]
          if r then r.btn:Disable(); r.text:SetText("|cff6d6d6d" .. q.title .. TR" (abgebrochen)|r") end
        end
      end
      ns.Print((TR"%d Quests abgebrochen."):format(n))
      if ns.db then ns.db.stepChanged = nil end
    end, TR"Behalten")
  end)
  f:SetSize(444, 76 + #list * 24)
  f:Show()
end

-- 19.11 (Sascha): Log voll: nach Bestaetigung aufraeumen. Fenster mit Warnung und allen Quests, die die Route nicht
-- braucht (Gegner noch zu hoch, grau, Abgabe weit weg, Gruppenquest solo, lohnt sich nicht). Vor jeder Quest ein Haken
-- (am Anfang alle an): nur Quests mit Haken werden abgebrochen. Fragt hoechstens alle 30 Minuten von selbst
local autoAskAt, autoF = -1e9, nil
function ns.AutoLogCleanup(byHand)
  local T = ns.T
  if not (T and T.Popup and ns.LogCleanup) then return end
  if InCombatLockdown and InCombatLockdown() then return end
  if not byHand and GetTime() - autoAskAt < 1800 then return end
  local list = ns.LogCleanup()
  if #list == 0 then if byHand then ns.Print(TR"Nichts zum Aufräumen, alle Quests im Log lohnen sich.") end return end
  autoAskAt = GetTime()
  if not autoF then
    local f = T.Popup("ForeverWegweiserAutoClean", 440, TR"Questlog voll")
    f.rows = {}
    f.yes = T.Button(f, TR"Ausgewählte abbrechen", 170, 24, true)
    f.yes:SetPoint("BOTTOMRIGHT", -14, 12)
    f.no = T.Button(f, TR"Behalten", 120, 24)
    f.no:SetPoint("BOTTOMLEFT", 14, 12)
    f.no:SetScript("OnClick", function() f:Hide() end)
    autoF = f
  end
  local f = autoF
  f.body:SetText(TR"Diese Quests braucht die Route nicht oder noch nicht. Quests mit Haken werden abgebrochen, das geht nicht rückgängig. Ohne Haken bleibt die Quest.")
  local top = (f.body:GetStringHeight() or 30) + 50
  local pick = {}
  for k, q in ipairs(list) do
    local r = f.rows[k]
    if not r then
      r = CreateFrame("Frame", nil, f)
      r:SetSize(412, 22)
      r.cb = T.CheckButton(r)
      r.cb:SetSize(22, 22); r.cb:SetPoint("LEFT", 0, 0)
      r.text = r:CreateFontString(nil, "OVERLAY", ns.FontName("GameFontHighlightSmall"))
      r.text:SetPoint("LEFT", r.cb, "RIGHT", 4, 0); r.text:SetPoint("RIGHT", r, "RIGHT", 0, 0)
      r.text:SetJustifyH("LEFT"); r.text:SetWordWrap(false)
      f.rows[k] = r
    end
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", 14, -top - (k - 1) * 24)
    r.text:SetText(("|cff9d9d9d[%d]|r %s  |cffff9030%s|r"):format(q.level or 0, q.title, q.why))
    pick[k] = true
    r.cb:SetChecked(true)
    r.cb:SetScript("OnClick", function(self) pick[k] = self:GetChecked() and true or false end)
    r:Show()
  end
  for k = #list + 1, #f.rows do f.rows[k]:Hide() end
  f.yes:SetScript("OnClick", function()
    f:Hide()
    local n = 0
    for k, q in ipairs(list) do if pick[k] and Abandon(q.id) then n = n + 1 end end
    ns.Print((TR"%d Quests abgebrochen."):format(n))
    if ns.TestLog then ns.TestLog("QUEST", ("Questlog aufgeraeumt: %d von %d Quests abgebrochen"):format(n, #list)) end
    if n > 0 and ns.AutoOpt and C_Timer then C_Timer.After(2, function() ns.AutoOpt("auto") end) end
  end)
  if ns.TestLog then ns.TestLog("QUEST", ("Questlog voll: Aufraeumen vorgeschlagen, %d Quests"):format(#list)) end
  f:SetHeight(top + #list * 24 + 50)
  f:Show()
end

-- Log fast voll? einmal Bescheid sagen
-- 17.9: einmal, wenn das Log voll wird, danach erst wieder nach 30 Min (vorher alle 5 Min, Dungeon Test: 3x im Chat)
local lastWarn, fullNow = -9999, false
local lf = CreateFrame("Frame")
ns.RegEv(lf, "QUEST_LOG_UPDATE")
lf:SetScript("OnEvent", function()
  if not (GetNumQuestLogEntries or ns.QLogNum) then return end
  local _, n
  if ns.QLogNum then _, n = ns.QLogNum() else _, n = GetNumQuestLogEntries() end   -- 1.5.00031 (A250)
  n = ns.Plain and ns.Plain(n) or n
  if type(n) ~= "number" then return end
  local max = ns.LogMax()
  if n < ns.LogWarn() - 1 then fullNow = false; return end
  if n >= ns.LogWarn() and (not fullNow or GetTime() - lastWarn > 1800) then
    fullNow = true
    lastWarn = GetTime()
    ns.Print((TR"|cffffd100Questlog fast voll (%d von %d).|r Unter Meine Route, Planen: Questlog aufräumen."):format(n, max))
  end
end)

function ns.TourBusy() return busy end

-- Ganze Route bis zum Maximallevel (dauert laenger, nur auf Wunsch)
function ns.TourTo60()
  local max = (GetMaxPlayerLevel and GetMaxPlayerLevel()) or 60
  local L = UnitLevel("player")
  if L >= max then ns.Print(TR"Du bist schon auf dem Maximallevel."); return end
  ns.Print((TR"Rechne die ganze Route bis Level %d. Das dauert etwas, das Spiel läuft dabei normal weiter."):format(max))
  ns.Optimize(max, function(opt)
    if opt and ns.db then ns.db.optMode = true; opt.full = true end
    ns.Print(opt and (TR"Route bis Level %d fertig: %d Schritte."):format(max, #opt.steps) or TR"Route bis 60 ging nicht.")
    if ns.RefreshBig then ns.RefreshBig() end
  end, { full = true })
end
