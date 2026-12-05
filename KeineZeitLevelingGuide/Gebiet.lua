-- Gebiet.lua (B 27.11., A346 a, review\cluster_review.md Abschnitt 1, 2 und 8.2): Gebiets Logik fuer V11.CLUSTER.
-- Reine Logik ohne Spiel Aufrufe: Eingang Position (yd), Zeit (s), Zaehler je Ziel, Kampf ja oder nein, XP gesamt.
-- Ausgang Ziel Punkt, Liste fuer die Anzeige, Grund. Damit laeuft sie im Spiel (Arrow.lua ruft sie), in der Sim und im
-- Drehbuch Test (werkzeuge\gebiet_drehbuch.lua) gleich. Kein Schalter hier, der Schalter V11.CLUSTER sitzt beim Aufrufer.
local ADDON, ns = ...
ns = ns or {}
local G = {}
ns.Gebiet = G

-- Werte als Laufzeit oder im Verhaeltnis, nicht als feste Yard (Review 1.1, 1.2, 1.5, 1.6)
G.CFG = {
  RADIUS_S = 20,        -- Gebiet: Haufen hoechstens so viele Sekunden Laufzeit vom Mittelpunkt (zu Fuss etwa 140 yd). 1.5.00041l: 35 auf 20 (A377 Variante F)
  HAUFEN_YD = 35,       -- Fundorte so nah zusammen sind ein Haufen (wie RUND_CELL_YD heute)
  NAH_YD = 30,          -- am Haufen angekommen
  HALTE_S = 20,         -- ein Pfeil Ziel bleibt mindestens so lange (oder bis erreicht)
  LEER_S = 50,          -- am Haufen so lange ohne Kampf, ohne XP und ohne Zaehler: Haufen leer (A377: 60 getestet, wartet im Gedraenge laenger, bleibt 50)
  LEER_KAMPF_F = 3,     -- mit Kampf, aber kein Zaehler nach 3 mal erwarteter Zeit je Stueck (mindestens LEER_KAMPF_MIN): leer
  LEER_KAMPF_MIN = 120,
  BENANNT_S = 15,       -- benannter Gegner nicht da: nach so vielen Sekunden ohne Kampf weiter, am Ende noch einmal
  SPERRE = { 90, 180, 300 }, -- Sperre je leerem Besuch waechst
  NEU_S = 1e9,          -- Rundgang neu nur aus Anlass (Ziel fertig, leer, Stillstand), kein Takt mehr. 1.5.00041l: 30 auf nie (A377 F)
  GEWINN_ANT = 0.25,    -- neuer Rundgang nur, wenn der Rest Weg so viel kuerzer wird
  GEWINN_YD = 40,       --   oder so viele Yard
  TEMPO_MAX = 3,        -- Abbruch, wenn das Tempo auf mehr als 3 mal Schaetzung hinauslaeuft (erst nach TEMPO_AB s)
  TEMPO_AB = 180,
  MIN_ZIELE = 2,        -- Gebiet erst ab so vielen Zielen
  ANZEIGE_MAX = 4,      -- Liste hoechstens 4 Eintraege, Rest als "+n"
}

local function D(a, b) local dx, dy = a[1] - b[1], a[2] - b[2]; return math.sqrt(dx * dx + dy * dy) end
local function Rest(z) return math.max(0, (z.need or 1) - (z.have or 0)) end

-- Fundorte zu Haufen (einfaches Raster Mittel, Reihenfolge fest, damit es wiederholbar ist)
local function Haufen(pts, r)
  local hs = {}
  for _, p in ipairs(pts or {}) do
    local best, bd
    for _, h in ipairs(hs) do
      local d = D(p, h)
      if d <= r and (not bd or d < bd) then best, bd = h, d end
    end
    if best then
      best.n = best.n + 1
      best[1] = best[1] + (p[1] - best[1]) / best.n
      best[2] = best[2] + (p[2] - best[2]) / best.n
    else
      hs[#hs + 1] = { p[1], p[2], n = 1 }
    end
  end
  return hs
end

-- Erkennen. ziele = { { id, name, need, have, pts = { {x,y} in yd }, benannt, sekJe }, ... }, mitte = {x,y}, speed in yd/s.
-- Ein Ziel macht mit den Haufen mit, die im Gebiet liegen (Review 1.1: Haufen statt ganze Ziele). Es zaehlt als abgedeckt,
-- wenn die Fundorte im Gebiet fuer den Rest reichen oder mindestens die Haelfte seiner Fundorte im Gebiet liegt.
-- art = "haufen" (Standard) oder "ganz" (nur Ziele, deren Fundorte alle im Gebiet liegen, fuer die Treffer Zaehlung)
function G.Erkenne(ziele, mitte, speed, art, radiusS)
  local C = G.CFG
  local R = (radiusS or C.RADIUS_S) * (speed or 7)
  local out = { ziele = {}, haufen = {}, mitte = { mitte[1], mitte[2] }, R = R }
  for _, z in ipairs(ziele or {}) do
    if Rest(z) > 0 and z.pts and #z.pts > 0 then
      local drin, alle = {}, true
      for _, p in ipairs(z.pts) do if D(p, mitte) <= R then drin[#drin + 1] = p else alle = false end end
      local ok
      if art == "ganz" then ok = alle
      else ok = #drin > 0 and (#drin >= Rest(z) or #drin * 2 >= #z.pts or z.benannt) end
      if ok then
        local zi = { id = z.id, name = z.name, need = z.need or 1, have = z.have or 0, benannt = z.benannt, sekJe = z.sekJe or 30 }
        out.ziele[#out.ziele + 1] = zi
        for _, h in ipairs(Haufen(drin, C.HAUFEN_YD)) do
          out.haufen[#out.haufen + 1] = { h[1], h[2], n = h.n, ziel = zi, leerN = 0, sperreBis = 0, besuchT = -1e9 }
        end
      end
    end
  end
  if #out.ziele < C.MIN_ZIELE then return nil end
  return out
end

-- Rundgang: naechster Nachbar ab Spieler, dann 2 opt. Erster Punkt fest (fest = Index im Gebiet, der vorne bleibt)
local function Rundgang(gb, pos, t, fest)
  local C = G.CFG
  local frei = {}
  for i, h in ipairs(gb.haufen) do
    if i ~= fest and (h.sperreBis or 0) <= t and Rest(h.ziel) > 0 then frei[#frei + 1] = i end
  end
  local list, cur = {}, pos
  if fest then list[1] = fest; cur = gb.haufen[fest] end
  while #frei > 0 do
    local bi, bd
    for k, i in ipairs(frei) do
      local d = D(cur, gb.haufen[i])
      if not bd or d < bd then bi, bd = k, d end
    end
    local i = table.remove(frei, bi)
    list[#list + 1] = i; cur = gb.haufen[i]
  end
  -- 2 opt, der erste Punkt bleibt fest (Review 2.5: sonst dreht sich die Laufrichtung)
  local von = fest and 2 or 1
  local P = function(k) if k == 0 then return pos end return gb.haufen[list[k]] end
  local besser = true
  local runden = 0
  while besser and runden < 20 do
    besser, runden = false, runden + 1
    for a = von, #list - 1 do
      for b = a + 1, #list do
        local pa, pa1 = P(a - 1), P(a)
        local pb, pb1 = P(b), (b < #list) and P(b + 1) or nil
        local alt = D(pa, pa1) + (pb1 and D(pb, pb1) or 0)
        local neu = D(pa, pb) + (pb1 and D(pa1, pb1) or 0)
        if neu + 0.01 < alt then
          local i, j = a, b
          while i < j do list[i], list[j] = list[j], list[i]; i, j = i + 1, j - 1 end
          besser = true
        end
      end
    end
  end
  return list
end
local function Laenge(gb, pos, list)
  local s, cur = 0, pos
  for _, i in ipairs(list) do s = s + D(cur, gb.haufen[i]); cur = gb.haufen[i] end
  return s
end

-- Zustand anlegen. gb aus G.Erkenne
function G.Neu(gb, ein)
  local st = { gb = gb, t0 = ein.t, xp = ein.xp or 0, ziel = nil, zielT = ein.t, neuT = -1e9, wechsel = 0, wechselOhne = 0,
               amT = nil, letzterFort = ein.t, letzterKampf = nil, imKampf = false, log = {}, schaetz = 0 }
  for _, z in ipairs(gb.ziele) do st.schaetz = st.schaetz + Rest(z) * (z.sekJe or 30) end
  st.tour = Rundgang(gb, { ein.x, ein.y }, ein.t, nil)
  st.ziel = st.tour[1]
  return st
end

local function Log(st, t, s) st.log[#st.log + 1] = ("%d %s"):format(math.floor(t - st.t0), s) end

-- Ein Schritt. ein = { t, x, y, kampf, xp, zaehler = { [id] = have } }
-- aus = { ziel = {x,y} oder nil, haufen = i, liste = { "A 2/8", ... }, grund, fertig, zurueck, wechsel }
function G.Schritt(st, ein)
  local C, gb, t = G.CFG, st.gb, ein.t
  local pos = { ein.x, ein.y }
  local grund
  -- Zaehler uebernehmen, Fortschritt merken
  local fort = false
  for _, z in ipairs(gb.ziele) do
    local h = ein.zaehler and ein.zaehler[z.id]
    if h and h > (z.have or 0) then z.have = h; fort = true end
  end
  if (ein.xp or 0) > (st.xp or 0) then st.xp = ein.xp; st.letzterKampf = t end
  if ein.kampf then st.letzterKampf = t end
  if fort then st.letzterFort = t end
  -- alles fertig?
  local offen = 0
  for _, z in ipairs(gb.ziele) do if Rest(z) > 0 then offen = offen + 1 end end
  if offen == 0 then Log(st, t, "fertig"); return { fertig = true, grund = "alle Ziele fertig", wechsel = st.wechsel } end
  -- Tempo (Review 1.6): Abbruch nur, wenn es auf mehr als 3 mal Schaetzung hinauslaeuft
  local lauf = t - st.t0
  if lauf > C.TEMPO_AB then
    local erledigt, gesamt = 0, 0
    for _, z in ipairs(gb.ziele) do gesamt = gesamt + (z.need or 1) * (z.sekJe or 30); erledigt = erledigt + (z.have or 0) * (z.sekJe or 30) end
    -- ohne erledigtes Stueck keine Hochrechnung: dann erst, wenn die Laufzeit selbst ueber 3 mal Schaetzung liegt
    local proj = erledigt > 0 and lauf * gesamt / erledigt or (lauf > C.TEMPO_MAX * math.max(st.schaetz, 1) and math.huge or 0)
    if proj > C.TEMPO_MAX * math.max(st.schaetz, 1) and t - st.letzterFort > C.LEER_KAMPF_MIN then
      Log(st, t, "zurueck Tempo"); return { zurueck = true, grund = "zu langsam", wechsel = st.wechsel }
    end
  end
  local h = st.ziel and gb.haufen[st.ziel]
  -- Haufen fertig (sein Ziel fertig): weiter
  local wechseln = false
  if h and Rest(h.ziel) <= 0 then wechseln, grund = true, "Ziel fertig" end
  -- am Haufen: Leer Pruefung (Review 1.2), nur wenn nicht im Kampf
  if h and not wechseln then
    local d = D(pos, h)
    if d <= C.NAH_YD then
      if not st.amT then st.amT = t; h.besuchT = t; st.amFort = st.letzterFort end
      local seitFort = t - math.max(st.letzterFort, st.amT)
      local seitKampf = t - math.max(st.letzterKampf or -1e9, st.amT)
      local leer = false
      if h.ziel.benannt then
        if not ein.kampf and seitKampf >= C.BENANNT_S and seitFort >= C.BENANNT_S then leer = true; grund = "benannt nicht da" end
      elseif not ein.kampf and seitKampf >= C.LEER_S and seitFort >= C.LEER_S then
        leer = true; grund = "Haufen leer"
      elseif seitFort >= math.max(C.LEER_KAMPF_MIN, C.LEER_KAMPF_F * (h.ziel.sekJe or 30)) and not ein.kampf then
        leer = true; grund = "Kampf ohne Fortschritt"
      end
      if leer then
        h.leerN = (h.leerN or 0) + 1
        h.sperreBis = t + C.SPERRE[math.min(#C.SPERRE, h.leerN)]
        st.amT, st.letzterFort = t, t   -- nicht gleich nochmal zaehlen, falls der Aufrufer weiter fragt
        wechseln = true
      elseif fort then
        h.leerN = 0
      end
    else
      st.amT = nil
    end
  end
  -- nie im Kampf wechseln (Review 2.3)
  if wechseln and ein.kampf then wechseln = false; st.warte = grund end
  if not wechseln and st.warte and not ein.kampf then wechseln, grund = true, st.warte end
  if wechseln then st.warte = nil end
  -- neu rechnen: bei Wechsel, oder alle NEU_S (dann nur mit Mindest Gewinn und nie im Haufen, Review 2.2 und 2.4)
  local neuTour
  if wechseln then
    neuTour = Rundgang(gb, pos, t, nil)
    if #neuTour == 0 then
      -- alle Haufen gesperrt: Gebiet zurueckstellen (Review 1.4), nicht zum fernsten laufen
      Log(st, t, "zurueck alle gesperrt"); return { zurueck = true, grund = "alle Haufen gesperrt", wechsel = st.wechsel }
    end
    -- Rueckkehr: nach einem leeren Haufen zuerst der, der am laengsten nicht besucht wurde (Review 1.3), wenn schon alle besucht
    local alleBesucht = true
    for _, i in ipairs(neuTour) do if gb.haufen[i].besuchT < -1e8 then alleBesucht = false end end
    if alleBesucht and #neuTour > 1 then
      local bi, bt = 1, math.huge
      for k, i in ipairs(neuTour) do if gb.haufen[i].besuchT < bt then bi, bt = k, gb.haufen[i].besuchT end end
      local first = table.remove(neuTour, bi)
      neuTour = Rundgang(gb, pos, t, first)
    end
    st.tour, st.neuT = neuTour, t
  elseif t - st.neuT >= C.NEU_S and not st.amT and not ein.kampf and t - st.zielT >= C.HALTE_S then
    local kand = Rundgang(gb, pos, t, nil)
    local alt = {}
    for _, i in ipairs(st.tour) do if (gb.haufen[i].sperreBis or 0) <= t and Rest(gb.haufen[i].ziel) > 0 then alt[#alt + 1] = i end end
    local la, ln = Laenge(gb, pos, alt), Laenge(gb, pos, kand)
    st.neuT = t
    if #kand > 0 and (la - ln >= C.GEWINN_YD or (la > 0 and (la - ln) / la >= C.GEWINN_ANT)) then
      st.tour = kand; wechseln = (kand[1] ~= st.ziel); grund = "kuerzerer Rundgang"
    end
  end
  if wechseln then
    local neu = st.tour[1]
    if neu ~= st.ziel then
      st.wechsel = st.wechsel + 1
      Log(st, t, ("Wechsel zu Haufen %d (%s): %s"):format(neu or 0, neu and gb.haufen[neu].ziel.name or "-", grund or "?"))
      st.ziel, st.zielT, st.amT = neu, t, nil
    end
  end
  h = st.ziel and gb.haufen[st.ziel]
  -- Liste fuer die Anzeige: "Hier 3 Ziele: A 2/8, B 0/6 +1" (Review 6.4)
  local liste, n = {}, 0
  for _, z in ipairs(gb.ziele) do
    if Rest(z) > 0 then
      n = n + 1
      if n <= C.ANZEIGE_MAX then liste[#liste + 1] = ("%s %d/%d"):format(z.name or "?", z.have or 0, z.need or 1) end
    end
  end
  if n > C.ANZEIGE_MAX then liste[#liste + 1] = ("+%d"):format(n - C.ANZEIGE_MAX) end
  return { ziel = h and { h[1], h[2] } or nil, haufen = st.ziel, zielName = h and h.ziel.name, liste = liste, offen = n,
           grund = grund, wechsel = st.wechsel }
end

return G
