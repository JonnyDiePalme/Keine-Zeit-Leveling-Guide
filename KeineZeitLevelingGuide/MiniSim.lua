local ADDON, ns = ...
local TR = ns.TR
-- 1.5.00008 (A073 Punkt 2, S Ja 19:29): Mini Sim im Spiel. Der Charakter bleibt stehen. Vom echten Stand (Level, Log,
-- erledigte Quests, Flugpunkte, Ort) werden 2 bis 3 Level vorgerechnet, genau wie der Sim es macht (ns.Optimize mit
-- opts.sim, die Route wird dabei NICHT ersetzt). Ausgabe kurz im Chat und im Log (Zeilen MINISIM | ...).
-- Szenarien: andere Start Orte und Level (Tabelle KZLG_MINISIM aus dem Testpaket, sonst ns.MINISIM_SZENARIEN unten).
-- Speichertest: 5 Min Zuwachs nur unser Addon gegen alle Addons (Zeile SPEICHER).
-- Aufruf: /klgsim (3 Level), /klgsim 2, /klgsim alle (alle Szenarien), /klgsim speicher. Aus dem Test Addon: ns.MiniSim(...)

local function Log(txt) if ns.TestLog then ns.TestLog("MINISIM", txt) end end
local function Say(txt) if ns.Print then ns.Print(txt) else print(txt) end end
local function Ms() return debugprofilestop and debugprofilestop() or ((GetTime and GetTime() or 0) * 1000) end

-- Vorlage fuer K (eigene Liste als KZLG_MINISIM = { { name =, map =, x =, y =, L =, ziel = }, ... } im Testpaket)
-- Orte aus Polestar forever-db (spawn plus ui_map) und unseren Daten, A079. voll_log = 40 Quests aus der jetzigen Route ins Log
ns.MINISIM_SZENARIEN = ns.MINISIM_SZENARIEN or {
  { name = "Tanaris nach Un Goro", map = 1446, x = 0.27, y = 0.57, L = 48 },
  { name = "Menethil Schiff (Sumpfland)", map = 1437, x = 0.05, y = 0.63, L = 22 },
  { name = "Skyborne Start Allianz (Zephras)", map = 2665, x = 0.666, y = 0.799, L = 1 },
  { name = "Skyborne Start Horde (Zephras)", map = 2665, x = 0.592, y = 0.797, L = 1 },
  { name = "Voller Log 40 (Brachland)", map = 1413, x = 0.52, y = 0.30, L = 16, voll_log = true },
  { name = "Gesucht Tafel Hogger (Wald von Elwynn)", map = 1429, x = 0.245, y = 0.747, L = 10 },
  { name = "Gesucht Tafel Arnak (Tausend Nadeln)", map = 1441, x = 0.46, y = 0.509, L = 28 },
  { name = "Item Start Drop Teldrassil (Moosherz)", map = 1438, x = 0.424, y = 0.378, L = 11 },
  { name = "Item Start Drop Mulgore (Daemonen Umhang)", map = 1412, x = 0.471, y = 0.477, L = 11 },
}
local function Dist(a, b)
  if not (a and b and a.wx and b.wx) then return nil end
  return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2)
end

-- Auswertung eines gerechneten Plans
local function Auswerten(name, opt, ms, L0)
  if not (opt and type(opt.steps) == "table") then
    Log(("%s | kein Plan (Rechnung gab nichts zurueck) | %d ms"):format(name, ms)); Say(("Mini Sim %s: kein Plan."):format(name)); return
  end
  local st = opt.steps
  local zWechsel, zZurueck, weit = 0, 0, 0
  local gesehen, lastMap = {}, nil
  local grindS, quests, jeLvl = 0, 0, {}
  local itemA, objA, dropA, kaufA = 0, 0, 0, 0
  local prev
  for _, s in ipairs(st) do
    if s.map ~= lastMap then
      if lastMap then zWechsel = zWechsel + 1; if gesehen[s.map] then zZurueck = zZurueck + 1 end end
      if lastMap then gesehen[lastMap] = true end
      lastMap = s.map
    end
    local d = Dist(prev, s)
    if d and d > 1500 then weit = weit + 1 end
    prev = s
    for _, a in ipairs(s.acts or {}) do
      if a.k == "G" then grindS = grindS + (a.min or 0) * 60 end
      if a.k == "T" then quests = quests + 1; local l = math.floor(s.lvl or L0); jeLvl[l] = (jeLvl[l] or 0) + 1 end
      if a.k == "A" and a.startItem then itemA = itemA + 1; if a.startArt == "kauf" then kaufA = kaufA + 1 end end
      if a.k == "A" and a.objGeber then objA = objA + 1 end
      if a.k == "O" and a.startDrop then dropA = dropA + 1 end
    end
  end
  local sec = opt.sec or 0
  local lv = {}
  for l = math.floor(L0), math.floor(opt.to or L0) do if jeLvl[l] then lv[#lv + 1] = l .. ":" .. jeLvl[l] end end
  Log(("%s | Level %d bis %.1f | Rechenzeit %d ms | %d Schritte | %d Min Spielzeit | Grind %d Prozent | Quests %d | je Level %s"):format(
    name, L0, opt.to or 0, ms, #st, math.floor(sec / 60), sec > 0 and math.floor(grindS / sec * 100) or 0, quests, table.concat(lv, " ")))
  Log(("%s | Zonen Wechsel %d, davon zurueck in eine Zone %d | weite Spruenge ueber 1500 yd %d"):format(name, zWechsel, zZurueck, weit))
  Log(("%s | Item Start Annehmen %d (Kauf %d), Drop Schritte %d, Objekt Geber %d"):format(name, itemA, kaufA, dropA, objA))
  Say(("Mini Sim %s: %d ms, L%d bis %.1f, %d Min, Grind %d %%, %d Quests, %d Zonen Wechsel (%d zurueck), Item Start %d, Drop %d."):format(
    name, ms, L0, opt.to or 0, math.floor(sec / 60), sec > 0 and math.floor(grindS / sec * 100) or 0, quests, zWechsel, zZurueck, itemA, dropA))
end

-- eine Rechnung; fertig(opt) danach
local function Rechne(name, sim, ziel, fertig)
  if not ns.Optimize then Say("Mini Sim: Optimizer fehlt."); return end
  if ns.OptBusy and ns.OptBusy() then Say(TR"Mini Sim: die Route rechnet gerade, bitte gleich nochmal."); if fertig then fertig() end; return end
  local base = (ns.db and ns.db.opt and ns.db.opt.opts) or {}
  local o = {}
  for k, v in pairs(base) do o[k] = v end
  o.sim = sim
  o.minisim = true
  local t0 = Ms()
  if ns.TestLogWhy then ns.TestLogWhy("Test Szenario") end   -- 1.5.00029 (Review D1.8)
  ns.Optimize(ziel, function(opt)
    local ok, err = pcall(Auswerten, name, opt, math.floor(Ms() - t0), sim.L)
    if not ok then Log(name .. " | Fehler in der Auswertung: " .. tostring(err)) end
    if fertig then fertig(opt) end
  end, o)
end

local function JetztSim()
  local map = ns.PlayerMap and ns.PlayerMap()
  local pos = map and C_Map.GetPlayerMapPosition(map, "player")
  if not pos then return nil end
  local x, y = pos:GetXY()
  local L = UnitLevel("player")
  local xp = (ns.xpTotal and ns.xpTotal[L] or 0) + (ns.Plain and ns.Plain(UnitXP("player")) or UnitXP("player") or 0)
  if ns.ReadLog then pcall(ns.ReadLog) end
  local log = {}
  for qid in pairs(ns.logProgress or {}) do log[qid] = true end
  return { map = map, x = x, y = y, L = L, xp = xp, sec = 1, done = {}, log = log, prog = ns.logProgress,
    trained = ns.db and ns.db.trainedAt or 0 }
end

function ns.MiniSim(arg)
  arg = arg and tostring(arg):lower() or ""
  if arg == "speicher" then return ns.MiniSimSpeicher() end
  if arg == "alle" then
    local liste = (type(KZLG_MINISIM) == "table" and KZLG_MINISIM) or ns.MINISIM_SZENARIEN
    local i = 0
    local function Weiter()
      i = i + 1
      local sz = liste[i]
      if not sz then Say(("Mini Sim: %d Szenarien fertig, Zeilen MINISIM im Log."):format(i - 1)); return end
      local L = sz.L or UnitLevel("player")
      local sim = { map = sz.map, x = sz.x or 0.5, y = sz.y or 0.5, L = L, xp = (ns.xpTotal and ns.xpTotal[L] or 0), sec = 1, done = {}, log = {}, trained = L }
      if sz.voll_log then
        -- 40 Quests ins Log: die naechsten angenommenen Quests aus der jetzigen Route (sonst bleibt es leer)
        local n = 0
        for _, st in ipairs((ns.db and ns.db.opt and ns.db.opt.steps) or {}) do
          for _, a in ipairs(st.acts or {}) do
            if a.k == "A" and a.qid and not sim.log[a.qid] and n < 40 then sim.log[a.qid] = true; n = n + 1 end
          end
        end
        sim.voll = n
      end
      Rechne(sz.name or ("Szenario " .. i), sim, sz.ziel or (L + 2), function() if C_Timer then C_Timer.After(1, Weiter) else Weiter() end end)
    end
    Say(("Mini Sim: %d Szenarien, der Charakter bleibt stehen ..."):format(#liste))
    Weiter()
    return
  end
  local n = tonumber(arg) or 3
  n = math.max(1, math.min(5, n))
  local sim = JetztSim()
  if not sim then Say(TR"Mini Sim: keine Position (im Dungeon?)."); return end
  Say(("Mini Sim: rechne %d Level ab hier, der Charakter bleibt stehen ..."):format(n))
  Rechne("jetzt", sim, math.min((GetMaxPlayerLevel and GetMaxPlayerLevel()) or 60, sim.L + n), nil)
end

-- Speichertest 5 Min: nur unser Addon gegen alle
function ns.MiniSimSpeicher(sek)
  if not (UpdateAddOnMemoryUsage and GetAddOnMemoryUsage) then Say("Speichertest: das Spiel gibt keine Speicher Werte."); return end
  sek = sek or 300
  local function Messen()
    UpdateAddOnMemoryUsage()
    local unser, alle = GetAddOnMemoryUsage(ADDON) or 0, 0
    local nA = (C_AddOns and C_AddOns.GetNumAddOns and C_AddOns.GetNumAddOns()) or (GetNumAddOns and GetNumAddOns()) or 0
    for i = 1, nA do alle = alle + (GetAddOnMemoryUsage(i) or 0) end
    return unser, alle
  end
  local u0, a0 = Messen()
  Say(("Speichertest: %d Sek, Start unser %.0f KB, alle %.0f KB."):format(sek, u0, a0))
  if ns.TestLog then ns.TestLog("SPEICHER", ("Mini Sim Start | unser %.0f KB | alle %.0f KB"):format(u0, a0)) end
  C_Timer.After(sek, function()
    local u1, a1 = Messen()
    local m = sek / 60
    local txt = ("Mini Sim Ende %d Sek | unser %.0f KB (+%.0f KB, %.0f KB je Min) | alle %.0f KB (+%.0f KB, %.0f KB je Min) | Anteil unser am Zuwachs %d Prozent"):format(
      sek, u1, u1 - u0, (u1 - u0) / m, a1, a1 - a0, (a1 - a0) / m, (a1 - a0) > 0 and math.floor((u1 - u0) / (a1 - a0) * 100) or 0)
    if ns.TestLog then ns.TestLog("SPEICHER", txt) end
    Say("Speichertest: " .. txt)
  end)
end

SLASH_KLGMINISIM1 = "/klgsim"
SlashCmdList.KLGMINISIM = function(msg) ns.MiniSim(msg) end
