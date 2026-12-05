local ADDON, ns = ...
-- 19.32 (Daten Chat, Daten 1): Korrekturen zu den Questie Daten, die die Route sonst falsch rechnet (Dropper Ausreisser,
-- Gegner die keine sind, Items nur aus Objekten). Die Daten stehen in Daten\FWW_Daten_Korrektur.lua (schreibt der Daten
-- Chat oder spaeter der Pflege Automat, kein Code). Die Datei darf fehlen, unbekannte Felder werden ignoriert.
-- Hier bleiben nur Nummern und Arten im Speicher, grund und quelle werden nicht behalten (schwacher PC).
--   ns.DK.quest[id] = { skip = true (allein nicht planen), noFoe = { [npc] = true }, noLvl = { [npc] = true },
--                       pre = { qid, ... } (19.33, vorquest_fehlt: zusaetzliche Vorquests, ODER mit denen von Questie) }
--   ns.DK.item[id]  = { objOnly = true, drop = { [npc] = true }, noFight = true }
--   ns.DK.npc[id]   = { noFoe = true } (19.33, npc[id].kein_gegner: nie ein Gegner, in keiner Quest)
local DK = { quest = {}, item = {}, npc = {}, nQ = 0, nI = 0, nN = 0 }
ns.DK = DK
-- 1.1 (K Stufe B 11): Zeitlimit einer Quest in Sekunden. Aus den Daten (quest[id].zeitlimit_s, schreibt Pr) oder vom
-- Spiel gelernt, sobald die Quest im Log ist (db.questTimer, siehe Quest.lua). nil = kein Zeitlimit bekannt
function ns.QuestTimer(qid)
  if not qid then return nil end
  local e = DK.quest[qid]
  if e and e.timer then return e.timer end
  local db = ns.db
  return db and db.questTimer and db.questTimer[qid] or nil
end

local function List(list)
  if type(list) ~= "table" then return nil end
  local l
  for _, id in ipairs(list) do
    if type(id) == "number" then l = l or {}; l[#l + 1] = id end
  end
  return l
end

local function Set(list)
  if type(list) ~= "table" then return nil end
  local s
  for _, id in ipairs(list) do
    if type(id) == "number" then s = s or {}; s[id] = true end
  end
  return s
end

-- 1.3q (Daten 13, K 17:07, S 17:05): Lueckenfueller aus dem Dungeon Abgleich. Nur gueltige Felder uebernehmen
local function Pos(e)
  local m, x, y = tonumber(e.map), tonumber(e.x), tonumber(e.y)
  if m and x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then return m, x, y end
  return m, nil, nil
end
local function MissQ(e)
  if type(e) ~= "table" or type(e.name) ~= "string" then return nil end
  local m, x, y = Pos(e)
  return { name = e.name, level = tonumber(e.level), min = tonumber(e.min), fac = (e.fraktion == "Alliance" or e.fraktion == "Horde") and e.fraktion or nil,
    geber = type(e.geber) == "string" and e.geber or nil, map = m, x = x, y = y, dungeon = type(e.dungeon) == "string" and e.dungeon or nil }
end
local function MissG(e)
  if type(e) ~= "table" or type(e.name) ~= "string" then return nil end
  local m, x, y = Pos(e)
  return { name = e.name, obj = e.objekt == true or nil, map = m, x = x, y = y, innen = type(e.innen) == "string" and e.innen or nil,
    npc = tonumber(e.npc) }   -- 1.5.00011: NPC Nummer (ATT), Name kommt dann von Questie
end

-- Teil "alle", dann der Teil vom laufenden Client (era oder forever) ersetzt den Eintrag fuer dieselbe Nummer
local mergeOnly = false
-- 1.5.00011: Liste von Volk oder Klassen Nummern zu einer Maske (Bit = Nummer minus 1)
local function MaskOf(list)
  if type(list) ~= "table" then return nil end
  local m = 0
  for _, id in ipairs(list) do if type(id) == "number" and id >= 1 and id <= 40 then m = m + 2 ^ (id - 1) end end
  return m > 0 and m or nil
end
local function Take(part)
  if type(part) ~= "table" then return end
  if type(part.quest) == "table" then
    for id, e in pairs(part.quest) do
      if type(id) == "number" and type(e) == "table" then
        local t = { skip = (e.ueberspringen == true) or nil, noFoe = Set(e.kein_gegner_npc), noLvl = Set(e.dropper_nicht_fuers_level),
          pre = List(e.vorquest_fehlt), timer = (type(e.zeitlimit_s) == "number" and e.zeitlimit_s > 0) and e.zeitlimit_s or nil,
          fac = (e.fraktion == "Alliance" or e.fraktion == "Horde") and e.fraktion or nil,
          -- 1.4zzq (M54, Pr BER 13:25): seiten = "Beide" ueberschreibt die Rassen Maske von Questie (zb Hallen der Thane, 95140)
          both = (e.seiten == "Beide" or e.seiten == "beide") or nil,
          fq = MissQ(e.fehlt_quest), fg = MissG(e.fehlt_geber),
          -- 1.5.00008 (A079): fehlende Abgabe (Name, objekt, map, x, y), gleich wie fehlt_geber
          fa = MissG(e.fehlt_abgabe),
          -- 1.5.00011 (A095, ATT): Vorquests ersetzen (statt Questie), Volk und Klasse Masken (statt Questie)
          preRepl = List(e.vorquest_ersetzen), raceMask = MaskOf(e.rassen), classMask = MaskOf(e.klassen),
          -- 1.4ze (P197): Fest Quest, die in Questies Fest Liste fehlt (Wert = Name vom Fest oder true)
          fest = (e.fest == true or (type(e.fest) == "string" and e.fest ~= "")) and e.fest or nil,
          -- 1.5a (Q1, Pr 01:50): min_level = Mindest Level fuer die Planung (hoeher als Questie, zb Ziel neben starken Gegnern)
          minL = (type(e.min_level) == "number" and e.min_level > 1) and math.floor(e.min_level) or nil }
        if t.skip or t.noFoe or t.noLvl or t.pre or t.timer or t.fac or t.both or t.fq or t.fg or t.fa or t.fest or t.minL or t.preRepl or t.raceMask or t.classMask then
          local alt = DK.quest[id]
          if not alt then DK.nQ = DK.nQ + 1; DK.quest[id] = t
          elseif mergeOnly then for k, v in pairs(t) do if alt[k] == nil then alt[k] = v end end   -- Polestar: nur ergaenzen
          else DK.quest[id] = t end
        end
      end
    end
  end
  if type(part.npc) == "table" then
    for id, e in pairs(part.npc) do
      if type(id) == "number" and type(e) == "table" and e.kein_gegner == true then
        if not DK.npc[id] then DK.nN = DK.nN + 1 end
        DK.npc[id] = { noFoe = true }
      end
    end
  end
  -- 1.4i (P160, Pr P143, K 08:00): Dungeons, die in Questie (dungeons.lua) fehlen oder deren Quests dort keine Zone
  -- haben (Lueckenfueller aus DungeonJournal Abgleich). Liste dungeon = { { key, name_de, min, max, map, x, y, quests } }.
  -- Questie geht vor: kennt Questie den Dungeon, kommen nur fehlende Quests dazu
  if type(part.dungeon) == "table" then
    DK.dungeon = DK.dungeon or {}
    for _, e in ipairs(part.dungeon) do
      if type(e) == "table" and type(e.key) == "string" then
        local qs = {}
        for _, q in ipairs(type(e.quests) == "table" and e.quests or {}) do if type(q) == "number" then qs[#qs + 1] = q end end
        local m, x, y = tonumber(e.map), tonumber(e.x), tonumber(e.y)
        DK.dungeon[#DK.dungeon + 1] = { key = e.key, name = type(e.name_de) == "string" and e.name_de ~= "" and e.name_de or nil,
          min = tonumber(e.min), max = tonumber(e.max), entrance = (m and x and y) and { m, x, y } or nil, quests = qs }
      end
    end
  end
  if type(part.item) == "table" then
    for id, e in pairs(part.item) do
      if type(id) == "number" and type(e) == "table" then
        local t = { objOnly = (e.nur_objekt == true) or nil, drop = Set(e.dropper_entfernen), noFight = (e.kein_kampf == true) or nil }
        if t.objOnly or t.drop or t.noFight then
          if not DK.item[id] then DK.nI = DK.nI + 1 end
          DK.item[id] = t
        end
      end
    end
  end
end

do
  local src = rawget(_G, "FWW_DATEN_KORREKTUR")
  -- grund und quelle (rund 100 KB Text) nicht im Speicher halten
  _G.FWW_DATEN_KORREKTUR = nil
  -- nur im Sim (SCEN gibt es im Spiel nicht): Vergleich mit und ohne Korrektur und mit und ohne neue Dropper Wahl
  -- in einer Kopie des Addons (SCEN.ohneDatenKorrektur, SCEN.ohneDropperWahl)
  local scen = rawget(_G, "SCEN")
  if type(scen) == "table" and scen.ohneDatenKorrektur then src = nil end
  if type(scen) == "table" and scen.ohneDropperWahl then ns.dbgItemLowOff = true end
  local fmt = type(src) == "table" and tonumber(src.format)
  if fmt and fmt >= 1 then
    DK.format = fmt
    DK.stand = type(src.stand) == "string" and src.stand or nil
    -- kurzer Name fuer die Anzeige, zb "Daten 1" aus "2026-10-30 00:30 Daten 1"
    DK.short = DK.stand and DK.stand:match("(Daten%s+%S+)%s*$") or (DK.stand and DK.stand:sub(1, 24)) or tostring(fmt)
    local ok = pcall(function()
      Take(src.alle)
      Take(src.forever) -- 1.2e (P47): nur Forever
    end)
    if not ok then DK.quest, DK.item, DK.npc, DK.nQ, DK.nI, DK.nN, DK.bad = {}, {}, {}, 0, 0, 0, true end
  end
  -- 1.5.00008 (A079): Ergaenzung aus Polestar (Daten\FWW_Daten_Polestar.lua), nie ueber vorhandene Eintraege
  -- 1.5.00011 (A095): Ergaenzung aus ATT (Daten\FWW_Daten_ATT.lua), ebenso nur ergaenzen, Schalter ns.ATT_DK
  local att = rawget(_G, "FWW_DATEN_ATT")
  _G.FWW_DATEN_ATT = nil
  if type(att) == "table" and ns.ATT_DK ~= false and not (type(scen) == "table" and scen.ohneDatenKorrektur) then
    mergeOnly = true
    pcall(function() Take(att.alle); Take(att.forever) end)
    mergeOnly = false
    -- A095 2: altQuests und Breadcrumb Ziele als zusaetzliche "exclusiveTo" (nicht beide planen, Hinweis Quest nur
    -- solange ihr Ziel nicht schon geplant oder erledigt ist)
    DK.excl = {}
    for id, e in pairs(type(att.alt_brot) == "table" and att.alt_brot or {}) do
      if type(id) == "number" and type(e) == "table" then
        local l = {}
        for _, x in ipairs(type(e.alt) == "table" and e.alt or {}) do if type(x) == "number" then l[#l + 1] = x end end
        for _, x in ipairs(type(e.brotkrume_zu) == "table" and e.brotkrume_zu or {}) do if type(x) == "number" then l[#l + 1] = x end end
        if #l > 0 then DK.excl[id] = l end
      end
    end
  end
  local ps = rawget(_G, "FWW_DATEN_POLESTAR")
  _G.FWW_DATEN_POLESTAR = nil
  if type(ps) == "table" and not (type(scen) == "table" and scen.ohneDatenKorrektur) then
    mergeOnly = true
    pcall(function() Take(ps.alle); Take(ps.forever) end)
    mergeOnly = false
  end
  -- 19.33 (Koordination 08:02, Teil A 19.31: alle 7 Ueber Fenster Faelle): NPC 1140 ist das Objekt Ziel "Turm von
  -- Althalaxx", kein echter Gegner (Questie fuehrt es mit Level 123). Fest drin, bis die Daten Datei es als
  -- npc[1140].kein_gegner fuehrt, und auch ohne Daten Datei
  if not DK.npc[1140] then DK.npc[1140] = { noFoe = true }; DK.nN = DK.nN + 1 end
end

-- Hilfen fuer die Route und den Sim (play\pagent.lua nutzt dieselben)
function ns.DKQuest(qid) return qid and DK.quest[qid] or nil end
function ns.DKDungeons() return DK.dungeon or {} end
-- 1.4ze (P197): Fest laut Daten Korrektur (nil = nicht bekannt)
function ns.DKFest(qid) local e = qid and DK.quest[qid]; return e and e.fest or nil end
-- 1.5a (Q1): Mindest Level aus der Daten Korrektur (nil = nur Questie)
function ns.DKMinLevel(qid) local e = qid and DK.quest[qid]; return e and e.minL or nil end
-- 1.3q (Daten 13): Questie geht immer vor. qHas = Questie kennt die Quest (Name) bzw den Geber. Log DATEN einmal je Quest
function ns.DKMissQuest(qid, qHas)
  local e = qid and DK.quest[qid]
  if not (e and e.fq) then return nil end
  if qHas then if ns.DKLog then ns.DKLog("Quest", qid, "fehlt_quest: Questie hat es jetzt") end return nil end
  if ns.DKLog then ns.DKLog("Quest", qid, "fehlt_quest aus Korrektur") end
  return e.fq
end
function ns.DKMissQuestIds()
  local t = {}
  for id, e in pairs(DK.quest) do if e.fq then t[#t + 1] = id end end
  table.sort(t)
  return t
end
-- Geber: fehlt_geber, sonst der Geber einer ganz fehlenden Quest (fehlt_quest geber, map, x, y)
function ns.DKGiver(qid, qHas)
  local e = qid and DK.quest[qid]
  local g = e and (e.fg or (e.fq and e.fq.geber and { name = e.fq.geber, map = e.fq.map, x = e.fq.x, y = e.fq.y }))
  if not g then return nil end
  if qHas then if ns.DKLog then ns.DKLog("Quest", qid, "fehlt_geber: Questie hat es jetzt") end return nil end
  if ns.DKLog then ns.DKLog("Quest", qid, "fehlt_geber aus Korrektur") end
  return g
end
-- 1.5.00011 (A095, ATT): Klassen Maske statt Questie, und ob die Volk/Klasse Werte aus ATT kommen (dann zaehlt das Questie
-- "nicht machbar" nicht mehr, das prueft Volk und Klasse mit seinen eigenen Masken)
local exclMemo = {}
function ns.DKExcl(qid, ex)
  local add = ns.ATT_DK ~= false and DK.excl and qid and DK.excl[qid]
  if not add then return ex end
  local m = exclMemo[qid]
  if m and m.src == ex then return m.out end
  local out, seen = {}, {}
  for _, x in ipairs(type(ex) == "table" and ex or {}) do if not seen[x] then seen[x] = true; out[#out + 1] = x end end
  for _, x in ipairs(add) do if not seen[x] then seen[x] = true; out[#out + 1] = x end end
  exclMemo[qid] = { src = ex, out = out }
  return out
end
function ns.DKClasses(qid, rc)
  local e = qid and DK.quest[qid]
  if e and e.classMask and ns.ATT_DK ~= false then return e.classMask end
  return rc
end
function ns.DKAttMask(qid)
  local e = qid and DK.quest[qid]
  return e and (e.raceMask or e.classMask) and ns.ATT_DK ~= false and true or false
end
-- 1.5.00008 (A079): Abgabe aus der Korrektur, wenn Questie keine Abgabe mit Ort hat
function ns.DKTurnIn(qid)
  local e = qid and DK.quest[qid]
  if not (e and e.fa) then return nil end
  if ns.DKLog then ns.DKLog("Quest", qid, "fehlt_abgabe aus Korrektur") end
  return e.fa
end
-- 1.3p (P96, Daten 12): fraktion fuer Quests ohne Rassen Maske in Questie (zb 1198, Questgeber nur in Darnassus). Gibt die
-- Maske zurueck, die ueberall statt requiredRaces gilt: eigene Maske von Questie bleibt, sonst die alten Voelker der Seite
-- (Forever Voelker ueber ns.RaceOK und die Fraktion). Bits: Volk Id minus 1
local DK_FAC_RACES = { Alliance = { 1, 3, 4, 7 }, Horde = { 2, 5, 6, 8 } }
local DK_FAC_MASK = {}
for f, ids in pairs(DK_FAC_RACES) do local m = 0; for _, r in ipairs(ids) do m = m + 2 ^ (r - 1) end; DK_FAC_MASK[f] = m end
function ns.DKRaces(qid, rr)
  local e = qid and DK.quest[qid]
  if e and e.raceMask and ns.ATT_DK ~= false then return e.raceMask end   -- 1.5.00011 (ATT)
  if e and e.both then
    if ns.DKLog then ns.DKLog("Quest", qid, "seiten Beide") end
    return 0
  end
  if type(rr) == "number" and rr > 0 then return rr end
  if e and e.fac then
    if ns.DKLog then ns.DKLog("Quest", qid, "fraktion") end
    return DK_FAC_MASK[e.fac]
  end
  return rr
end
function ns.DKItem(id) return id and DK.item[id] or nil end
-- npc ist fuer diese Quest kein Gegner (kein_gegner_npc)
function ns.DKNoFoe(qid, npc)
  if npc and DK.npc[npc] and DK.npc[npc].noFoe then return true end
  local e = qid and DK.quest[qid]
  return (e and e.noFoe and npc and e.noFoe[npc]) and true or false
end
-- 19.33 (vorquest_fehlt): Vorquests "eine davon" (preQuestSingle) mit den zusaetzlichen aus der Daten Korrektur.
-- Ohne Eintrag kommt die Liste von Questie unveraendert zurueck. Ergebnis pro Quest gemerkt (kein neuer Speicher pro Aufruf)
local preMemo = {}
function ns.DKPreSingle(qid, single)
  local e = qid and DK.quest[qid]
  if e and e.preRepl and ns.ATT_DK ~= false then return nil end   -- 1.5.00011 (ATT): Vorquests kommen aus preRepl (alle noetig)
  if not (e and e.pre) then return single end
  local m = preMemo[qid]
  if m and m.src == single then return m.out end
  local out, seen = {}, {}
  if type(single) == "table" then for _, id in ipairs(single) do if not seen[id] then seen[id] = true; out[#out + 1] = id end end end
  for _, id in ipairs(e.pre) do if not seen[id] then seen[id] = true; out[#out + 1] = id end end
  preMemo[qid] = { src = single, out = out }
  if ns.DKLog then ns.DKLog("Quest", qid, "vorquest_fehlt") end
  return out
end
-- 19.34 (absprache vorquest_1934): Questie schreibt in preQuestGroup bei 2 Quests (4964, 4975) eine negative Id. "-4962"
-- heisst dort "4962 muss erledigt sein, die exklusive Geschwister Quest zaehlt nicht" (QuestieDB IsPreQuestGroupFulfilled).
-- Das Addon braucht die positive Id, sonst gilt die Vorquest nie als erledigt und die Quest kommt nie in die Route.
-- Ohne negative Id kommt die Liste von Questie unveraendert zurueck
local grpMemo = {}
function ns.DKPreGroup(qid, group)
  local ea = qid and DK.quest[qid]
  if ea and ea.preRepl and ns.ATT_DK ~= false then return ea.preRepl end   -- 1.5.00011 (ATT)
  if type(group) ~= "table" then return group end
  local neg = false
  for _, id in ipairs(group) do if type(id) == "number" and id < 0 then neg = true; break end end
  if not neg then return group end
  local m = qid and grpMemo[qid]
  if m and m.src == group then return m.out end
  local out = {}
  for i, id in ipairs(group) do out[i] = (type(id) == "number" and id < 0) and -id or id end
  if qid then grpMemo[qid] = { src = group, out = out } end
  return out
end
-- Dropper eines Items fuer diese Quest, ohne die gestrichenen (dropper_entfernen beim Item, dropper_nicht_fuers_level bei
-- der Quest), VOR der Grenze "erste 6 Dropper", damit passende Mobs nachruecken. Zweiter Wert: was angewendet wurde.
-- nur_objekt: keine Dropper. Bleibt durch dropper_nicht_fuers_level keiner uebrig, gilt die alte Liste (nie schlechter
-- als ohne Korrektur)
function ns.DKDroppers(qid, item, list)
  if type(list) ~= "table" then return list end
  local ei, eq = item and DK.item[item], qid and DK.quest[qid]
  if not (ei or (eq and eq.noLvl)) then return list end
  if ei and ei.objOnly then return {}, "nur_objekt" end
  local out, why = {}, nil
  local drop, noL = ei and ei.drop, eq and eq.noLvl
  local nDrop = 0
  for _, npc in ipairs(list) do
    if drop and drop[npc] then nDrop = nDrop + 1; why = "dropper_entfernen"
    elseif not (noL and noL[npc]) then out[#out + 1] = npc end
  end
  if #out < #list - nDrop then why = why and (why .. ", dropper_nicht_fuers_level") or "dropper_nicht_fuers_level" end
  if #out == 0 and noL then
    -- nur durch dropper_nicht_fuers_level leer: alte Liste ohne die wirklich gestrichenen
    out = {}
    for _, npc in ipairs(list) do if not (drop and drop[npc]) then out[#out + 1] = npc end end
    why = nDrop > 0 and "dropper_entfernen" or nil
  end
  return out, why
end
-- Item von freundlichem NPC (kein_kampf): kein Gegner, kein Level
function ns.DKNoFight(item) local e = item and DK.item[item]; return (e and e.noFight) and true or false end
-- Anzeige und Test Log
function ns.DKInfo()
  local nPre = 0
  for _, e in pairs(DK.quest) do if e.pre then nPre = nPre + 1 end end
  return { stand = DK.stand, short = DK.short, format = DK.format, quests = DK.nQ, items = DK.nI, npcs = DK.nN, pre = nPre, bad = DK.bad }
end
-- einmal pro Quest und Art ins Test Log (nicht bei jeder Planung)
local logged = {}
function ns.DKLog(kind, id, why)
  if not (why and ns.TestLog) then return end
  local key = kind .. id .. why
  if logged[key] then return end
  logged[key] = true
  ns.TestLog("DATEN", ("Daten Korrektur %s %d: %s"):format(kind, id, why))
end
