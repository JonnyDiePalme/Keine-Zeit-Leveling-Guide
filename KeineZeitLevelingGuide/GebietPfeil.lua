-- GebietPfeil.lua (B 27.11., A346 d, Schalter V11.CLUSTER, Standard aus): Verbindung zwischen Pfeil (Arrow.lua) und der
-- Gebiets Logik (Gebiet.lua). Nur wenn ns.V11.CLUSTER an ist und der aktuelle Schritt ein Ziel (Kill oder Sammeln) ist.
-- Nimmt den aktuellen Ziel Schritt und die naechsten Ziel Schritte der Route (bis 6) auf derselben Karte, deren Quest im Log ist.
-- Punkte je Ziel: die Runde des Schritts (rund, Fundorte vom Planer), sonst der Schritt Ort. Daraus macht Gebiet.lua Haufen,
-- erkennt das Gebiet (Laufzeit 35 s um den Spieler, ab 2 Zielen) und fuehrt den Pfeil im Rundgang. Zurueckgestellte Gebiete
-- (alle Haufen gesperrt oder zu langsam) bleiben 10 Min aus, dann zeigt der Pfeil wie bisher. 00041c: dazu kommen ihre Ziel
-- Teile in der Route hinter die naechsten Schritte derselben Karte (ns.OptClusterLater, Schalter V11.CLUSTER_PLAN, Standard an).
-- Gibt x, y (Karte des Spielers) und einen Zusatz Text zurueck, sonst nil (dann Pfeil wie bisher).
local ADDON, ns = ...
local TR = ns.TR or function(s) return s end
local GP = { st = nil, ids = nil, aus = {}, wechsel = 0, letzt = 0 }
ns.GebietPfeilStand = GP

local NACH = 6            -- so viele Schritte nach dem aktuellen schaut das Gebiet an
local AUS_S = 600         -- zurueckgestellt: so lange nicht wieder
local NEU_S = 1           -- hoechstens so oft rechnen
-- 1.5.00041k (A377, R cluster_einstellung 3): Einstellungen des Gebiets als Schalter Werte fuer die Sim Varianten.
-- V11.CL_NEU_S (Rundgang neu alle so viele s, 1e9 = nie), V11.CL_HALTE_S, V11.CL_GEWINN_ANT, V11.CL_GEWINN_YD, V11.CL_LEER_S,
-- V11.CL_RADIUS_S (Gebiet Groesse als Laufzeit). Nicht gesetzt = wie gebaut (Gebiet.lua G.CFG)
local CL_MAP = { NEU_S = "CL_NEU_S", HALTE_S = "CL_HALTE_S", GEWINN_ANT = "CL_GEWINN_ANT", GEWINN_YD = "CL_GEWINN_YD",
                 LEER_S = "CL_LEER_S", RADIUS_S = "CL_RADIUS_S" }

local function Size(m)
  local w = ns.WorldDist and ns.WorldDist({ m, 0, 0 }, { m, 1, 0 })
  local h = ns.WorldDist and ns.WorldDist({ m, 0, 0 }, { m, 0, 1 })
  if not (w and h and w > 0 and h > 0) then w, h = 3000, 2000 end
  return w, h
end
local function Zahl(a)
  local t = ns.OptCountText and ns.OptCountText(a) or ""
  local x, y = t:match("^(%d+)/(%d+)")
  if x then return tonumber(x), tonumber(y) end
  return 0, math.max(1, (not a.guess and a.count) or 1)
end
local function Kurz(t)
  t = tostring(t or "?"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  if #t > 22 then t = t:sub(1, 21) .. "." end
  return t
end
local function Id(a) return ("%s:%s"):format(tostring(a.qid), tostring(a.obj or a.item or "")) end

-- Ziele fuer das Gebiet sammeln: aktueller Schritt und die naechsten, nur Ziele (O) im Log, nicht fertig, gleiche Karte
local function Sammeln(mapID, w, h)
  local db = ns.db
  local opt = db and db.opt
  if not (opt and opt.steps) then return nil end
  local i0 = opt.idx or 1
  local out, ids = {}, {}
  for i = i0, math.min(#opt.steps, i0 + NACH) do
    local s = opt.steps[i]
    if s and s.map == mapID then
      for _, a in ipairs(s.acts or {}) do
        if a.k == "O" and a.qid and not a.dungeon and not a.cls and ns.logProgress and ns.logProgress[a.qid]
          and not (ns.OptActDone and ns.OptActDone(a)) and not ids[Id(a)] then
          local have, need = Zahl(a)
          local pts = {}
          if type(s.rund) == "table" and #s.rund >= 1 then
            for _, p in ipairs(s.rund) do if tonumber(p[1]) and tonumber(p[2]) then pts[#pts + 1] = { p[1] * w, p[2] * h } end end
          end
          if #pts == 0 and s.x and s.y then pts[1] = { s.x * w, s.y * h } end
          local dur = tonumber(s.dur or a.dur or a.pdur) or 60
          ids[Id(a)] = a
          out[#out + 1] = { id = Id(a), name = Kurz(a.obj or a.quest), need = need, have = have, pts = pts,
                            benannt = (#pts <= 1 and need <= 1), sekJe = math.max(10, dur / math.max(1, need - have)) }
        end
      end
    end
  end
  return out, ids
end

function ns.GebietPfeil(ca, stp, mapID, px, py)
  local V = ns.V11
  -- 1.5.00041o (A378): Cluster standardmaessig an (V11.CLUSTER), /kzcluster schaltet je Charakter aus (ns.db.clusterAus)
  local an = V and V.CLUSTER and not (ns.db and ns.db.clusterAus)
  if not (an and ns.Gebiet and ca and ca.k == "O" and mapID and px) then GP.st = nil; return nil end
  if IsInGroup and IsInGroup() then GP.st = nil; return nil end   -- Review 6.5: in der Gruppe zuerst aus
  local G = ns.Gebiet
  if G.CFG then for k, v in pairs(CL_MAP) do if V[v] ~= nil then G.CFG[k] = V[v] end end end
  local now = GetTime and GetTime() or 0
  local w, h = Size(mapID)
  local id = Id(ca)
  if (GP.aus[id] or 0) > now then return nil end
  -- bestehendes Gebiet weiter, wenn der aktuelle Schritt darin vorkommt, sonst neu erkennen
  if not (GP.st and GP.ids and GP.ids[id] and GP.map == mapID) then
    local ziele, ids = Sammeln(mapID, w, h)
    local gb = ziele and G.Erkenne(ziele, { px * w, py * h }, ns.speed or 7)
    if not gb then GP.st = nil; return nil end
    local drin = {}
    for _, z in ipairs(gb.ziele) do drin[z.id] = true end
    if not drin[id] then GP.st = nil; return nil end
    local xp = (UnitXP and UnitXP("player") or 0) + (UnitLevel and UnitLevel("player") or 0) * 1e7
    GP.st, GP.ids, GP.map, GP.wechsel = G.Neu(gb, { t = now, x = px * w, y = py * h, xp = xp }), drin, mapID, 0
    GP.fortT, GP.fortSum, GP.fortXp = now, nil, nil
    if ns.TestLog then
      local n = {}
      for _, z in ipairs(gb.ziele) do n[#n + 1] = ("%s %d/%d"):format(z.name, z.have, z.need) end
      ns.TestLog("PFEIL", ("Gebiet an: %d Ziele, %d Haufen (%s)"):format(#gb.ziele, #gb.haufen, table.concat(n, ", ")))
    end
  end
  -- Eingang: Zeit, Position, Kampf, XP, Zaehler je Ziel
  local zaehler = {}
  local db = ns.db
  local opt = db and db.opt
  local i0 = opt and opt.idx or 1
  for i = i0, math.min(opt and #opt.steps or 0, i0 + NACH) do
    local s = opt.steps[i]
    for _, a in ipairs(s and s.acts or {}) do
      if a.k == "O" and GP.ids[Id(a)] then
        local have, need = Zahl(a)
        if ns.OptActDone and ns.OptActDone(a) then have = math.max(have, need) end
        zaehler[Id(a)] = have
      end
    end
  end
  local kampf = UnitAffectingCombat and ns.Api and ns.Api.U and ns.Api.U(UnitAffectingCombat, "player") and true or false
  local xp = (UnitXP and UnitXP("player") or 0) + (UnitLevel and UnitLevel("player") or 0) * 1e7
  -- 1.5.00041t (A378 2, Variante G, Schalter V11.CL_GEDRAENGE_ZURUECK = Sekunden, Standard aus): im Gedraenge zurueck auf den
  -- normalen Pfeil. Kein Fortschritt (kein Zaehler und keine XP) so lange im Gebiet: Gebiet 10 Min aus, Pfeil wie bisher
  local gz = tonumber(V.CL_GEDRAENGE_ZURUECK)
  if gz and gz > 0 then
    local sum = 0
    for _, v in pairs(zaehler) do sum = sum + (tonumber(v) or 0) end
    if sum ~= GP.fortSum or xp ~= GP.fortXp then GP.fortT, GP.fortSum, GP.fortXp = now, sum, xp end
    if now - (GP.fortT or now) > gz then
      for k in pairs(GP.ids) do GP.aus[k] = now + AUS_S end
      if ns.TestLog then ns.TestLog("PFEIL", ("Gebiet zurueckgestellt: Gedraenge, %d s ohne Fortschritt, normaler Pfeil"):format(math.floor(now - GP.fortT))) end
      GP.st, GP.ids = nil, nil
      return nil
    end
  end
  local aus = G.Schritt(GP.st, { t = now, x = px * w, y = py * h, kampf = kampf, xp = xp, zaehler = zaehler })
  if aus.fertig or aus.zurueck then
    if aus.zurueck then for k in pairs(GP.ids) do GP.aus[k] = now + AUS_S end end
    -- 00041c (A355 Planer Teil): zurueckgestellt heisst auch in der Route hinten anstellen (nur mit V11.CLUSTER_PLAN, Standard an)
    if aus.zurueck and V.CLUSTER_PLAN ~= false and ns.OptClusterLater then pcall(ns.OptClusterLater, GP.ids, GP.map) end
    if ns.TestLog then ns.TestLog("PFEIL", ("Gebiet %s: %s, %d Wechsel"):format(aus.fertig and "fertig" or "zurueckgestellt", tostring(aus.grund), aus.wechsel or 0)) end
    GP.st, GP.ids = nil, nil
    return nil
  end
  if (aus.wechsel or 0) ~= GP.wechsel then
    GP.wechsel = aus.wechsel or 0
    if ns.TestLog then ns.TestLog("PFEIL", ("Gebiet Wechsel %d zu %s: %s"):format(GP.wechsel, tostring(aus.zielName), tostring(aus.grund))) end
  end
  if not aus.ziel then return nil end
  local txt = ("\n|cff9d9d9d" .. TR"Hier %d Ziele: %s" .. "|r"):format(aus.offen or 0, table.concat(aus.liste or {}, ", "))
  return aus.ziel[1] / w, aus.ziel[2] / h, txt
end

-- 1.5.00041o (A378): /kzcluster schaltet den Cluster fuer diesen Charakter aus oder wieder an (Standard an)
SLASH_KZCLUSTER1 = "/kzcluster"
SlashCmdList = SlashCmdList or {}
SlashCmdList["KZCLUSTER"] = function()
  if not ns.db then return end
  ns.db.clusterAus = not ns.db.clusterAus
  GP.st = nil
  local t = ns.db.clusterAus and "aus" or "an"
  if ns.Print then ns.Print("Cluster " .. t) elseif print then print("Keine Zeit Leveling Guide: Cluster " .. t) end
  if ns.TestLog then ns.TestLog("PFEIL", "Cluster " .. t) end
end
