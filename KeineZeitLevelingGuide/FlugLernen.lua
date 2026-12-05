local ADDON, ns = ...

-- 1.5.00002 (M82, S 17.11. 00:13 und S FEHL 23:44 "Flusslande wird nicht als Flugpunkt erkannt"): Flugmeister beim
-- Oeffnen der Flugkarte erkennen und merken: aktueller Knoten (Flugkarte), NPC Nummer (GUID), deine Position.
-- Grund: einige Forever Knoten (zb Flusslande 3203, 3205, 3242, 3274 bis 3276) haben in den Flug Daten keinen NPC und in
-- den Diensten keinen Flugmeister, dann kannte das Addon sie nie (Spiel 30 bekannt, Addon plante mit 25).
-- Gemerkt je Knoten in db.fmLearn, sofort im Navi und Flug Plan (Lage aus den Flug Daten, sonst deine Position).
-- Geteilt wie Mob, Loot, Positionen (Art f: Knoten > NPC Nummer, ohne Namen, ohne Position), fremde zaehlen erst ab
-- TEILEN_MIN gleichen Meldungen. Es kann immer neue Flugmeister geben: nichts davon ist fest im Code.
ns.FM_LERN = { ON = true, TEILEN_MIN = 3, MAX = 400, MAX_NODE = 100000, MAX_NPC = 10000000 }
local FL = ns.FM_LERN

local function Log(t) if ns.TestLog then ns.TestLog("FLUGM", t) end end
local function NpcId(guid)
  if type(guid) ~= "string" or (issecretvalue and issecretvalue(guid)) then return nil end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind ~= "Creature" then return nil end
  return tonumber(id)
end
local function Knoten(node)
  local T = ns.TAXI
  local k = node and T and T.knoten and T.knoten[node]
  return type(k) == "table" and k or nil
end
local function Learned()
  local db = ns.db
  if not db then return {} end
  db.fmLearn = db.fmLearn or {}
  return db.fmLearn
end

-- NPC zu einem Knoten: eigene Erkennung, sonst geteilt ab TEILEN_MIN gleichen Meldungen
local function SharedNpc(node)
  local S = ns.SharedTable and ns.SharedTable("f")
  local m = S and S[node]
  if type(m) ~= "table" then return nil end
  local cnt, best, bn = {}, nil, 0
  local now = time and time() or 0
  local keep = ((ns.DATA_SHARE and ns.DATA_SHARE.KEEP_DAYS) or 30) * 86400
  for _, e in pairs(m) do
    if type(e) == "table" and e.v and now - (e.t or 0) < keep then
      cnt[e.v] = (cnt[e.v] or 0) + 1
      if cnt[e.v] > bn then best, bn = e.v, cnt[e.v] end
    end
  end
  if best and bn >= FL.TEILEN_MIN then return best, bn end
end
function ns.FmNpcOf(node)
  local e = Learned()[node]
  if type(e) == "table" and e.npc then return e.npc, "eigen" end
  local v = SharedNpc(node)
  if v then return v, "geteilt" end
end

-- Flugmeister Eintrag { map, x, y, name, id } fuer einen gelernten Knoten
local function Entry(node, npc)
  local k = Knoten(node)
  local e = Learned()[node]
  local map, x, y = k and k[1], k and k[2], k and k[3]
  if not (map and x and y) and type(e) == "table" then map, x, y = e.map, e.x, e.y end
  if not (map and x and y) then return nil end
  return { map = map, x = x, y = y, name = (k and ((ns.EN and k[5]) or k[6] or k[5])) or (type(e) == "table" and e.name) or "?", id = npc, fmNode = node }
end

-- alle gelernten Knoten (eigen und geteilt) > NPC
local function AllLearned()
  local out = {}
  for node, e in pairs(Learned()) do if type(e) == "table" and e.npc then out[node] = e.npc end end
  local S = ns.SharedTable and ns.SharedTable("f")
  for node in pairs(S or {}) do
    if not out[node] then local v = SharedNpc(node); if v then out[node] = v end end
  end
  return out
end

-- bestehende Funktionen ergaenzen (Services.lua, Flights.lua laden vorher): nur, wo sie nichts wissen
local function Wrap()
  local origNpc = ns.TaxiNodeNpc
  if origNpc then
    ns.TaxiNodeNpc = function(node)
      local r = origNpc(node)
      if r then return r end
      if FL.ON then return (ns.FmNpcOf(node)) end
    end
  end
  local origById = ns.FlightMasterById
  if origById then
    ns.FlightMasterById = function(id)
      local r = origById(id)
      if r or not (FL.ON and id) then return r end
      for node, npc in pairs(AllLearned()) do
        if npc == id then return Entry(node, npc) end
      end
    end
  end
  local origKnown = ns.KnownFlightMasters
  if origKnown then
    ns.KnownFlightMasters = function()
      local list = origKnown() or {}
      if not FL.ON then return list end
      local known = ns.KnownFP and ns.KnownFP() or (ns.db and ns.db.knownFP) or {}
      local have, out = {}, {}
      for i, f in ipairs(list) do out[i] = f; if f.id then have[f.id] = true end end
      for node, npc in pairs(AllLearned()) do
        if known[npc] and not have[npc] then
          local e = Entry(node, npc)
          if e then out[#out + 1] = e; have[npc] = true end
        end
      end
      return out
    end
  end
end

local function OnTaxi()
  local db = ns.db
  if not (FL.ON and db) then return end
  local ok, err = pcall(function()
    local npc = NpcId(UnitGUID and UnitGUID("npc"))
    local tm = GetTaxiMapID and GetTaxiMapID()
    local all = C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and tm and C_TaxiMap.GetAllTaxiNodes(tm)
    local curS = Enum and Enum.FlightPathState and Enum.FlightPathState.Current
    local cur, curName
    for _, nd in ipairs(type(all) == "table" and all or {}) do
      if type(nd) == "table" and nd.nodeID and curS ~= nil and nd.state == curS then cur, curName = nd.nodeID, nd.name end
    end
    if not cur and TaxiNodeGetType and NumTaxiNodes then
      -- Rueckfall: Knoten Nummer ueber den Slot nicht bekannt, dann nur ueber die Lage in den Flug Daten
      cur = nil
    end
    if not (cur and npc) or cur > FL.MAX_NODE or npc > FL.MAX_NPC then
      Log(("Flugkarte ohne Knoten oder NPC (Knoten %s, NPC %s)"):format(tostring(cur), tostring(npc)))
      return
    end
    local pm = ns.PlayerMap and ns.PlayerMap()
    local pos = pm and C_Map.GetPlayerMapPosition(pm, "player")
    local px, py
    if pos then px, py = pos:GetXY() end
    local L = Learned()
    local k = Knoten(cur)
    local daten = k and (tonumber(k[11]) or 0) > 0
    local alt = L[cur]
    local n = 0
    for _ in pairs(L) do n = n + 1 end
    if not alt and n >= FL.MAX then Log("Liste voll, nicht gemerkt"); return end
    L[cur] = { npc = npc, map = pm, x = px and math.floor(px * 10000 + 0.5) / 10000, y = py and math.floor(py * 10000 + 0.5) / 10000,
      t = time and time() or 0, name = curName }
    db.knownFP = db.knownFP or {}
    local neu = not db.knownFP[npc]
    db.knownFP[npc] = true
    if neu or not alt then
      db.knownFPRev = (db.knownFPRev or 0) + 1
      if ns.TaxiReset then ns.TaxiReset() end
    end
    Log(("%s Knoten %d Zone %s %.3f,%.3f NPC %d (%s%s)"):format(alt and "bekannt" or "neu", cur, tostring(pm), px or 0, py or 0, npc,
      daten and "in Flug Daten" or "nicht in Flug Daten", neu and ", jetzt im Flug Plan" or ""))
  end)
  if not ok then Log("Fehler " .. tostring(err)) end
end

local f = CreateFrame("Frame")
ns.RegEv(f, "TAXIMAP_OPENED")
ns.RegEv(f, "PLAYER_LOGIN")
f:SetScript("OnEvent", function(_, e)
  if e == "PLAYER_LOGIN" then
    Wrap()
    -- teilen: Art f, Knoten > NPC, nur Knoten, die in den Flug Daten keinen NPC haben (die anderen kennt jeder)
    if ns.DataShareAddKind then
      ns.DataShareAddKind("f", function(key, v)
        if not (key and key > 0 and key < FL.MAX_NODE and v and v > 0 and v < FL.MAX_NPC) then return false, "Werte" end
        local k = Knoten(key)
        if not k then return false, "Knoten" end
        return true
      end, function()
        local out = {}
        for node, e in pairs(Learned()) do
          local k = Knoten(node)
          if type(e) == "table" and e.npc and k and (tonumber(k[11]) or 0) == 0 then out[node] = e.npc end
        end
        return out
      end)
    end
  elseif e == "TAXIMAP_OPENED" then
    OnTaxi()
  end
end)
