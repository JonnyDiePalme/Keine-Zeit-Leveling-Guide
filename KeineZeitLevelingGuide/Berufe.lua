local ADDON, ns = ...
local TR = ns.TR

-- Farmberufe: Kraeuter, Erz, Leder, Stoff, Fleisch und Fische.
-- Woher die Daten kommen:
--   Kraeuter und Erz: GatherMate2 (wenn da), sonst die Gebietslisten aus BerufeData.lua, dazu selber gelernt
--   Stoff und Teile vom Fleisch: QuestieDB Drop Tabelle (Wowhead, mit Dropchance), Mobs aus Questie
--   Leder: nur Wildtiere, grob nach Mob Level, genauer durch Lernen (Kuerschnern, Ziel anschauen)
--   Fische: Gebiete nach Angel Skill, Stellen und Schwaerme lernen, Schwaerme aus GatherMate2
--   Rezepte: AtlasLoot (wenn da), sonst was deine Charaktere im Berufsfenster gesehen haben
-- Gelerntes liegt accountweit in ns.db.prof und ns.db.recipes, nicht im Testlog.

local B = {}
ns.Berufe = B

local function Plain(v) if ns.Plain then return ns.Plain(v) end return v end
local function L0() return (ns.UnitLevel and ns.UnitLevel("player")) or UnitLevel("player") or 1 end
local function Now() return (time and time()) or 0 end
local IS_FOREVER = true -- 1.2e (P47): nur Forever

local function DB()
  local db = ns.db
  if not db then return end
  db.prof = db.prof or {}
  local p = db.prof
  p.nodes = p.nodes or {}   -- [map] = { [coord] = gathermate node id }  selber gesehene Kraeuter und Erz
  p.fish = p.fish or {}     -- [map] = { [cell] = { x, y, n, items = { [id] = n } } } Angelstellen
  p.ctype = p.ctype or {}   -- [npc] = 1 Wildtier, 0 anderes
  p.fishZone = p.fishZone or {} -- [map] = { [fish] = n } gefangene Fische pro Zone
  -- 1.3h (P90): eigene Raten je Art und Gebiet: [art][map] = { n = Beute Fenster, i = { [item] = Fenster mit dem Item } }
  -- Art: fish (Angeln), node (Kraut oder Ader), skin (Kuerschnern), mob (Beute vom Mob: Stoff, Fleisch)
  p.rate = p.rate or {}
  p.rateShared = p.rateShared or {} -- [art][map][Absender Nummer] = { n, i, t } von anderen Spielern (P91)
  db.recipes = db.recipes or {} -- [char] = { [rezept] = { c = item, r = { [item] = n }, p = Beruf } }
  return db
end

------------------------------------------------------------
-- Berufe und Gegenstaende
------------------------------------------------------------
local ICON = "Interface\\Icons\\"
ns.PROFS = {
  { key = "herb", skillId = 182, name = TR"Kräuterkunde", short = TR"Kräuter", skills = { "Kräuterkunde", "Herbalism" }, icon = ICON .. "Spell_Nature_NatureTouchGrow", banner = "fw_beruf_kraeuter", kind = "node", gm = "Herb Gathering" },
  { key = "mine", skillId = 186, name = TR"Bergbau", short = TR"Bergbau", skills = { "Bergbau", "Mining" }, icon = ICON .. "Trade_Mining", banner = "fw_beruf_bergbau", kind = "node", gm = "Mining" },
  { key = "skin", skillId = 393, name = TR"Kürschnerei", short = TR"Kürschner", skills = { "Kürschnerei", "Skinning" }, icon = ICON .. "INV_Misc_Pelt_Wolf_01", banner = "fw_beruf_kuerschner", kind = "mob" },
  { key = "cloth", skillId = 197, name = TR"Stoff", short = TR"Stoff", skills = { "Schneiderei", "Tailoring" }, icon = ICON .. "Trade_Tailoring", banner = "fw_beruf_stoff", kind = "mob", free = true },
  { key = "cook", skillId = 185, name = TR"Kochkunst", short = TR"Kochen", skills = { "Kochkunst", "Cooking" }, icon = ICON .. "INV_Misc_Food_15", banner = "fw_beruf_kochen", kind = "mob", free = true },
  { key = "fish", skillId = 356, name = TR"Angeln", short = TR"Angeln", skills = { "Angeln", "Fishing" }, icon = ICON .. "Trade_Fishing", banner = "fw_beruf_angeln", kind = "fish" },
}
-- 1.4x (P170 Rest "Gehe zu Beruf"): Zauber, die das Berufsfenster oeffnen (alle Raenge, der gelernte zaehlt). Sammel
-- Berufe ohne eigenes Fenster haben keinen Eintrag
ns.PROF_WINDOW = { mine = { 2656 }, cloth = { 3908, 3909, 3910, 12180 }, cook = { 2550, 3102, 3413, 18260 } }
function ns.ProfWindowSpell(key)
  for _, id in ipairs(ns.PROF_WINDOW[key] or {}) do
    local known = (IsPlayerSpell and IsPlayerSpell(id)) or (IsSpellKnown and IsSpellKnown(id))
    if known then
      local name = ns.Api.GetSpellInfo and ns.Api.GetSpellInfo(id) or (GetSpellInfo and GetSpellInfo(id))
      if name then return name end
    end
  end
end
local PROF = {}
for _, p in ipairs(ns.PROFS) do PROF[p.key] = p end
ns.PROF = PROF

-- Kraeuter: Item, Name, Skill, GatherMate Knoten
local HERBS = {
  { 2447, TR"Friedensblume", 1, 401 }, { 765, TR"Silberblatt", 1, 402 }, { 2449, TR"Erdwurzel", 15, 403 },
  { 785, TR"Maguskönigskraut", 50, 404 }, { 2450, TR"Wilddornrose", 70, 405 }, { 3820, TR"Würgetang", 85, 407 },
  { 2453, TR"Beulengras", 100, 408 }, { 3355, TR"Wildstahlblume", 115, 409 }, { 3369, TR"Grabmoos", 120, 410 },
  { 3356, TR"Königsblut", 125, 411 }, { 3357, TR"Lebenswurz", 150, 412 }, { 3818, TR"Blassblatt", 160, 413 },
  { 3821, TR"Golddorn", 170, 414 }, { 3358, TR"Khadgars Schnurrbart", 185, 415 }, { 3819, TR"Winterbiss", 195, 416 },
  { 4625, TR"Feuerblüte", 205, 417 }, { 8831, TR"Lila Lotus", 210, 418 }, { 8836, TR"Arthas' Tränen", 220, 420 },
  { 8838, TR"Sonnengras", 230, 421 }, { 8839, TR"Blindkraut", 235, 422 }, { 8845, TR"Geisterpilz", 245, 423 },
  { 8846, TR"Gromsblut", 250, 424 }, { 13464, TR"Goldener Sansam", 260, 425 }, { 13463, TR"Traumblatt", 270, 426 },
  { 13465, TR"Bergsilbersalbei", 280, 427 }, { 13466, TR"Pestblüte", 285, 428 }, { 13467, TR"Eiskappe", 290, 429 },
  { 13468, TR"Schwarzer Lotus", 300, 431 },
}
-- Erz: Item, Name, { Knoten = Skill }
local ORES = {
  { 2770, TR"Kupfererz", { [201] = 1 } }, { 2771, TR"Zinnerz", { [202] = 65 } }, { 3340, TR"Pyrophorerz", { [219] = 65 } },
  { 2775, TR"Silbererz", { [204] = 75, [209] = 75 } }, { 4278, TR"Blutsteinerz", { [218] = 75 } }, { 2772, TR"Eisenerz", { [203] = 125 } },
  { 5833, TR"Induriumerz", { [220] = 150 } }, { 2776, TR"Golderz", { [205] = 155, [210] = 155 } },
  { 3858, TR"Mithrilerz", { [206] = 175, [207] = 175 } }, { 7911, TR"Echtsilbererz", { [208] = 230, [211] = 230 } },
  { 11370, TR"Dunkeleisenerz", { [217] = 230 } },
  -- 1.5.00027 (A189 2, S 04:24): Thorium mit Arten zum gezielten Farmen. GatherMate2 Knoten: 214 Kleines Thoriumvorkommen,
  -- 213 Schlammbedecktes Thoriumvorkommen, 215 Reiches Thoriumvorkommen, 212 Schlammbedecktes reiches Thoriumvorkommen
  -- (216 Hakkari Thorium nur in Zul'Gurub, Raid). Andere Erze haben in Classic keine Reich Art, nur Schlamm Varianten
  { 10620, TR"Thoriumerz", { [214] = 245, [213] = 245, [215] = 275, [212] = 275 } },
}
-- 1.5.00031 (A252, S 16:41): Erze mit mehreren Vorkommen bekommen je Vorkommen eine eigene Art (im Berufe Reiter aufklappen,
-- jede einzeln an oder aus). Name aus GatherMate2 in der Sprache vom Client, sonst dieser
local NODE_NAME = { [204] = TR"Silberader", [209] = TR"Schlammbedeckte Silberader", [205] = TR"Goldader",
  [210] = TR"Schlammbedeckte Goldader", [206] = TR"Mithrilablagerung", [207] = TR"Schlammbedeckte Mithrilablagerung",
  [208] = TR"Echtsilberablagerung", [211] = TR"Schlammbedeckte Echtsilberablagerung", [214] = TR"Kleines Thoriumvorkommen",
  [213] = TR"Schlammbedecktes Thoriumvorkommen", [215] = TR"Reiches Thoriumvorkommen", [212] = TR"Schlammbedecktes reiches Thoriumvorkommen" }
local gmName
function ns.ProfNodeName(n)
  if gmName == nil then
    gmName = false
    local g = _G.GatherMate2
    local t = type(g) == "table" and type(g.nodeIDs) == "table" and g.nodeIDs.Mining
    if type(t) == "table" then gmName = {}; for nm, id in pairs(t) do if type(id) == "number" and type(nm) == "string" then gmName[id] = nm end end end
  end
  return (gmName and gmName[n]) or NODE_NAME[n] or (TR"Vorkommen " .. tostring(n))
end
for _, o in ipairs(ORES) do
  local ks = {}
  for n in pairs(o[3]) do ks[#ks + 1] = n end
  if #ks > 1 then
    table.sort(ks, function(a, b) if o[3][a] ~= o[3][b] then return o[3][a] < o[3][b] end return a > b end)
    local v = {}
    for _, n in ipairs(ks) do v[#v + 1] = { k = n, skill = o[3][n], nodes = { [n] = o[3][n] } } end
    o[4] = v
  end
end
-- Leder nach Mob Level (nur Wildtiere)
local LEATHER = {
  { 2318, TR"Leichtes Leder", 1, 20 }, { 2319, TR"Mittleres Leder", 20, 30 }, { 4234, TR"Schweres Leder", 30, 40 },
  { 4304, TR"Dickes Leder", 40, 50 }, { 8170, TR"Unverwüstliches Leder", 50, 63 },
}
local CLOTH = {
  { 2589, TR"Leinenstoff" }, { 2592, TR"Wollstoff" }, { 4306, TR"Seidenstoff" }, { 4338, TR"Magiestoff" }, { 14047, TR"Runenstoff" }, { 14256, TR"Teufelsstoff" },
}
-- Tierarten (Wortteile im Mob Namen, deutsch und englisch), fuer Fleisch und um Wildtiere zu erkennen
-- (absichtlich ohne TR: wird mit Mob Namen aus dem Spiel verglichen)
local ANIMALS = {
  wolf = { "wolf", "wölf", "worg" }, boar = { "eber", "keiler", "boar", "hauer" }, bear = { "bär", "bear" },
  spider = { "spinne", "spider", "weber", "lauerer" }, croc = { "krokilisk", "crocolisk" }, raptor = { "raptor" },
  lion = { "löwe", "lion" }, tiger = { "tiger", "säbler", "saber" }, kodo = { "kodo" }, crab = { "krebs", "krabbe", "crab" },
  crawler = { "krabbler", "crawler" }, lizard = { "donnerechse", "lizard", "echse" }, strider = { "schreiter", "strider" },
  turtle = { "schildkröte", "turtle" }, coyote = { "kojote", "coyote" }, bird = { "geier", "vulture", "bussard", "buzzard", "kondor", "condor", "aasvogel", "carrion" },
  cat = { "panther", "puma", "pirscher", "stalker", "luchs", "lynx", "katze" }, hyena = { "hyäne", "hyena" }, scorpid = { "skorpid", "scorpid" },
  ape = { "gorilla", "affe", "ape" }, basilisk = { "basilisk" }, stag = { "hirsch", "stag" }, snake = { "natter", "serpent", "schlange", "snake" },
  bat = { "fledermaus", "bat" }, hawk = { "falke", "hawk", "eule", "owl" }, chimaera = { "chimäre", "chimaera" }, worm = { "sandwurm", "worm" },
}
-- Fleisch: Item, Name, Tierart, Mob Level von bis (Drop Tabelle hat nur einen Teil, der Rest geht ueber die Tierart)
local MEATS = {
  { 769, TR"Brocken Eberfleisch", "boar", 1, 15 }, { 2672, TR"Sehniges Wolfsfleisch", "wolf", 1, 11 }, { 2886, TR"Felseneberrippe", "boar", 5, 12 },
  { 1015, TR"Mageres Wolfsflankensteak", "wolf", 10, 22 }, { 2673, TR"Kojotenfleisch", "coyote", 8, 16 }, { 2677, TR"Eberrippchen", "boar", 10, 22 },
  { 2674, TR"Krabblerfleisch", "crawler", 12, 22 }, { 2675, TR"Krabblerschere", "crawler", 12, 22 }, { 1081, TR"Knuspriges Spinnenfleisch", "spider", 10, 20 },
  { 5465, TR"Kleines Spinnenbein", "spider", 5, 15 }, { 2251, TR"Klebriges Spinnenbein", "spider", 15, 25 }, { 3173, TR"Bärenfleisch", "bear", 10, 22 },
  { 729, TR"Sehniges Geierfleisch", "bird", 10, 20 }, { 1080, TR"Zähes Kondorfleisch", "bird", 15, 25 }, { 3404, TR"Bussardflügel", "bird", 25, 35 },
  { 5469, TR"Schreiterfleisch", "strider", 12, 25 }, { 5467, TR"Kodofleisch", "kodo", 12, 28 }, { 5470, TR"Donnerechsenschwanz", "lizard", 15, 25 },
  { 2924, TR"Krokiliskfleisch", "croc", 15, 25 }, { 3667, TR"Zartes Krokiliskfleisch", "croc", 25, 42 }, { 3712, TR"Schildkrötenfleisch", "turtle", 25, 40 },
  { 3730, TR"Großes Bärenfleisch", "bear", 25, 40 }, { 3731, TR"Löwenfleisch", "lion", 25, 40 }, { 3685, TR"Raptorei", "raptor", 25, 45 },
  { 12184, TR"Raptorfleisch", "raptor", 40, 55 }, { 12202, TR"Tigerfleisch", "tiger", 40, 55 }, { 12203, TR"Rotes Wolfsfleisch", "wolf", 40, 55 },
  { 12204, TR"Schweres Kodofleisch", "kodo", 40, 55 }, { 12205, TR"Weißes Spinnenfleisch", "spider", 40, 55 }, { 12206, TR"Zartes Krebsfleisch", "crab", 40, 55 },
  { 12208, TR"Zartes Wolfsfleisch", "wolf", 45, 60 }, { 12207, TR"Riesenei", "bird", 40, 55 }, { 20424, TR"Sandwurmfleisch", "worm", 55, 60 },
  { 21024, TR"Chimärokfilet", "chimaera", 55, 60 }, { 1468, TR"Murlocflosse", nil, 1, 60 }, { 730, TR"Murlocauge", nil, 1, 60 },
}
-- Angeln: Zonen mit Grundwert (Skill ab etwa Grundwert plus 70, ganz ohne Entkommen ab Grundwert plus 95)
local FISH_ZONE = {
  [1411] = -70, [1412] = -70, [1420] = -70, [1426] = -70, [1429] = -70, [1438] = -70,
  [1413] = -20, [1421] = -20, [1432] = -20, [1436] = -20, [1439] = -20, [1453] = -20, [1454] = -20, [1455] = -20, [1456] = -20, [1457] = -20, [1458] = -20,
  [1424] = 55, [1431] = 55, [1433] = 55, [1437] = 55, [1440] = 55, [1442] = 55,
  [1416] = 130, [1417] = 130, [1434] = 130, [1435] = 130, [1441] = 130, [1443] = 130, [1445] = 130,
  [1419] = 205, [1422] = 205, [1425] = 205, [1444] = 205, [1446] = 205, [1447] = 205, [1448] = 205, [1449] = 205, [1450] = 205,
  [1423] = 330, [1428] = 330, [1430] = 330, [1451] = 330, [1452] = 330,
}
-- Fische: Item, Name, Zonen Stufen, Schwarm (GatherMate Knoten)
local FISH = {
  { 6291, TR"Roher glänzender Kleinfisch", { -70, -20 } }, { 6289, TR"Roher Langkiefer-Schlammschnapper", { -70, -20 } },
  { 6303, TR"Rohe Glitschhautmakrele", { -70, -20 } }, { 6317, TR"Roher Lochfrenzy", { -20 } }, { 6522, TR"Deviatfisch", { -20 }, 109 },
  { 6308, TR"Roher Borstenbart-Wels", { -20, 55 } }, { 6361, TR"Roher Regenbogenflossen-Albacore", { -20, 55 } },
  { 6362, TR"Roher Steinschuppenkabeljau", { 55, 130 } }, { 21071, TR"Roher Weisenfisch", { 55, 130 }, 108 },
  { 8365, TR"Rohe Mithrilkopfforelle", { 130 } }, { 4603, TR"Roher gefleckter Gelbschwanz", { 130, 205 } },
  { 6358, TR"Öliger Schwarzmaul", { 130 }, 107 }, { 6359, TR"Feuerflossenschnapper", { 130, 205 }, 105 },
  { 13758, TR"Roher Rotkiemer", { 205 } }, { 13754, TR"Roher glasiger Mächtigfisch", { 205 } }, { 13759, TR"Roher Nachtflossenschnapper", { 205, 330 } },
  { 13760, TR"Roher Sonnenschuppenlachs", { 205, 330 } }, { 13755, TR"Winterkalmar", { 205 } }, { 13756, TR"Roher Sommerbarsch", { 205 } }, { 13757, TR"Blitzaal", { 205 } }, -- 1.3l (Pr 13:35): Ids waren vertauscht
  { 21153, TR"Roher großer Weisenfisch", { 205 }, 106 }, { 13889, TR"Roher Weißschuppenlachs", { 330 } }, { 13422, TR"Steinschuppenaal", { 205, 330 }, 110 },
}
local function FishNeed(base) return math.min(300, math.max(1, base + 70)) end

-- Liste aller Sachen eines Berufs, in einer Form: { id, name, skill, prof, nodes = { [knoten] = skill }, lo, hi, animal, tiers, school }
local ITEMS, BYID = {}, {}
local function Add(key, it) it.prof = key; table.insert(ITEMS[key], it); BYID[it.id] = it end
for _, p in ipairs(ns.PROFS) do ITEMS[p.key] = {} end
for _, h in ipairs(HERBS) do Add("herb", { id = h[1], name = h[2], skill = h[3], nodes = { [h[4]] = h[3] } }) end
for _, o in ipairs(ORES) do
  local mn = 999
  for _, s in pairs(o[3]) do mn = math.min(mn, s) end
  Add("mine", { id = o[1], name = o[2], skill = mn, nodes = o[3], var = o[4] })
end
local function SkinNeed(lv) if lv <= 10 then return 1 elseif lv <= 20 then return (lv - 10) * 10 end return lv * 5 end
B.SkinNeed = SkinNeed
for _, l in ipairs(LEATHER) do Add("skin", { id = l[1], name = l[2], skill = SkinNeed(l[3]), lo = l[3], hi = l[4], beast = true }) end
for _, c in ipairs(CLOTH) do Add("cloth", { id = c[1], name = c[2], skill = 0, drop = true }) end
for _, m in ipairs(MEATS) do Add("cook", { id = m[1], name = m[2], skill = 0, animal = m[3], lo = m[4], hi = m[5], drop = true }) end
for _, f in ipairs(FISH) do
  local mn = 999
  for _, b in ipairs(f[3]) do mn = math.min(mn, FishNeed(b)) end
  Add("fish", { id = f[1], name = f[2], skill = mn, tiers = f[3], school = f[4] })
end
-- Knoten zu Item (fuers Lernen und fuer GatherMate)
local NODE_ITEM = {}
for _, it in ipairs(ITEMS.herb) do for n in pairs(it.nodes) do NODE_ITEM[n] = it end end
for _, it in ipairs(ITEMS.mine) do for n in pairs(it.nodes) do NODE_ITEM[n] = it end end
local SCHOOL_ITEM = {}
for _, it in ipairs(ITEMS.fish) do if it.school then SCHOOL_ITEM[it.school] = it end end

function ns.ProfItems(key) return ITEMS[key] or {} end
function ns.ProfItem(id) return BYID[id] end

-- Name aus dem Spiel (Sprache vom Client), sonst der eingetragene
local asked = {}
-- 1.5.00027 (A189 2): gewaehlte Art eines Erzes (Haken Wert ist dann ein Text statt true)
-- 1.5.00031 (A252): Haken Wert true = alle Arten, Tabelle { [Knoten] = true } = nur diese. Alter Text Wert (00027 klein, reich)
-- wird einmal umgestellt
local OLD_VAR = { klein = { 214, 213 }, reich = { 215, 212 } }
local function SelVars(it)
  local items = it and it.var and ns.db and ns.db.profSel and ns.db.profSel.items
  local s = items and items[it.id]
  if type(s) == "string" then
    local t = {}
    for _, n in ipairs(OLD_VAR[s] or {}) do t[n] = true end
    s = next(t) and t or true
    items[it.id] = s
  end
  if type(s) ~= "table" then return nil end
  local l = {}
  for _, v in ipairs(it.var) do if s[v.k] then l[#l + 1] = v end end
  if #l == 0 or #l == #it.var then return nil end
  return l
end
-- Knoten einer Sache, bei gewaehlten Arten nur deren Knoten
local function NodesOf(it)
  local vs = SelVars(it)
  if not vs then return it.nodes end
  local t = {}
  for _, v in ipairs(vs) do for n, sk in pairs(v.nodes) do t[n] = sk end end
  return t
end
B.NodesOf = NodesOf
function ns.ProfItemName(it)
  if type(it) == "number" then it = BYID[it] or { id = it } end
  local vs = SelVars(it)
  local n = ns.Api.GetItemInfo and ns.Api.GetItemInfo(it.id)
  if n and vs then
    if #vs == 1 then return n .. " (" .. TR"nur " .. ns.ProfNodeName(vs[1].k) .. ")" end
    return n .. " (" .. (TR"%d von %d Vorkommen"):format(#vs, #it.var) .. ")"
  end
  if n then return n end
  if not asked[it.id] then
    asked[it.id] = true
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, it.id) end
  end
  return it.name or (TR"Item " .. it.id)
end
function ns.ProfItemIcon(id)
  local ic = ns.Api.GetItemIcon and ns.Api.GetItemIcon(id)
  if ic then return ic end
  return select(10, ns.Api.GetItemInfo(id)) or (ICON .. "INV_Misc_QuestionMark")
end

-- Skill aus dem Spiel: Stufe und Maximum, nil wenn nicht gelernt
local skillCache, skillAt = {}, -10
function ns.ProfSkill(key)
  local p = PROF[key]
  if not (p and ((GetNumSkillLines and GetSkillLineInfo) or GetProfessions)) then return end
  if GetTime() - skillAt < 1 then local c = skillCache[key]; if c then return c[1], c[2] end; if c == false then return end end
  if GetTime() - skillAt >= 1 then skillCache = {}; skillAt = GetTime() end
  local r, m = B.ReadSkill(p)
  skillCache[key] = r and { r, m } or false
  return r, m
end
-- alle Rueckgabe Werte, Fehler = nichts (ns.Api.U gibt nur zwei zurueck)
local function PAll(ok, ...) if ok then return ... end end
function B.ReadSkill(p)
  if GetNumSkillLines and GetSkillLineInfo then
    for i = 1, (Plain(PAll(pcall(GetNumSkillLines))) or 0) do
      local name, header, _, rank, _, _, max = PAll(pcall(GetSkillLineInfo, i))
      name = Plain(name)
      if name and not Plain(header) then
        for _, n in ipairs(p.skills) do if name == n then return Plain(rank) or 0, Plain(max) or 0 end end
      end
    end
  end
  -- 1.3f (P88, S 03:25 Bild: Spiel zeigt "Angeln 68/150", wir sagten "noch nicht gelernt"): auf Forever stehen Berufe auch im
  -- Berufe Fenster (GetProfessions, GetProfessionInfo mit Skill Linie). Erst die Skill Linie (p.skillId), dann der Name
  if GetProfessions and GetProfessionInfo then
    local list = { PAll(pcall(GetProfessions)) }
    for i = 1, 6 do
      local idx = Plain(list[i])
      if idx then
        local name, _, rank, max, _, _, line = PAll(pcall(GetProfessionInfo, idx))
        name, rank, max, line = Plain(name), Plain(rank), Plain(max), Plain(line)
        local hit = (p.skillId and line == p.skillId)
        if not hit and name then for _, n in ipairs(p.skills) do if name == n then hit = true; break end end end
        if hit then return rank or 0, max or 0 end
      end
    end
  end
end
-- 1.3f (P88): beim Start eine BERUF Zeile mit allen erkannten Berufen und Skill
function ns.ProfLogAll()
  if not ns.TestLog then return end
  local parts = {}
  for key, p in pairs(PROF) do
    local r, m = B.ReadSkill(p)
    if r then parts[#parts + 1] = ("%s %d/%d"):format(tostring(p.short or key), r, m or 0) end
  end
  table.sort(parts)
  ns.TestLog("BERUF", #parts > 0 and ("erkannt: " .. table.concat(parts, ", ")) or "keine Berufe erkannt")
end
-- 1.4u (P170 soll2, S: "bei Wer sollte ein Name drin stehen, einer meiner Chars sollte sowas koennen"): alle Berufe mit
-- Skill je Charakter merken (accountweit wie die Rezepte), damit "Wer" auch sagt, wer ein Rezept lernen koennte
function B.SnapSkills()
  local db = DB()
  if not (db and GetNumSkillLines and GetSkillLineInfo and B.CharKey) then return end
  local out = {}
  for i = 1, (Plain(PAll(pcall(GetNumSkillLines))) or 0) do
    local name, header, _, rank = PAll(pcall(GetSkillLineInfo, i))
    name, rank = Plain(name), Plain(rank)
    if name and not Plain(header) and rank then out[name] = rank end
  end
  if next(out) then
    db.skills = db.skills or {}
    db.skills[B.CharKey()] = out
  end
end
if C_Timer then
  local f = CreateFrame("Frame")
  ns.RegEv(f, "PLAYER_LOGIN")
  ns.RegEv(f, "SKILL_LINES_CHANGED")
  f:SetScript("OnEvent", function(_, e)
    if e == "PLAYER_LOGIN" then C_Timer.After(8, function() pcall(ns.ProfLogAll); pcall(B.SnapSkills) end)
    else C_Timer.After(1, function() pcall(B.SnapSkills) end) end
  end)
end

-- 1.4zh2 (P200, S 14:56 und 15:05): Suche aktiv halten (Mineraliensuche, Kraeutersuche). Nur eine geht gleichzeitig, darum
-- hoechstens ein Beruf (ns.db.keepTrack = "mine" oder "herb"). Gesetzt wird ueber die Minimap Suche (C_Minimap.SetTracking,
-- wie andere Suche Addons), nie ausser Kampf Regeln umgehen: im Kampf nichts. Kein Ersatz Knopf (S 15:05). Geht es nicht
-- (API fehlt, nach dem Setzen nicht aktiv), steht das im Log BERUFE "Suche aktiv halten: ..." fuer den Befund an K
ns.KEEP_TRACK = { SPELL = { mine = 2580, herb = 2383 }, EVERY_S = 300, CHECK_S = 1.5 }
local function TrackApi()
  local CM = C_Minimap
  local num = (CM and CM.GetNumTrackingTypes) or GetNumTrackingTypes
  local info = (CM and CM.GetTrackingInfo) or GetTrackingInfo
  local set = (CM and CM.SetTracking) or SetTracking
  return num, info, set
end
local function TrackFind(spell)
  local num, info = TrackApi()
  if not (num and info) then return nil end
  local want = ns.Api.GetSpellInfo and ns.Api.GetSpellInfo(spell)
  for i = 1, (Plain(PAll(pcall(num))) or 0) do
    local ok, a, b, c, d, e, f = pcall(info, i)
    if ok then
      local name, active, sid
      if type(a) == "table" then name, active, sid = a.name, a.active, a.spellID
      else name, active, sid = a, c, f end
      if (sid and sid == spell) or (want and name == want) then return i, active and true or false end
    end
  end
end
function ns.ProfTrackKey() return ns.db and ns.db.keepTrack or nil end
-- 1.4zs (P200 Test, K 00:55): eine Suche im Spiel direkt an oder aus (nur fuer den Test, danach stellt er zurueck).
-- Rueckgabe: vorher an (true/false) oder nil, wenn die Suche fehlt
-- 1.4zx (K 03:36: der Test liess die Mineraliensuche aus): on = nil liest nur, setzt nichts
function ns.ProfTrackRaw(key, on)
  local spell = ns.KEEP_TRACK.SPELL[key]
  if not spell then return nil end
  -- 1.4zz (K 04:56, S Test: "keine Suche in der Minimap Liste", obwohl an): "spell and TrackFind(spell)" gab nur den ersten
  -- Wert weiter, active war immer nil. Jetzt beide Werte
  local i, active = TrackFind(spell)
  if not i then return nil end
  if on == nil then return active and true or false end
  local _, _, set = TrackApi()
  if set and active ~= (on and true or false) then pcall(set, i, on and true or false) end
  return active
end
-- 1.4zz (K 04:56): alle Eintraege der Minimap Suche fuers Test Log (Index, Name, Textur, Art, aktiv, Spell)
function ns.ProfTrackDump()
  local num, info = TrackApi()
  local out = {}
  if not (num and info) then return out end
  local want = {}
  for k, sp in pairs(ns.KEEP_TRACK.SPELL) do want[k] = ns.Api.GetSpellInfo and ns.Api.GetSpellInfo(sp) end
  for i = 1, (Plain(PAll(pcall(num))) or 0) do
    local ok, a, b, c, d, e, f = pcall(info, i)
    if ok then
      local name, tex, active, kind, sid
      if type(a) == "table" then name, tex, active, kind, sid = a.name, a.texture, a.active, a.type, a.spellID
      else name, tex, active, kind, sid = a, b, c, d, f end
      out[#out + 1] = ("%d %s | Textur %s | Art %s | aktiv %s | Spell %s"):format(i, tostring(Plain(name)), tostring(Plain(tex)), tostring(Plain(kind)), tostring(Plain(active)), tostring(Plain(sid)))
    end
  end
  out[#out + 1] = ("gesucht: mine '%s' (%d), herb '%s' (%d)"):format(tostring(want.mine), ns.KEEP_TRACK.SPELL.mine, tostring(want.herb), ns.KEEP_TRACK.SPELL.herb)
  return out
end
-- 1.4zp (P201 Test): Zustand der Suchen fuer das Test Log (Haken, und je Suche in der Minimap Liste an oder aus)
function ns.ProfTrackState()
  local t = { "Haken " .. tostring(ns.db and ns.db.keepTrack or "aus") }
  for k, spell in pairs(ns.KEEP_TRACK.SPELL) do
    local i, active = TrackFind(spell)
    t[#t + 1] = ("%s %s"):format(k, i and (active and "an" or "aus") or "fehlt")
  end
  table.sort(t)
  return table.concat(t, ", ")
end
function ns.ProfTrackSet(key, on)
  if not ns.db then return end
  local old = ns.db.keepTrack
  if on then
    if old and old ~= key then ns.Print(TR"Es geht nur eine Suche gleichzeitig. Die andere hält Keine Zeit Leveling Guide jetzt nicht mehr aktiv.") end
    ns.db.keepTrack = key
    if ns.ProfTrackCheck then ns.ProfTrackCheck("Haken") end
  elseif old == key then
    ns.db.keepTrack = nil
  end
  if ns.TestLog then ns.TestLog("BERUFE", ("Suche aktiv halten: %s"):format(tostring(ns.db.keepTrack or "aus"))) end
end
function ns.ProfTrackCheck(why)
  local key = ns.db and ns.db.keepTrack
  local spell = key and ns.KEEP_TRACK.SPELL[key]
  if not spell then return end
  if InCombatLockdown and InCombatLockdown() then return end
  if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return end
  -- 1.4zx (K 03:36, S Test 1.4zu: "keine Suche gelernt", obwohl die Mineraliensuche an war): IsPlayerSpell kennt die Suche
  -- auf diesem Client nicht sicher. Gelernt ist sie, wenn sie in der Minimap Liste steht (TrackFind), sonst Zeile "fehlt"
  local i, active = TrackFind(spell)
  if not i then
    if ns.TestLog and B.trackLog ~= "fehlt" then B.trackLog = "fehlt"; ns.TestLog("BERUFE", ("Suche aktiv halten: Suche %d nicht in der Minimap Liste (%s)"):format(spell, tostring(why))) end
    return
  end
  if active then return end
  local _, _, set = TrackApi()
  local ok, err = pcall(set, i, true)
  C_Timer.After(ns.KEEP_TRACK.CHECK_S, function()
    local _, now = TrackFind(spell)
    if ns.TestLog then
      ns.TestLog("BERUFE", ("Suche aktiv halten: %s wieder an (%s): %s"):format(key, tostring(why),
        (ok and now) and "ok" or ("geht nicht, " .. (ok and "nach dem Setzen nicht aktiv" or tostring(err)))))
    end
    -- 1.4zze (Pr BER 13:10): Zauber Suchen gehen per SetTracking nur aus, an braucht den Zauber. Dann ein Hinweis im Chat
    -- (hoechstens alle 10 Min), damit du sie mit einem Klick wieder anmachst
    if not now and (not B.trackHintAt or GetTime() - B.trackHintAt > 600) then
      B.trackHintAt = GetTime()
      local nm = ns.Api.GetSpellInfo and ns.Api.GetSpellInfo(spell) or (key == "mine" and TR"Mineraliensuche" or TR"Kräutersuche")
      ns.Print((TR"%s ist aus. Das Addon kann sie nicht selbst anmachen, bitte an der Minimap oder im Zauberbuch wieder anklicken."):format(tostring(nm)))
    end
  end)
end
if C_Timer then
  local tf = CreateFrame("Frame")
  for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_CONTROL_GAINED", "PLAYER_REGEN_ENABLED" }) do ns.RegEv(tf, ev) end
  tf:SetScript("OnEvent", function(_, e) C_Timer.After(e == "PLAYER_ENTERING_WORLD" and 6 or 2, function() pcall(ns.ProfTrackCheck, e) end) end)
  C_Timer.After(10, function() if ns.Ticker then ns.Ticker(ns.KEEP_TRACK.EVERY_S, function() pcall(ns.ProfTrackCheck, "5 Min") end, true, true) end end)
end

-- kann man das mit dem Skill farmen? (Stoff und Fleisch immer), plus wie viel fehlt
-- 1.3zr (P120, K 19:12, S 19:08): EINE Regel fuer die Farbe der Skill Zahl, wie im Spiel beim Sammeln (Kraeuter, Bergbau):
-- orange bis Mindestwert + YELLOW, gelb bis + GREEN, gruen bis + GREY, danach grau (keine Punkte mehr), rot = Skill noch zu
-- tief (oder nicht gelernt). Abstaende gelten fuer alle Knoten gleich (Spiel Regel), der Mindestwert kommt aus den Daten
ns.PROF_DIFF = { YELLOW = 25, GREEN = 50, GREY = 100 }
ns.PROF_LEGEND_H = 66   -- Berufe Seite: Platz unten links fuer Legende und Hinweis
ns.PROF_DIFF_COL = { orange = "ff8040", yellow = "ffff00", green = "40bf40", grey = "808080", red = "ff2020", white = "ffffff" }
function ns.ProfDiff(it)
  if not it then return nil end
  local p = PROF[it.prof]
  if not p or p.free then return "white" end
  local r = ns.ProfSkill(it.prof)
  local need = it.skill or 0
  if not r or r < need then return "red" end
  if p.kind ~= "node" or need <= 0 then return "white" end
  local D = ns.PROF_DIFF
  if r < need + D.YELLOW then return "orange" end
  if r < need + D.GREEN then return "yellow" end
  if r < need + D.GREY then return "green" end
  return "grey"
end
function ns.ProfCan(it)
  if not it then return false, 0 end
  local p = PROF[it.prof]
  if p.free then return true, 0 end
  local r = ns.ProfSkill(it.prof)
  if not r then return false, it.skill, true end
  if r >= (it.skill or 0) then return true, 0 end
  return false, (it.skill or 0) - r
end

------------------------------------------------------------
-- Auswahl (pro Charakter): Haken bei Sachen und Gebieten
------------------------------------------------------------
function ns.ProfSel()
  local db = ns.db
  if not db then return { items = {}, zones = {} } end
  db.profSel = db.profSel or {}
  db.profSel.items = db.profSel.items or {}
  db.profSel.zones = db.profSel.zones or {}
  return db.profSel
end
function ns.ProfSelCount(key)
  local n = 0
  for id in pairs(ns.ProfSel().items) do local it = BYID[id]; if it and (not key or it.prof == key) then n = n + 1 end end
  return n
end
function ns.ProfReset()
  local s = ns.ProfSel()
  s.items = {}; s.zones = {}
end
function ns.ProfToggleItem(id)
  local s = ns.ProfSel()
  local it = BYID[id]
  if not it then return end
  -- 1.5.00031 (A252): Erz mit Arten: Haupt Haken alle an oder aus, nur ein Teil an: Klick macht alle an
  if s.items[id] and it.var then
    SelVars(it)
    if s.items[id] == true then s.items[id] = nil else s.items[id] = true end
    return true
  end
  if s.items[id] then s.items[id] = nil; return true end
  local ok, miss, none = ns.ProfCan(it)
  if not ok then
    if none then return false, (TR"Du hast %s noch nicht gelernt."):format(PROF[it.prof].name) end
    return false, (TR"Dir fehlen noch %d Skillpunkte."):format(miss)
  end
  s.items[id] = true
  return true
end

-- 1.5.00031 (A252): eine Art (Vorkommen) eines Erzes an oder aus
function ns.ProfVarOn(id, k)
  local it = BYID[id]
  local cur = ns.ProfSel().items[id]
  if not (it and it.var and cur) then return false end
  SelVars(it); cur = ns.ProfSel().items[id]
  if cur == true then return true end
  return type(cur) == "table" and cur[k] == true
end
function ns.ProfVarPart(id)
  local it = BYID[id]
  return (it and SelVars(it)) and true or false
end
function ns.ProfToggleVar(id, k)
  local s = ns.ProfSel()
  local it = BYID[id]
  if not (it and it.var) then return end
  local v
  for _, x in ipairs(it.var) do if x.k == k then v = x end end
  if not v then return end
  SelVars(it)
  local cur, set = s.items[id], {}
  if cur == true then for _, x in ipairs(it.var) do set[x.k] = true end
  elseif type(cur) == "table" then for kk in pairs(cur) do set[kk] = true end end
  if set[k] then set[k] = nil
  else
    local ok, miss, none = ns.ProfCan({ prof = it.prof, skill = v.skill })
    if not ok then
      if none then return false, (TR"Du hast %s noch nicht gelernt."):format(PROF[it.prof].name) end
      return false, (TR"Dir fehlen noch %d Skillpunkte."):format(miss)
    end
    set[k] = true
  end
  local n = 0
  for _ in pairs(set) do n = n + 1 end
  if n == 0 then s.items[id] = nil elseif n == #it.var then s.items[id] = true else s.items[id] = set end
  return true
end

------------------------------------------------------------
-- Kraeuter und Erz: Stellen pro Zone
------------------------------------------------------------
local GM_CELL = 0.04
local function GM()
  local g = _G.GatherMate2
  if not g and LibStub then
    local ok, ace = pcall(LibStub, "AceAddon-3.0", true)
    if ok and ace and ace.GetAddon then local ok2, a = pcall(ace.GetAddon, ace, "GatherMate2", true); if ok2 then g = a end end
  end
  return g
end
function ns.HasGatherMate() return GM() ~= nil end
local function GMDB(kind)
  local g = GM()
  if not g then return nil end
  local ok, t = pcall(function() return g.GetDB and g:GetDB(kind) end)
  if ok and type(t) == "table" then return t end
  local glob = ({ ["Herb Gathering"] = "GatherMate2HerbDB", Mining = "GatherMate2MineDB", Fishing = "GatherMate2FishDB" })[kind]
  return glob and _G[glob]
end
local function Decode(coord)
  return math.floor(coord / 1000000) / 10000, math.floor(coord % 1000000 / 100) / 10000
end
local function DecChar(s, i)
  local c = s:byte(i)
  if c > 92 then c = c - 1 end
  return c - 35
end

-- Zellen einer Zone: [knoten] = { { x, y, n, learned }, ... }  (Cache fuer 5 Minuten)
local cellCache = {}
local function ZoneCells(map)
  local c = cellCache[map]
  if c and GetTime() - c.t < 300 then return c.cells end
  local cells = {}
  local function Put(node, x, y, n, learned)
    local list = cells[node]
    if not list then list = {}; cells[node] = list end
    local key = math.floor(x / GM_CELL) * 100 + math.floor(y / GM_CELL)
    local e = list[key]
    if not e then e = { 0, 0, 0, learned = learned, nl = 0 }; list[key] = e end
    e[1] = e[1] + x * n; e[2] = e[2] + y * n; e[3] = e[3] + n
    if learned then e.learned = true; e.nl = e.nl + n end
  end
  -- GatherMate pro Art (Kraeuter, Erz): hat es fuer eine Art keine Daten in der Zone, kommen dafuer die eingebauten Stellen
  local gm = { herb = false, mine = false }
  for _, kind in ipairs({ "Herb Gathering", "Mining" }) do
    local t = GMDB(kind)
    local z = t and t[map]
    if type(z) == "table" then
      for coord, node in pairs(z) do
        local it = NODE_ITEM[node]
        if it then local x, y = Decode(coord); Put(node, x, y, 1); gm[it.prof] = true end
      end
    end
  end
  local hot = ns.PROF_HOT_FOREVER or {}
  for node, s in pairs(hot[map] or {}) do
    local it = NODE_ITEM[node]
    if it and not gm[it.prof] then
      for i = 1, #s - 2, 3 do
        Put(node, DecChar(s, i) / 90, DecChar(s, i + 1) / 90, DecChar(s, i + 2))
      end
    end
  end
  -- 1.5.00004 (addon_ideen.md, GatherMate Idee, eigener Code): geteilte Fundorte anderer Spieler (Art n, ab
  -- ns.FUND_TEILEN.MIN Absendern), Mitte der Zelle, nur wo GatherMate fuer diese Art nichts hat
  local FT = ns.FUND_TEILEN
  local S = FT and FT.ON and ns.SharedTable and ns.SharedTable("n")
  if S then
    local base = map * FT.MAP_F
    for key, m in pairs(S) do
      if key >= base and key < base + FT.MAP_F and type(m) == "table" then
        local cnt = {}
        for _, e in pairs(m) do if type(e) == "table" and e.v then cnt[e.v] = (cnt[e.v] or 0) + 1 end end
        for node, n in pairs(cnt) do
          local it = NODE_ITEM[node]
          if it and not gm[it.prof] and n >= FT.MIN then
            local c = key - base
            Put(node, (math.floor(c / 100) + 0.5) / 100, (c % 100 + 0.5) / 100, n)
          end
        end
      end
    end
  end
  -- selbst gesehene Stellen: GatherMate speichert die schon selbst, dann nicht doppelt zaehlen
  local db = DB()
  for coord, node in pairs(db and db.prof.nodes[map] or {}) do
    local it = NODE_ITEM[node]
    if not (it and gm[it.prof]) then
      local x, y = Decode(coord)
      Put(node, x, y, 1, true)
    end
  end
  -- Zellen zu Listen mit Mittelpunkt
  local out = {}
  for node, list in pairs(cells) do
    local l = {}
    for _, e in pairs(list) do table.insert(l, { e[1] / e[3], e[2] / e[3], e[3], learned = e.learned, nl = e.nl }) end
    out[node] = l
  end
  cellCache[map] = { t = GetTime(), cells = out }
  return out
end
B.ZoneCells = ZoneCells

-- alle Zonen mit Daten fuer Kraeuter und Erz
local function NodeZones()
  local z = {}
  local hot = ns.PROF_HOT_FOREVER or {}
  for map in pairs(hot) do z[map] = true end
  for _, kind in ipairs({ "Herb Gathering", "Mining" }) do
    for map in pairs(GMDB(kind) or {}) do if type(map) == "number" then z[map] = true end end
  end
  local db = DB()
  for map in pairs(db and db.prof.nodes or {}) do z[map] = true end
  return z
end

------------------------------------------------------------
-- Gefahr: starke Mobs und Elite Gebiete (aus den Questie Mob Daten, wie bei der Route)
------------------------------------------------------------
local dangerCache = {}
local function DangerAt(map, x, y)
  if not (ns.Dangers and map) then return nil end
  local dc = dangerCache[map]
  if not dc or GetTime() - dc.t > 10 then
    if ns.GrindList then pcall(ns.GrindList, map) end -- Zone auswerten lassen (laeuft im Hintergrund)
    local ok, list = pcall(ns.Dangers, map)
    dc = { t = GetTime(), list = ok and list or {} }
    dangerCache[map] = dc
  end
  local st
  for _, d in ipairs(dc.list) do
    if d.mob and d[1] and math.sqrt((d[1] - x) ^ 2 + (d[2] - y) ^ 2) <= (d[3] or 0.03) then
      if d.elite then return "elite" end
      st = "danger"
    end
  end
  return st
end
B.DangerAt = DangerAt

local function ZoneRange(map)
  local z = ns.zones and ns.zones[map]
  if z then return z.min or 1, z.max or 60 end
  return nil
end

------------------------------------------------------------
-- Mobs: Questie Daten, Drop Tabelle, Wildtiere
------------------------------------------------------------
local QDB, ZDB
local function Q()
  if not QDB and ns.QDBAccess then QDB, ZDB = ns.QDBAccess() end
  return QDB
end
local function N(id, k)
  if not Q() then return end
  local ok, v = pcall(QDB.QueryNPCSingle, id, k)
  if ok then return v end
end
local areaUi = {}
local function Ui(area)
  local u = areaUi[area]
  if u == nil then
    local ok, ui = pcall(ZDB.GetUiMapIdByAreaId, ZDB, area)
    u = (ok and ui) or false
    areaUi[area] = u
  end
  return u or nil
end
-- Spawns eines Mobs pro Zone: { [map] = { {x, y}, ... } }
local spawnCache = {}
local function MobSpawns(npc)
  local c = spawnCache[npc]
  if c ~= nil then return c end
  local out = {}
  local sp = N(npc, "spawns")
  for area, coords in pairs(type(sp) == "table" and sp or {}) do
    local ui = Ui(area)
    if ui and type(coords) == "table" then
      local l = out[ui] or {}
      for k, cc in ipairs(coords) do
        if k > 80 then break end
        if type(cc) == "table" and cc[1] and cc[1] > 0 then table.insert(l, { cc[1] / 100, cc[2] / 100 }) end
      end
      if #l > 0 then out[ui] = l end
    end
  end
  spawnCache[npc] = out
  return out
end
B.MobSpawns = MobSpawns

-- Drop Tabelle nach Item: [item] = { [npc] = Prozent }
local dropByItem
local function DropByItem()
  if dropByItem then return dropByItem end
  local by = ns.DropTable and ns.DropTable()
  if not by then return nil end
  dropByItem = {}
  for npc, list in pairs(by) do
    for _, d in ipairs(list) do
      if BYID[d[1]] then
        dropByItem[d[1]] = dropByItem[d[1]] or {}
        dropByItem[d[1]][npc] = d[2]
      end
    end
  end
  return dropByItem
end

local function AnimalOf(name)
  if type(name) ~= "string" then return nil end
  local low = name:lower()
  for key, words in pairs(ANIMALS) do
    for _, w in ipairs(words) do if low:find(w, 1, true) then return key end end
  end
end
B.AnimalOf = AnimalOf

-- Mob Index: alle feindlichen Mobs mit Level, Rang, Tierart (einmal im Hintergrund)
local mobIdx, mobBusy, mobWait = nil, false, {}
local jobQ, jobRun = {}, false
local function RunJobs()
  if jobRun then return end
  local j = table.remove(jobQ, 1)
  if not j then return end
  jobRun = true
  local co = coroutine.create(j.fn)
  local function Step()
    B.t0 = debugprofilestop and debugprofilestop() or nil
    B.cnt = 0
    local ok, err = coroutine.resume(co)
    if not ok then
      jobRun = false
      if ns.TestLog then ns.TestLog("FEHLER", "Berufe: " .. tostring(err)) end
      if j.done then pcall(j.done, nil, err) end
      C_Timer.After(0, RunJobs)
      return
    end
    if coroutine.status(co) == "dead" then
      jobRun = false
      if j.done then pcall(j.done, j.result) end
      C_Timer.After(0, RunJobs)
      return
    end
    C_Timer.After(0, Step)
  end
  Step()
end
local function Job(fn, done)
  local j = { done = done }
  j.fn = function() j.result = fn() end
  table.insert(jobQ, j)
  RunJobs()
end
-- im Job: dem Spiel Luft lassen (ca 8 ms pro Bild)
-- B.noYield > 0: gerade in einem pcall (Lua 5.1 kann dort nicht pausieren), also durchrechnen
local function Tick()
  if (B.noYield or 0) > 0 then return end
  local co, main = coroutine.running()
  if not co or main then return end
  B.cnt = (B.cnt or 0) + 1
  if B.t0 and debugprofilestop then
    if debugprofilestop() - B.t0 > ((InCombatLockdown and InCombatLockdown()) and 3 or 8) then coroutine.yield() end
  elseif B.cnt % 300 == 0 then
    coroutine.yield()
  end
end

local function BuildMobIndex()
  local idx = {}
  local db = DB()
  local ctype = db and db.prof.ctype or {}
  local loot = db and db.loot or {}
  local meatNpc = {}
  local dbi = DropByItem() or {}
  for _, it in ipairs(ITEMS.cook) do
    if it.animal then for npc in pairs(dbi[it.id] or {}) do meatNpc[npc] = true end end
  end
  for ui, list in pairs(ns.hostileIds or {}) do
    for _, id in ipairs(list) do
      if not idx[id] then
        Tick()
        local name = N(id, "name")
        local lo, hi = N(id, "minLevel") or 0, N(id, "maxLevel") or 0
        local rank = N(id, "rank") or 0
        local animal = AnimalOf(name)
        local beast
        if ctype[id] == 1 or (loot[id] and (loot[id].sk or 0) > 0) or meatNpc[id] then beast = true
        elseif ctype[id] == 0 then beast = false
        elseif animal then beast = true end
        idx[id] = { name = name or "?", lo = lo, hi = hi, rank = rank, zone = ui, animal = animal, beast = beast,
          learned = (ctype[id] ~= nil) or (loot[id] and (loot[id].sk or 0) > 0) or nil }
      end
    end
  end
  return idx
end
function ns.ProfMobIndex(cb)
  if mobIdx then if cb then cb(mobIdx) end return mobIdx end
  if not (ns.svcReady and Q()) then
    if ns.BuildSvcIndex then pcall(ns.BuildSvcIndex) end
    if cb then
      table.insert(mobWait, cb)
      if not B.waitTimer then
        B.waitTimer = true
        local tries = 0
        local function W()
          tries = tries + 1
          if ns.svcReady and Q() then B.waitTimer = nil; ns.ProfMobIndex() elseif tries < 30 then C_Timer.After(3, W) else
            -- 1.3v (P104, S Bilder: Gold/Std bleibt bei "wird gerechnet"): Questie oder die Dienste kamen nicht, die
            -- Wartenden bekommen eine leere Liste, damit die Seite "unbekannt" zeigt statt ewig zu warten
            B.waitTimer = nil
            local w = mobWait; mobWait = {}
            if ns.TestLog then ns.TestLog("BERUFE", ("Mob Liste: Questie nach %d Versuchen nicht bereit, %d Warten beendet"):format(tries, #w)) end
            for _, f in ipairs(w) do pcall(f, {}) end
          end
        end
        C_Timer.After(3, W)
      end
    end
    return nil
  end
  if cb then table.insert(mobWait, cb) end
  if mobBusy then return nil end
  mobBusy = true
  Job(BuildMobIndex, function(res)
    -- Fehler oder leer (Questie noch nicht fertig): nicht fuer die ganze Sitzung merken, beim naechsten Mal neu
    local list = res or {}
    mobIdx = next(list) and list or nil
    mobBusy = false
    local w = mobWait; mobWait = {}
    for _, f in ipairs(w) do pcall(f, list) end
  end)
  return nil
end
function ns.ProfMobIndexReset() mobIdx = nil end

-- erwartete Stueck pro Kill eines Mobs fuer ein Item (0 = gibt es nicht)
local QTY = { cloth = 1.4, cook = 1.0, skin = 1.2 }
local function MobYield(it, npc, m)
  local db = ns.db
  local r = db and db.loot and db.loot[npc]
  -- Startwert aus cMaNGOS (Stoff pro Kill, Leder pro Kuerschnern)
  local cm = ns.CMNpc and ns.CMNpc(npc)
  local prior = cm and ((it.prof == "skin" and cm.s[it.id]) or (it.prof == "cloth" and cm.c[it.id])) or nil
  -- gelernt: echte Beute auf Forever, mit dem Startwert gemischt (ab 12 Kills zaehlt nur noch das Gelernte)
  if r then
    if it.prof == "skin" then
      if (r.sk or 0) >= 2 and r.si then
        local got = (r.si[it.id] or 0) / r.sk
        if prior then local w = math.min(1, r.sk / 12); return w * got + (1 - w) * prior, true end
        if r.si[it.id] then return got, true end
      end
    else
      local kills = math.max(r.k or 0, r.kc or 0)
      if kills >= 4 and r.it then
        local got = (r.it[it.id] or 0) / kills
        if prior then local w = math.min(1, kills / 12); return w * got + (1 - w) * prior, true end
        if r.it[it.id] then return got, true end
        if kills >= 12 and it.prof ~= "cloth" then return 0, true end
      end
    end
  end
  if prior then return prior end
  local dbi = DropByItem() or {}
  local pct = dbi[it.id] and dbi[it.id][npc]
  if pct then return pct / 100 * (QTY[it.prof] or 1) end
  if not m then return 0 end
  if it.prof == "skin" then
    if m.beast and m.hi >= it.lo and m.lo < it.hi then return QTY.skin end
    return 0
  end
  if it.prof == "cook" and it.animal and m.animal == it.animal and m.hi >= it.lo and m.lo <= it.hi then
    return 0.35
  end
  return 0
end
B.MobYield = MobYield

-- Mobs fuer ein Item: { [npc] = Stueck pro Kill }, nur normale Mobs (keine Elite)
local mobsForCache = {}
-- 20.2 (P3, Sascha: Haeuptling Spitzhauer in der endlosen Runde): ein Mob mit hoechstens 2 Fundorten insgesamt
-- (benannter Einzel Mob, langer Respawn) gehoert nicht in eine Farm Runde. Allgemein ueber die Spawn Zahl
local function FewSpawns(npc)
  local n = 0
  for _, l in pairs(MobSpawns(npc)) do n = n + #l; if n > 2 then return false end end
  return true
end
local function MobsFor(it, idx)
  local mc = mobsForCache[it.id]
  if mc and mc.idx == idx and GetTime() - mc.t < 30 then return mc.out end
  local out = {}
  mobsForCache[it.id] = { idx = idx, t = GetTime(), out = out }
  local dbi = DropByItem() or {}
  for npc in pairs(dbi[it.id] or {}) do
    local m = idx and idx[npc]
    if not (m and m.rank and m.rank > 0) then
      local y = MobYield(it, npc, m)
      if y > 0 and not FewSpawns(npc) then out[npc] = y end
    end
  end
  -- Mobs aus cMaNGOS, die Questie fuer dieses Item nicht kennt
  for npc in pairs(ns.CMNpcsWith and ns.CMNpcsWith(it.id) or {}) do
    -- nur Mobs, die das Addon als feindlich mit Fundorten kennt (Mob Index)
    local m = idx and idx[npc]
    if not out[npc] and m then
      if not (m.rank and m.rank > 0) then
        local y = MobYield(it, npc, m)
        if y > 0 and not FewSpawns(npc) then out[npc] = y end
      end
    end
  end
  if it.prof == "skin" or (it.prof == "cook" and it.animal) then
    for npc, m in pairs(idx or {}) do
      Tick()
      if not out[npc] and (m.rank or 0) == 0 then
        local y = MobYield(it, npc, m)
        if y > 0 and not FewSpawns(npc) then out[npc] = y end
      end
    end
  end
  -- gelernte Beute (Mobs, die die Drop Tabelle nicht kennt)
  local db = ns.db
  for npc, r in pairs(db and db.loot or {}) do
    if not out[npc] then
      local m = idx and idx[npc]
      if not (m and (m.rank or 0) > 0) then
        local y = MobYield(it, npc, m)
        if y > 0 and not FewSpawns(npc) then out[npc] = y end
      end
    end
  end
  return out
end
B.MobsFor = MobsFor

------------------------------------------------------------
-- Gebiete fuer eine Sache (Reiter Gebiete)
-- { map, name, lo, hi, n (Stellen), status ("ok", "danger", "elite"), learned }
------------------------------------------------------------
local areaCache = {}
local function NodeAreas(it)
  local out = {}
  local L = L0()
  for map in pairs(NodeZones()) do
    local cells = ZoneCells(map)
    local n, nd, ne, learned = 0, 0, 0, false
    for node in pairs(NodesOf(it)) do
      for _, c in ipairs(cells[node] or {}) do
        n = n + c[3]
        if c.learned then learned = true end
        local st = DangerAt(map, c[1], c[2])
        if st == "elite" then ne = ne + c[3] elseif st == "danger" then nd = nd + c[3] end
      end
    end
    if n > 0 then
      local lo, hi = ZoneRange(map)
      local st = "ok"
      if ne > n * 0.4 then st = "elite" elseif nd > n * 0.4 or (lo and lo > L + 4) then st = "danger" end
      table.insert(out, { map = map, n = n, lo = lo, hi = hi, status = st, learned = learned })
    end
  end
  return out
end

local function MobAreas(it, idx)
  local out = {}
  local L = L0()
  local by = {}
  for npc, y in pairs(MobsFor(it, idx)) do
    Tick()
    local m = idx and idx[npc]
    for map, pts in pairs(MobSpawns(npc)) do
      local a = by[map]
      if not a then a = { map = map, n = 0, lo = 99, hi = 0, mobs = {}, learned = false }; by[map] = a end
      a.n = a.n + #pts
      a.mobs[npc] = #pts
      if m then a.lo = math.min(a.lo, m.lo); a.hi = math.max(a.hi, m.hi); if m.learned then a.learned = true end end
      if ns.db and ns.db.loot and ns.db.loot[npc] then a.learned = true end
    end
  end
  for _, a in pairs(by) do
    if a.lo == 99 then a.lo, a.hi = ZoneRange(a.map) end
    a.status = (a.hi and a.hi > L + 2) and "danger" or "ok"
    table.insert(out, a)
  end
  return out
end

-- 1.3i (P89, S 03:25 und Pr 12:25: Gebiete waren nur je Skill Stufe, also falsch): Fang Raten je Fisch und Gebiet als Daten
-- (Daten\FWW_Fisch_Gebiete.lua, von Pr aus VMaNGOS fishing_loot_template erzeugt): ns.FISH_AREAS[item] = { [uiMap] = Prozent }.
-- Gibt es fuer einen Fisch Daten, zaehlen nur Gebiete mit Rate (und Gebiete, in denen du ihn schon gefangen hast). Ohne Daten
-- (zb Forever eigene Zonen) wie bisher ueber die Skill Stufe. Die Skill Grenze je Gebiet bleibt FISH_ZONE
local function FishData(id) return ns.FISH_AREAS and ns.FISH_AREAS[id] end
ns.FishData = FishData
-- 1.5.00027 (A188, S 04:19): Angel Gebiete auch aus GatherMate2 (Schwaerme) und selbst geangelten Zonen, nicht nur die
-- eingebaute Liste. Stufe aus dem Zonen Level (ns.zones), wie die Tabelle oben: bis 10 -70, bis 20 -20, bis 30 55, bis 40 130,
-- bis 50 205, sonst 330. Neue Zonen kommen einmal je Sitzung dazu, sobald GatherMate geladen ist
local fishZonesDone = false
local function EnsureFishZones()
  if fishZonesDone then return end
  local t = GMDB and GMDB("Fishing")
  if not t then return end
  fishZonesDone = true
  local function Base(map)
    local z = ns.zones and ns.zones[map]
    local lo = z and z.min
    if not lo then return nil end
    if lo <= 10 then return -70 elseif lo <= 20 then return -20 elseif lo <= 30 then return 55
    elseif lo <= 40 then return 130 elseif lo <= 50 then return 205 end
    return 330
  end
  local add = {}
  for map in pairs(t) do if type(map) == "number" and not FISH_ZONE[map] then add[map] = true end end
  local db = DB()
  for map in pairs(db and db.prof and db.prof.fishZone or {}) do if type(map) == "number" and not FISH_ZONE[map] then add[map] = true end end
  local n = 0
  for map in pairs(add) do local b = Base(map); if b then FISH_ZONE[map] = b; n = n + 1 end end
  if ns.TestLog and n > 0 then ns.TestLog("BERUFE", ("Angel Gebiete aus GatherMate und eigenen Fundorten dazu: %d"):format(n)) end
end
B.EnsureFishZones = EnsureFishZones
local function FishFits(it, map, base)
  local d = FishData(it.id)
  if d and next(d) then return (d[map] or 0) > 0, d[map] end
  for _, b in ipairs(it.tiers or {}) do if b == base then return true end end
  return false
end
local function FishMaps(it)
  local maps = {}
  EnsureFishZones()
  for map in pairs(FISH_ZONE) do maps[map] = true end
  for map in pairs(FishData(it.id) or {}) do maps[map] = true end
  return maps
end
local function FishAreas(it)
  local out = {}
  local db = DB()
  local L = L0()
  for map in pairs(FishMaps(it)) do
    local base = FISH_ZONE[map]
    local caught = db and db.prof.fishZone[map] and db.prof.fishZone[map][it.id]
    local fits, pct = FishFits(it, map, base)
    if fits or caught then
      local spots = 0
      for _, s in pairs(db and db.prof.fish[map] or {}) do spots = spots + 1 end
      local schools = 0
      if it.school then
        local t = GMDB("Fishing")
        for _, node in pairs(t and t[map] or {}) do if node == it.school then schools = schools + 1 end end
      end
      local lo, hi = ZoneRange(map)
      table.insert(out, { map = map, n = spots + schools, spots = spots, schools = schools, lo = lo, hi = hi, pct = pct,
        status = (lo and lo > L + 4) and "danger" or "ok", learned = caught and true or (spots > 0), need = base and FishNeed(base) or nil })
    end
  end
  return out
end

-- Gebiete berechnen (Mobs brauchen den Index, darum mit Rueckruf)
function ns.ProfAreas(id, cb)
  local it = BYID[id]
  if not it then if cb then cb({}) end return {} end
  local key = id .. ":" .. L0()
  local c = areaCache[key]
  if c and GetTime() - c.t < 60 then if cb then cb(c.list) end return c.list end
  local function Done(list)
    -- Gebiet der anderen Fraktion markieren, kommt ans Ende
    for _, a in ipairs(list) do if ns.EnemyZone and ns.EnemyZone(a.map) then a.status = "enemy" end end
    -- Reihenfolge: passende zuerst, dann nach Anzahl Stellen
    local rank = { ok = 0, danger = 1, elite = 2, enemy = 3 }
    table.sort(list, function(a, b)
      if rank[a.status] ~= rank[b.status] then return rank[a.status] < rank[b.status] end
      return a.n > b.n
    end)
    areaCache[key] = { t = GetTime(), list = list }
    if cb then cb(list) end
    return list
  end
  local kind = PROF[it.prof].kind
  if kind == "node" then return Done(NodeAreas(it)) end
  if kind == "fish" then return Done(FishAreas(it)) end
  local idx = ns.ProfMobIndex(function(ix) Job(function() return MobAreas(it, ix) end, function(list) Done(list or {}) end) end)
  return nil
end
function ns.ProfAreasCached(id)
  local c = areaCache[id .. ":" .. L0()]
  return c and c.list
end

------------------------------------------------------------
-- Rezepte: AtlasLoot plus was deine Charaktere im Berufsfenster gesehen haben
------------------------------------------------------------
local PROF_NAMES = { [1] = TR"Erste Hilfe", [2] = TR"Schmiedekunst", [3] = TR"Lederverarbeitung", [4] = TR"Alchemie", [5] = TR"Kräuterkunde",
  [6] = TR"Kochkunst", [7] = TR"Bergbau", [8] = TR"Schneiderei", [9] = TR"Ingenieurskunst", [10] = TR"Verzauberkunst", [11] = TR"Angeln",
  [12] = TR"Kürschnerei", [13] = TR"Gifte" }
local function CharKey() return (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?") end
B.CharKey = CharKey

local ALMODS = { "AtlasLootContinued_Crafting", "AtlasLootClassic_Crafting", "AtlasLoot_Crafting" }
-- fremdes Addon kann alt oder kaputt sein: nur Tabellen anfassen (Sim 17.2: AtlasLoot.Data war eine Zahl)
local function Tbl(v) return type(v) == "table" and v or nil end
local function ALProf() local AL = Tbl(_G.AtlasLoot); local D = AL and Tbl(AL.Data); return AL, D and Tbl(D.Profession) end
local function ALStorage() local AL = Tbl(_G.AtlasLoot); local I = AL and Tbl(AL.ItemDB); return I and Tbl(I.Storage) end
function ns.HasAtlasLoot() local _, P = ALProf(); return P ~= nil end
-- 1.3zza (P131, S Log 03:15 Kochen "Rezepte leer, 0 Zutaten" mit AtlasLoot an): ist ein AtlasLoot Berufe Modul (Crafting)
-- ueberhaupt geladen oder ladbar? Ohne Modul gibt es keine Rezepte aus AtlasLoot, nur die aus deinen Berufsfenstern
function ns.ALCraftState()
  local ST = ALStorage()
  local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
  local exists = (C_AddOns and C_AddOns.DoesAddOnExist) or nil
  local getInfo = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
  for _, m in ipairs(ALMODS) do
    if (ST and ST[m]) or (isLoaded and isLoaded(m)) then return "geladen", m end
  end
  for _, m in ipairs(ALMODS) do
    local ok, there = false, nil
    if exists then ok, there = pcall(exists, m) elseif getInfo then local ok2, nm = pcall(getInfo, m); ok, there = ok2, nm ~= nil end
    if ok and there then return "aus", m end
  end
  return "fehlt"
end
local recipeIdx -- [reagent] = { { spell, created, prof, skill, count } }
local function LoadAL()
  local ST = ALStorage()
  if not ST then return end
  local load = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
  local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
  for _, m in ipairs(ALMODS) do
    if not ST[m] and load and not (InCombatLockdown and InCombatLockdown()) then
      if not (isLoaded and isLoaded(m)) then pcall(load, m) end
    end
  end
end
-- 1.4zd (P170 M22): Rezepte zuerst aus der eigenen Daten Datei Daten\FWW_Rezepte.lua (cMaNGOS classic-db, Pr P196),
-- Format FWW_REZEPTE[Zauber] = { Skill Linie, Skill, Item, Menge, { Reagenz, Anzahl, ... }, Quelle }.
-- AtlasLoot ist danach nur noch Zusatz fuer Rezepte, die die Datei nicht kennt.
local SKILL_LINE_PROF = { [129] = 1, [164] = 2, [165] = 3, [171] = 4, [182] = 5, [185] = 6, [186] = 7, [197] = 8,
  [202] = 9, [333] = 10, [356] = 11, [393] = 12, [40] = 13 }
local function DataRecipes(idx, seen)
  local D = Tbl(_G.FWW_REZEPTE) or Tbl(ns.FWW_REZEPTE)
  if not D then return 0 end
  local n = 0
  for spell, e in pairs(D) do
    if type(spell) == "number" and type(e) == "table" and not seen[spell] then
      seen[spell] = true
      n = n + 1
      if n % 200 == 0 then Tick() end
      local line = e[1]
      local prof = (type(line) == "number" and PROF_NAMES[SKILL_LINE_PROF[line] or 0]) or (type(line) == "string" and TR(line)) or "?"
      local reag = Tbl(e[5]) or {}
      for i = 1, #reag - 1, 2 do
        local rid, cnt = reag[i], reag[i + 1]
        if type(rid) == "number" and BYID[rid] then
          idx[rid] = idx[rid] or {}
          table.insert(idx[rid], { spell = spell, created = type(e[3]) == "number" and e[3] or nil, prof = prof,
            skill = tonumber(e[2]) or 0, count = tonumber(cnt) or 1, src = type(e[6]) == "string" and e[6] or nil,
            made = tonumber(e[4]) or 1, reag = reag })
        end
      end
    end
  end
  return n
end
function ns.ProfRecipeDataCount() local D = Tbl(_G.FWW_REZEPTE) or Tbl(ns.FWW_REZEPTE); local n = 0; for _ in pairs(D or {}) do n = n + 1 end; return n end
local function BuildRecipes()
  local idx = {}
  local seen = {}
  local nData = DataRecipes(idx, seen)
  if ns.TestLog then ns.TestLog("BERUFE", "Rezepte Datei M22: " .. nData .. " Rezepte") end
  local AL, P = ALProf()
  if not (P and type(P.GetProfessionData) == "function") then return idx end
  LoadAL()
  for _, m in ipairs(ALMODS) do
    local ST = ALStorage()
    local st = ST and ST[m]
    for _, content in pairs(type(st) == "table" and st or {}) do
      if type(content) == "table" and type(rawget(content, "items")) == "table" then
        for _, boss in ipairs(content.items) do
          for _, dif in pairs(type(boss) == "table" and boss or {}) do
            if type(dif) == "table" then
              for _, e in ipairs(dif) do
                local spell = type(e) == "table" and e[2]
                if type(spell) == "number" and not seen[spell] then
                  seen[spell] = true
                  Tick()
                  local ok, d = pcall(P.GetProfessionData, spell)
                  if ok and type(d) == "table" and type(d[6]) == "table" then
                    for i, rid in ipairs(d[6]) do
                      if BYID[rid] then
                        idx[rid] = idx[rid] or {}
                        table.insert(idx[rid], { spell = spell, created = d[1], prof = PROF_NAMES[d[2]] or "?", skill = d[3] or 0, count = (d[7] and d[7][i]) or 1 })
                      end
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
  end
  return idx
end
local recipeBusy, recipeWait = false, {}
function ns.ProfRecipeIndex(cb)
  if recipeIdx then if cb then cb(recipeIdx) end return recipeIdx end
  if cb then table.insert(recipeWait, cb) end
  if recipeBusy then return end
  recipeBusy = true
  Job(BuildRecipes, function(res)
    local list = res or {}
    -- leer (AtlasLoot noch nicht geladen, im Kampf uebersprungen): spaeter neu versuchen
    recipeIdx = next(list) and list or nil
    recipeBusy = false
    local w = recipeWait; recipeWait = {}
    for _, f in ipairs(w) do pcall(f, list) end
  end)
end

-- 19.31: fuer Hinweise und das Test Log, ohne neu zu rechnen
function ns.ProfRecipeIndexNow() return recipeIdx end
-- 1.4zzv (M22, S: kein geschaetzter Wert bei den Rezepten): Wert vom Ergebnis (Menge mal Item Wert wie bei Farm,
-- Haendler oder Auktionshaus) und Kosten der Zutaten. Gibt wert, kosten (Kupfer, 0 wenn unbekannt)
function ns.ProfRecipeValue(e)
  if type(e) ~= "table" or not ns.ItemValue then return 0, 0 end
  local v = e.created and (ns.ItemValue(e.created) or 0) * (e.made or 1) or 0
  local c = 0
  if type(e.reag) == "table" then
    for i = 1, #e.reag - 1, 2 do
      local rid, cnt = e.reag[i], e.reag[i + 1]
      if type(rid) == "number" then c = c + (ns.ItemValue(rid) or 0) * (tonumber(cnt) or 1) end
    end
  elseif type(e.rmap) == "table" then
    for rid, cnt in pairs(e.rmap) do c = c + (ns.ItemValue(rid) or 0) * (tonumber(cnt) or 1) end
  end
  return v, c
end
-- Rezepte fuer eine Sache: { { name, prof, skill, count, who = { "du", "Name" }, known } }
function ns.ProfRecipes(id)
  local out, byKey = {}, {}
  local db = DB()
  local me = CharKey()
  local function Who(created, name)
    local who, mine = {}, false
    for ck, list in pairs(db and db.recipes or {}) do
      for rn, r in pairs(list) do
        if (created and r.c == created) or rn == name then
          if ck == me then mine = true; table.insert(who, 1, TR"du") else table.insert(who, (ck:match("^([^%-]+)") or ck)) end
          break
        end
      end
    end
    return who, mine
  end
  for _, r in ipairs(recipeIdx and recipeIdx[id] or {}) do
    local name = (ns.Api.GetSpellInfo and ns.Api.GetSpellInfo(r.spell)) or (r.created and ns.Api.GetItemInfo(r.created)) or (TR"Rezept " .. r.spell)
    local who, mine = Who(r.created, name)
    -- 1.4zzv (M56): Rezept auch ohne geoeffnetes Berufsfenster als bekannt erkennen (Zauber des Rezepts gelernt)
    if not mine and r.spell and IsPlayerSpell then
      local okK, kn = pcall(IsPlayerSpell, r.spell)
      if okK and kn then mine = true; table.insert(who, 1, TR"du") end
    end
    local e = { name = name, prof = r.prof, skill = r.skill, count = r.count, who = who, known = mine, created = r.created, src = r.src,
      made = r.made, reag = r.reag }
    -- 1.4u: wer koennte es lernen (Beruf mit genug Skill, Rezept noch nicht bekannt)
    if #who == 0 and db and db.skills and r.prof then
      for ck, sk in pairs(db.skills) do
        local v = sk[r.prof]
        if v and v >= (r.skill or 0) then
          e.canLearn = e.canLearn or {}
          table.insert(e.canLearn, ck == me and TR"du" or (ck:match("^([^%-]+)") or ck))
        end
      end
    end
    byKey[r.created or name] = e
    table.insert(out, e)
  end
  -- Rezepte aus dem Berufsfenster, die AtlasLoot nicht kennt
  for ck, list in pairs(db and db.recipes or {}) do
    for rn, r in pairs(list) do
      if r.r and r.r[id] then
        local e = byKey[r.c or rn]
        if not e then
          local who, mine = Who(r.c, rn)
          e = { name = rn, prof = r.p or "?", skill = r.s or 0, count = r.r[id], who = who, known = mine, created = r.c, learned = true, rmap = r.r }
          byKey[r.c or rn] = e
          table.insert(out, e)
        end
      end
    end
  end
  table.sort(out, function(a, b) if a.skill ~= b.skill then return a.skill < b.skill end return a.name < b.name end)
  return out
end

-- Berufsfenster lesen (alle Rezepte mit Zutaten) und accountweit merken
local function ReadTrade(craft)
  local db = DB()
  if not db then return end
  local me = CharKey()
  db.recipes[me] = db.recipes[me] or {}
  local list = db.recipes[me]
  local prof, num
  if craft then
    prof = GetCraftDisplaySkillLine and GetCraftDisplaySkillLine() or (GetCraftName and GetCraftName())
    num = GetNumCrafts and GetNumCrafts() or 0
  else
    prof = GetTradeSkillLine and GetTradeSkillLine()
    num = GetNumTradeSkills and GetNumTradeSkills() or 0
  end
  for i = 1, (Plain(num) or 0) do
    local name, typ, _
    if craft then name, _, typ = GetCraftInfo(i) else name, typ = GetTradeSkillInfo(i) end
    if name and typ ~= "header" then
      local link = craft and (GetCraftItemLink and GetCraftItemLink(i)) or (not craft and GetTradeSkillItemLink and GetTradeSkillItemLink(i))
      local created = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
      local reag = {}
      local nr = craft and (GetCraftNumReagents and GetCraftNumReagents(i)) or (not craft and GetTradeSkillNumReagents and GetTradeSkillNumReagents(i)) or 0
      for r = 1, (Plain(nr) or 0) do
        local rl = craft and (GetCraftReagentItemLink and GetCraftReagentItemLink(i, r)) or (not craft and GetTradeSkillReagentItemLink and GetTradeSkillReagentItemLink(i, r))
        local rid = type(rl) == "string" and tonumber(rl:match("item:(%d+)")) or nil
        local cnt
        if craft then cnt = select(3, GetCraftReagentInfo(i, r)) else cnt = select(3, GetTradeSkillReagentInfo(i, r)) end
        if rid then reag[rid] = Plain(cnt) or 1 end
      end
      list[name] = { c = created, r = reag, p = prof }
    end
  end
end

------------------------------------------------------------
-- Lernen: Kraeuter, Erz, Angelstellen, Wildtiere
------------------------------------------------------------
local BEAST = { ["Wildtier"] = true, ["Beast"] = true, ["Bête"] = true, ["Bestia"] = true }
local function NpcFromGUID(g)
  if type(g) ~= "string" then return end
  local t, _, _, _, _, id = strsplit("-", g)
  if t == "Creature" then return tonumber(id) end
end
local function LearnType(unit)
  if not (UnitExists and ns.Api.U(UnitExists, unit)) or (UnitIsPlayer and ns.Api.U(UnitIsPlayer, unit)) then return end
  local npc = NpcFromGUID(Plain(UnitGUID(unit)))
  if not npc then return end
  local db = DB()
  if not db then return end
  local ct = UnitCreatureType and UnitCreatureType(unit)
  if not ct then return end
  local v = BEAST[ct] and 1 or 0
  if db.prof.ctype[npc] ~= v then
    db.prof.ctype[npc] = v
    if mobIdx and mobIdx[npc] then mobIdx[npc].beast = (v == 1); mobIdx[npc].learned = true end
  end
end
local function PlayerPos()
  local map = ns.PlayerMap and ns.PlayerMap()
  local pos = map and C_Map.GetPlayerMapPosition(map, "player")
  if not pos then return end
  local x, y = pos:GetXY()
  return map, x, y
end
local ITEM_NODE = {}
for _, it in ipairs(ITEMS.herb) do for n in pairs(it.nodes) do ITEM_NODE[it.id] = n end end
for _, it in ipairs(ITEMS.mine) do
  local best, bs
  for n, s in pairs(it.nodes) do if not bs or s < bs then best, bs = n, s end end
  ITEM_NODE[it.id] = best
end
local FISH_ID = {}
for _, it in ipairs(ITEMS.fish) do FISH_ID[it.id] = it end

local function LearnLoot()
  if not GetNumLootItems then return end
  local db = DB()
  if not db then return end
  local map, x, y = PlayerPos()
  if not map then return end
  local fishing = IsFishingLoot and IsFishingLoot()
  local num = Plain(GetNumLootItems()) or 0
  pcall(ns.ProfRateCount, map, fishing, num)
  for slot = 1, num do
    local link = GetLootSlotLink and GetLootSlotLink(slot)
    local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
    if id then
      if fishing then
        local fx = FISH_ID[id]
        if fx then
          db.prof.fish[map] = db.prof.fish[map] or {}
          local key = math.floor(x / 0.02) * 100 + math.floor(y / 0.02)
          local s = db.prof.fish[map][key]
          if not s then s = { x = x, y = y, n = 0, items = {} }; db.prof.fish[map][key] = s end
          s.n = s.n + 1
          s.items[id] = (s.items[id] or 0) + 1
          db.prof.fishZone[map] = db.prof.fishZone[map] or {}
          db.prof.fishZone[map][id] = (db.prof.fishZone[map][id] or 0) + 1
        end
      else
        local node = ITEM_NODE[id]
        if node then
          -- nur wenn die Beute von einem Objekt kommt (Kraut oder Ader), nicht von einem Mob
          local fromObj = false
          local ok, src = pcall(function() return { GetLootSourceInfo(slot) } end)
          if ok and type(src) == "table" then
            for k = 1, #src, 2 do
              local g = src[k]
              if type(g) == "string" and g:find("^GameObject") then fromObj = true end
            end
          end
          if fromObj then
            db.prof.nodes[map] = db.prof.nodes[map] or {}
            local coord = math.floor(x * 10000 + 0.5) * 1e6 + math.floor(y * 10000 + 0.5) * 100.0
            -- in der Naehe schon bekannt? Dann nicht doppelt
            local near = false
            for c in pairs(db.prof.nodes[map]) do
              local cx, cy = Decode(c)
              if math.abs(cx - x) < 0.004 and math.abs(cy - y) < 0.004 then near = true; break end
            end
            if not near then db.prof.nodes[map][coord] = node; cellCache[map] = nil end
          end
        end
      end
    end
  end
end

-- 1.5.00004 (addon_ideen.md, wie FlugLernen.lua): selbst gelernte Fundorte (Kraut, Ader) teilen, Art n. Schluessel
-- Karte mal MAP_F plus Zelle (100 mal 100 je Karte), Wert Knoten Art. Ohne Namen, ohne Zeit, hoechstens MAX je Sendung
ns.FUND_TEILEN = { ON = true, MAP_F = 10000, MIN = 2, MAX = 120 }
do
  local tf = CreateFrame("Frame")
  ns.RegEv(tf, "PLAYER_LOGIN")
  tf:SetScript("OnEvent", function()
    local FT = ns.FUND_TEILEN
    if not (FT.ON and ns.DataShareAddKind) then return end
    ns.DataShareAddKind("n", function(key, v)
      if not (key and key > FT.MAP_F and v and v > 0) then return false, "Werte" end
      local map = math.floor(key / FT.MAP_F)
      if ns.ZoneName and not ns.ZoneName(map) then return false, "Karte" end
      if not NODE_ITEM[v] then return false, "Knoten" end
      return true
    end, function()
      local db, out, n = DB(), {}, 0
      for map, list in pairs(db and db.prof and db.prof.nodes or {}) do
        for coord, node in pairs(list) do
          if n >= FT.MAX then return out end
          local x, y = Decode(coord)
          local c = math.min(99, math.floor(x * 100)) * 100 + math.min(99, math.floor(y * 100))
          local key = map * FT.MAP_F + c
          if not out[key] then out[key] = node; n = n + 1 end
        end
      end
      return out
    end)
  end)
end

local lf = CreateFrame("Frame")
ns.RegEv(lf, "LOOT_OPENED")
ns.RegEv(lf, "PLAYER_TARGET_CHANGED")
ns.RegEv(lf, "UPDATE_MOUSEOVER_UNIT")
ns.RegEv(lf, "NAME_PLATE_UNIT_ADDED")
ns.RegEv(lf, "TRADE_SKILL_SHOW")
ns.RegEv(lf, "TRADE_SKILL_UPDATE")
ns.RegEv(lf, "TRADE_SKILL_LIST_UPDATE") -- 1.3zl: Name im neueren Client, das ausgelassene alte ersetzt es
ns.RegEv(lf, "CRAFT_SHOW")
ns.RegEv(lf, "CRAFT_UPDATE")
ns.RegEv(lf, "PLAYER_LOGIN")
local tradeAt = 0
B.frame = lf
lf:SetScript("OnEvent", function(_, e, arg)
  if e == "LOOT_OPENED" then pcall(LearnLoot)
  elseif e == "PLAYER_TARGET_CHANGED" then pcall(LearnType, "target")
  elseif e == "UPDATE_MOUSEOVER_UNIT" then pcall(LearnType, "mouseover")
  elseif e == "NAME_PLATE_UNIT_ADDED" then if arg then pcall(LearnType, arg) end
  elseif e == "TRADE_SKILL_SHOW" or e == "TRADE_SKILL_UPDATE" or e == "TRADE_SKILL_LIST_UPDATE" or e == "CRAFT_SHOW" or e == "CRAFT_UPDATE" then
    -- nicht bei jedem Update, das Fenster feuert oft
    if GetTime() - tradeAt > 2 then
      tradeAt = GetTime()
      local craft = e:find("CRAFT") and true or false
      C_Timer.After(0.5, function() pcall(ReadTrade, craft) end)
    end
  elseif e == "PLAYER_LOGIN" then
    -- alte Zeitstempel aus der letzten Sitzung (GetTime faengt neu an)
    local db = ns.db
    for _, st in ipairs(db and db.opt and db.opt.prof and db.opt.steps or {}) do
      for _, a in ipairs(st.acts or {}) do a.arrive = nil end
    end
  end
end)

------------------------------------------------------------
-- Route planen
------------------------------------------------------------
local ACT_NODE = 0.12    -- Anteil der bekannten Stellen (Wowhead kennt alle moeglichen), an denen gerade etwas waechst
local ACT_LEARNED = 0.3  -- selber gesehene Stellen sind oefter besetzt
local PER_NODE = { herb = 1.6, mine = 2.0 }
local GATHER_SEC = 5     -- Absitzen, sammeln, weiter
local RESPAWN_MOB = 330
local MAX_PTS = 22

-- Welt Koordinaten (fuer Laengen)
local function W(map, x, y)
  if ns.MapWorld then return ns.MapWorld(map, x, y) end
  if not (C_Map.GetWorldPosFromMapPos and CreateVector2D) then return end
  local ok, c, w = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
  if not ok or not w then return end
  local wx, wy = w:GetXY()
  return c, wx, wy
end

-- Runde: naechster Nachbar ab dem Punkt nahe beim Start, dann 2 opt
-- 1.5a (E1, Pr 03:10: Durotar 1044 yd zurueck zur ersten Stelle): geschlossene Runde. Der Rueckweg zaehlt mit (2 opt war
-- schon im Kreis), dazu Or opt (1 bis 3 Stellen an einen besseren Platz) und mehrere Startpunkte (ns.TOUR.STARTS).
-- Danach beginnt die Runde bei der Stelle, die dir am naechsten ist
ns.TOUR = { STARTS = 6, OROPT = 3, WEG = true, WEG_MS = 120, WEG_MAX_N = 60, NACHBARN = 8 }
-- 1.5.00028 (A191 Teil 4, Hyjal): Abstand ueber das Gelaende (ns.GridDist, Weg um Berge und Schluchten) statt Luftlinie.
-- 1.5.00029 (Review R 1.5): nie Weg und Luftlinie mischen. Gemessen werden nur die Nachbarn (je Stelle die NACHBARN naechsten
-- nach Luftlinie, je Richtung), alle anderen Paare sind Luftlinie mal Faktor (Mittel aus Weg durch Luftlinie der gemessenen).
-- Reicht die Zeit (WEG_MS) nicht fuer alle Nachbarn, gilt fuer die ganze Runde Luftlinie mal Faktor (gleiches Mass ueberall).
-- ns.TOUR.WEG = false: wie vor 00028 nur Luftlinie
local function MakeD(pts)
  local n = #pts
  local function Air(a, b) return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) end
  local T = ns.TOUR
  if not (T.WEG ~= false and ns.GridDist and debugprofilestop and n >= 3 and n <= (T.WEG_MAX_N or 60)) then return Air end
  local K = math.min(T.NACHBARN or 8, n - 1)
  local weg, spent, sumW, sumA, voll = {}, 0, 0, 0, true
  for i = 1, n do
    local a = pts[i]
    local near = {}
    for j = 1, n do if j ~= i then near[#near + 1] = j end end
    table.sort(near, function(x, y) return Air(a, pts[x]) < Air(a, pts[y]) end)
    local wa = {}
    weg[a] = wa
    for k = 1, K do
      local b = pts[near[k]]
      local air = Air(a, b)
      if a.map == b.map and a.x and b.x and air >= 30 then
        if spent > (T.WEG_MS or 120) then voll = false; break end
        local t0 = debugprofilestop()
        local ok, g = pcall(ns.GridDist, a.map, a.x, a.y, b.x, b.y)
        spent = spent + (debugprofilestop() - t0)
        local v = (ok and g and g > air) and g or air
        wa[b] = v
        sumW, sumA = sumW + v, sumA + air
      end
    end
    if not voll then break end
  end
  local fac = (sumA > 0) and math.max(1, sumW / sumA) or 1
  if ns.TestLog then ns.TestLog("BERUFE", ("Runde Abstaende: %d Stellen, Gelaende Faktor %.2f, %s, %d ms"):format(n, fac, voll and "Nachbarn ueber das Gelaende" or "Zeit reichte nicht, ganze Runde Luftlinie mal Faktor", math.floor(spent))) end
  if not voll then return function(a, b) return Air(a, b) * fac end end
  return function(a, b)
    local wa = weg[a]; local v = wa and wa[b]
    if v then return v end
    local wb = weg[b]; v = wb and wb[a]
    if v then return v end
    return Air(a, b) * fac
  end
end
local function TourOne(pts, cx, cy, Dext)
  local left = {}
  for i, p in ipairs(pts) do left[i] = p end
  local out = {}
  while #left > 0 do
    local bi, bd
    for i, p in ipairs(left) do
      local d = (p.wx - cx) ^ 2 + (p.wy - cy) ^ 2
      if not bd or d < bd then bi, bd = i, d end
    end
    local p = table.remove(left, bi)
    table.insert(out, p)
    cx, cy = p.wx, p.wy
  end
  local D = Dext or MakeD(out)
  local n = #out
  local improved, guard = true, 0
  while improved and guard < 30 do
    improved = false; guard = guard + 1
    for i = 1, n - 2 do
      for j = i + 2, n do
        local a, b = out[i], out[i + 1]
        local c, d = out[j], out[j % n + 1]
        if d ~= a then
          local delta = D(a, c) + D(b, d) - D(a, b) - D(c, d)
          if delta < -1 then
            local l, r = i + 1, j
            while l < r do out[l], out[r] = out[r], out[l]; l = l + 1; r = r - 1 end
            improved = true
          end
        end
      end
    end
    -- Or opt: Stueck aus 1 bis OROPT Stellen an die guenstigste andere Stelle im Kreis setzen
    if not improved and n >= 5 then
      for seg = 1, math.min(ns.TOUR.OROPT, n - 3) do
        for i = 1, n do
          local p0, s1 = out[(i - 2) % n + 1], out[i]
          local se = out[(i + seg - 2) % n + 1]
          local p1 = out[(i + seg - 1) % n + 1]
          local gain = D(p0, s1) + D(se, p1) - D(p0, p1)
          if gain > 1 then
            local piece, rest = {}, {}
            for k = 0, seg - 1 do piece[#piece + 1] = out[(i + k - 1) % n + 1] end
            local inP = {}
            for _, p in ipairs(piece) do inP[p] = true end
            for _, p in ipairs(out) do if not inP[p] then rest[#rest + 1] = p end end
            local bj, bc, rev
            for j = 1, #rest do
              local a, b = rest[j], rest[j % #rest + 1]
              local c1 = D(a, piece[1]) + D(piece[#piece], b) - D(a, b)
              local c2 = D(a, piece[#piece]) + D(piece[1], b) - D(a, b)
              if not bc or c1 < bc then bj, bc, rev = j, c1, false end
              if c2 < bc then bj, bc, rev = j, c2, true end
            end
            if bc and bc < gain - 1 then
              local nw = {}
              for j = 1, #rest do
                nw[#nw + 1] = rest[j]
                if j == bj then
                  if rev then for k = #piece, 1, -1 do nw[#nw + 1] = piece[k] end
                  else for k = 1, #piece do nw[#nw + 1] = piece[k] end end
                end
              end
              out = nw
              improved = true
              break
            end
          end
        end
        if improved then break end
      end
    end
  end
  return out
end
local function CycAir(o)
  local len = 0
  for i = 1, #o do
    local a, b = o[i], o[i % #o + 1]
    len = len + math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2)
  end
  return len
end
local function Tour(pts, sx, sy)
  if #pts <= 1 then return pts end
  local n = #pts
  -- Startpunkte: der naechste zu dir (oder der erste), dazu gleichmaessig verteilt
  local first = 1
  if sx and sy then
    local bd
    for i, p in ipairs(pts) do
      local d = (p.wx - sx) ^ 2 + (p.wy - sy) ^ 2
      if not bd or d < bd then first, bd = i, d end
    end
  end
  local starts, seen = { first }, { [first] = true }
  local k = math.min(ns.TOUR.STARTS, n)
  for j = 1, k - 1 do
    local idx = math.floor(j * n / k) + 1
    if idx <= n and not seen[idx] then seen[idx] = true; starts[#starts + 1] = idx end
  end
  local best, bl
  local D = MakeD(pts)   -- 1.5.00028: ein Abstands Speicher fuer alle Startpunkte, Laenge ueber das Gelaende vergleichen
  for _, si in ipairs(starts) do
    local o = TourOne(pts, pts[si].wx, pts[si].wy, D)
    local l = 0
    for i = 1, #o do l = l + D(o[i], o[i % #o + 1]) end
    if not bl or l < bl then best, bl = o, l end
  end
  -- im Kreis drehen: Beginn bei der Stelle, die dir am naechsten ist
  if sx and sy and best then
    local bi, bd
    for i, p in ipairs(best) do
      local d = (p.wx - sx) ^ 2 + (p.wy - sy) ^ 2
      if not bd or d < bd then bi, bd = i, d end
    end
    if bi and bi > 1 then
      local r = {}
      for i = 0, #best - 1 do r[#r + 1] = best[(bi + i - 1) % #best + 1] end
      best = r
    end
  end
  return best
end
local function TourLen(pts)
  local len = 0
  for i = 1, #pts do
    local a, b = pts[i], pts[i % #pts + 1]
    -- 19.24 (Sascha Teil 1 Punkt 4): Laufweg ueber das Netz wie in der Route (vorher Luftlinie mal 1.2)
    len = len + ((ns.WalkYards and ns.WalkYards(a, b)) or math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) * 1.2)
  end
  return len
end

-- Punkte einer Zone fuer die gewaehlten Sachen
local function ZonePoints(map, sel, opt, idx)
  local pts = {}
  local value = 0  -- Stueck pro Runde (Schaetzung)
  local warn = {}
  local found = {}
  -- Kraeuter und Erz (gemischt in einer Runde)
  local cells = ZoneCells(map)
  local merge = {}
  for _, it in ipairs(sel.node) do
    -- 1.4zzx (Pr BER 01:25): Erz Runde gibt ihren Skill mit (opt.skillFor), sonst der echte Skill
    local skill = opt.ignoreSkill and 999 or (opt.skillFor and opt.skillFor[it.prof]) or (ns.ProfSkill(it.prof) or 0)
    for node, need in pairs(NodesOf(it)) do
      if skill >= need then
        for _, c in ipairs(cells[node] or {}) do
          local st = DangerAt(map, c[1], c[2])
          if not ((st == "elite" and opt.avoidElite) or (st and st ~= "elite" and opt.avoidDanger)) then
            local key = math.floor(c[1] / 0.06) * 100 + math.floor(c[2] / 0.06)
            local m = merge[key]
            if not m then m = { sx = 0, sy = 0, n = 0, names = {}, st = st, items = {} }; merge[key] = m end
            m.sx = m.sx + c[1] * c[3]; m.sy = m.sy + c[2] * c[3]; m.n = m.n + c[3]
            m.names[it.id] = true
            -- selbst gesehene Stellen hoeher gewichten, aber nur die, nicht die ganze Zelle
            local nl = math.min(c[3], c.nl or 0)
            m.items[it.prof] = (m.items[it.prof] or 0) + (c[3] - nl) * ACT_NODE + nl * ACT_LEARNED
            if st then m.st = st end
            found[it.id] = true
          end
        end
      end
    end
  end
  for _, m in pairs(merge) do
    local x, y = m.sx / m.n, m.sy / m.n
    local c, wx, wy = W(map, x, y)
    if wx then
      local per = 0
      for prof, n in pairs(m.items) do per = per + n * (PER_NODE[prof] or 1.5) end
      table.insert(pts, { map = map, x = x, y = y, wx = wx, wy = wy, cont = c, n = m.n, per = per, names = m.names, st = m.st, kind = "node" })
    end
  end
  -- Mobs (Stoff, Leder, Fleisch): Stellen mit vielen passenden Mobs
  if #sel.mob > 0 and idx then
    local L = L0()
    local mcells = {}
    local skinSkill = opt.ignoreSkill and 999 or (ns.ProfSkill("skin") or 0)
    -- erst pro Mob: Ausbeute aller gewaehlten Sachen zusammen (Leder und Fleisch vom selben Wolf zaehlen den Wolf einmal)
    local npcY, npcNames, npcLv = {}, {}, {}
    for _, it in ipairs(sel.mob) do
      for npc, y in pairs(MobsFor(it, idx)) do
        local m = idx[npc]
        -- Mob nicht im Index: Level und Rang direkt aus Questie
        local lo, hi = m and m.lo, m and m.hi
        if not lo then
          lo, hi = N(npc, "minLevel"), N(npc, "maxLevel")
          lo = tonumber(lo) or L; hi = tonumber(hi) or lo
          local rank = tonumber((N(npc, "rank"))) or 0
          if rank == 1 or rank == 2 or rank == 3 then lo, hi = nil, nil end -- Elite, seltene Elite, Boss: nicht solo farmen
        end
        if lo then
          local tooHigh = hi > L + 2
          -- Kuerschnern: nur Wildtiere, die dein Skill schafft
          local skinOk = it.prof ~= "skin" or SkinNeed(lo) <= skinSkill
          if skinOk and not (tooHigh and opt.avoidDanger) and not (hi > L + 5) then
            npcY[npc] = (npcY[npc] or 0) + y
            npcNames[npc] = npcNames[npc] or {}
            npcNames[npc][it.id] = true
            npcLv[npc] = { lo, hi }
          end
        end
      end
    end
    for npc, y in pairs(npcY) do
      local lv = npcLv[npc]
      for _, p in ipairs(MobSpawns(npc)[map] or {}) do
        local cx, cy = math.floor(p[1] / 0.05), math.floor(p[2] / 0.05)
        local key = cx * 100 + cy
        local mc = mcells[key]
        if not mc then mc = { cx = cx, cy = cy, sx = 0, sy = 0, n = 0, y = 0, names = {}, mobs = {}, hi = 0, lo = 99 }; mcells[key] = mc end
        mc.sx = mc.sx + p[1]; mc.sy = mc.sy + p[2]; mc.n = mc.n + 1
        mc.y = mc.y + y
        for id in pairs(npcNames[npc]) do mc.names[id] = true; found[id] = true end
        mc.mobs[npc] = (mc.mobs[npc] or 0) + 1
        mc.hi = math.max(mc.hi, lv[2]); mc.lo = math.min(mc.lo, lv[1])
      end
    end
    -- jede Zelle mit ihren Nachbarn zusammen (Mobs stehen selten genau in einer Zelle)
    local list = {}
    for _, mc in pairs(mcells) do
      local ag = { sx = 0, sy = 0, n = 0, y = 0, names = {}, mobs = {}, hi = 0, lo = 99, cx = mc.cx, cy = mc.cy }
      for dx = -1, 1 do
        for dy = -1, 1 do
          local o = mcells[(mc.cx + dx) * 100 + (mc.cy + dy)]
          if o then
            ag.sx = ag.sx + o.sx; ag.sy = ag.sy + o.sy; ag.n = ag.n + o.n; ag.y = ag.y + o.y
            for id in pairs(o.names) do ag.names[id] = true end
            for npc, c in pairs(o.mobs) do ag.mobs[npc] = (ag.mobs[npc] or 0) + c end
            ag.hi = math.max(ag.hi, o.hi); ag.lo = math.min(ag.lo, o.lo)
          end
        end
      end
      if ag.n >= 3 then table.insert(list, ag) end
    end
    table.sort(list, function(a, b) return a.y > b.y end)
    -- keine zwei Stellen direkt nebeneinander
    local picked = {}
    for _, ag in ipairs(list) do
      local near = false
      for _, o in ipairs(picked) do if math.abs(o.cx - ag.cx) <= 1 and math.abs(o.cy - ag.cy) <= 1 then near = true; break end end
      if not near then table.insert(picked, ag) end
    end
    list = picked
    for i, mc in ipairs(list) do
      if i > 6 then break end
      local x, y = mc.sx / mc.n, mc.sy / mc.n
      local st = DangerAt(map, x, y)
      if not ((st == "elite" and opt.avoidElite)) then
        local c, wx, wy = W(map, x, y)
        if wx then
          local diff = ((mc.hi + mc.lo) / 2) - L
          local ks = ns.KillSeconds and ns.KillSeconds(diff) or 25
          local kph = math.min(3600 / (ks + 12), mc.n * 3600 / RESPAWN_MOB)
          local perKill = mc.y / mc.n
          -- so lange bleiben, bis das Lager leer ist (grosses Lager laenger), dann weiter: die Runde kommt
          -- zurueck, wenn die Mobs wieder da sind. Mehr Kills pro Besuch als ein fester Halt von 2 Minuten.
          local kills = math.min(mc.n, 10)
          local dwell = math.max(60, math.min(300, (ks + 12) * kills))
          kills = math.min(kills, dwell / (ks + 12))
          local names = {}
          for npc, cnt in pairs(mc.mobs) do table.insert(names, { npc = npc, n = cnt, name = (idx[npc] and idx[npc].name) or N(npc, "name") or "?" }) end
          table.sort(names, function(a, b) return a.n > b.n end)
          table.insert(pts, { map = map, x = x, y = y, wx = wx, wy = wy, cont = c, n = mc.n, kind = "mob", dwell = dwell,
            perHour = kph * perKill, per = kills * perKill, names = mc.names, mobs = names, st = (mc.hi > L + 2) and "danger" or st, lo = mc.lo, hi = mc.hi })
        end
      end
    end
  end
  -- Fischschwaerme (GatherMate2)
  if #sel.fish > 0 and opt.fishMode == "school" then
    local t = GMDB("Fishing")
    local skill = ns.ProfSkill("fish") or 0
    local base = FISH_ZONE[map]
    if base and skill >= FishNeed(base) then
      local merge2 = {}
      for coord, node in pairs(t and t[map] or {}) do
        local fit = SCHOOL_ITEM[node]
        if fit then
          for _, it in ipairs(sel.fish) do
            if it.id == fit.id then
              local x, y = Decode(coord)
              local key = math.floor(x / 0.03) * 100 + math.floor(y / 0.03)
              if not merge2[key] then
                local c, wx, wy = W(map, x, y)
                if wx then
                  merge2[key] = true
                  table.insert(pts, { map = map, x = x, y = y, wx = wx, wy = wy, cont = c, n = 1, kind = "school", dwell = 50, per = 4 * 0.3,
                    names = { [it.id] = true } })
                  found[it.id] = true
                end
              end
            end
          end
        end
      end
    end
  end
  for _, p in ipairs(pts) do value = value + (p.per or 0) end
  return pts, value, found
end

B.ZonePoints = ZonePoints

-- nur die besten Punkte nehmen, Mob Stellen und Schwaerme behalten (sonst verdraengen viele Kraeuter sie)
function B.Trim(pts)
  table.sort(pts, function(a, b) return (a.per or 0) > (b.per or 0) end)
  local keep, rest = {}, {}
  local nm = 0
  for _, p in ipairs(pts) do
    if p.kind ~= "node" and nm < 6 then table.insert(keep, p); nm = nm + 1 else table.insert(rest, p) end
  end
  for _, p in ipairs(rest) do if #keep >= MAX_PTS then break end table.insert(keep, p) end
  return keep
end

-- Ufer aus den Wasser Feldern der Karte (Raster 80 x 80 wie bei den Wegen): ein Land Feld (kein Berg) direkt
-- neben Wasser. Gestanden wird am Rand zum Wasser hin. Bevorzugt grosse Wasserflaechen (See, Kueste),
-- kleine Pfuetzen und schmale Baeche zaehlen weniger.
local shoreCache = {}
-- 20.3y (S Test 17:02, Tanaris gewaehlt, Ziel Tanaris 0.061,0.306 = am Rand, Weg ueber Un'Goro): die Zonen Karte ist ein
-- Rechteck, am Rand liegt Wasser der Nachbarzone mit drin. Ufer nur, wo die Zone auch wirklich diese Zone ist
local function InZone(map, x, y)
  if not (C_Map and C_Map.GetMapInfo and C_Map.GetMapInfoAtPosition and ns.ToMap) then return true end
  local info = C_Map.GetMapInfo(map)
  local cont = info and info.parentMapID
  if not cont then return true end
  local cx, cy = ns.ToMap(map, x, y, cont)
  if not cx then return true end
  local zi = C_Map.GetMapInfoAtPosition(cont, cx, cy)
  local z = zi and zi.mapID
  if not z then return true end
  if z == map then return true end
  local zi2 = C_Map.GetMapInfo(z)
  return (zi2 and zi2.parentMapID == map) and true or false
end

local function ShoreSpots(map)
  local KF = ns.Felder and ns.Felder(map)
  local Wt = KF and KF.water
  if not (Wt and next(Wt)) then return {} end
  local c = shoreCache[map]
  if c and c.rev == (ns.blockRev or 0) then return c.list end
  local Bk = KF.block or {}
  local list = {}
  for k, v in pairs(Wt) do
    local cx, cy = k % 100, math.floor(k / 100)
    -- Wasser rundherum (5 x 5): Groesse der Wasserflaeche
    local wn = 0
    for dx = -2, 2 do for dy = -2, 2 do if Wt[(cy + dy) * 100 + cx + dx] then wn = wn + 1 end end end
    for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
      local nx, ny = cx + d[1], cy + d[2]
      if nx >= 0 and nx < 80 and ny >= 0 and ny < 80 then
        local nk = ny * 100 + nx
        -- 20.3q (Log 20.3m M3, Na 23:43: Ziel y 0.006 am Kartenrand): Ufer am Rand der Karte (unter 2 % oder ueber 98 %)
        -- ist meist nur der Raster Rand, nicht nehmen
        local ux, uy = (nx + 0.5 - d[1] * 0.35) / 80, (ny + 0.5 - d[2] * 0.35) / 80
        if not Wt[nk] and not Bk[nk] and ux > 0.02 and ux < 0.98 and uy > 0.02 and uy < 0.98 and InZone(map, ux, uy) then
          list[#list + 1] = { x = ux, y = uy, wn = wn, deep = v == 2 }
          break
        end
      end
    end
  end
  shoreCache[map] = { rev = ns.blockRev or 0, list = list }
  return list
end
B.ShoreSpots = ShoreSpots

-- Angeln Open World: beste Stelle (gelernt, sonst ein Ufer aus den Wasser Feldern der Karte,
-- sonst ein Flugpunkt in einer passenden Zone, sonst die Mitte)
local function FishSpot(sel, opt, lockerer)
  local db = DB()
  -- 20.3o (Log 20.3m M3 "da kommt man nicht hin", Na 23:30): Ufer aus den Wasser Feldern muss zu Fuss erreichbar sein
  -- (nicht Insel, Bucht, Klippe). Findet sich so keins, wie bisher das naechste (lockerer)
  local strict = not lockerer
  local skill = ns.ProfSkill("fish") or 0
  local pm, px, py = PlayerPos()
  local want = {}
  for _, it in ipairs(sel.fish) do want[it.id] = it end
  local zones = {}
  -- 20.3j (S Test 20.3g Punkt 13): eine Zone, die du selbst waehlst, gilt auch, wenn der Angel Skill noch nicht reicht
  -- (mit Hinweis). Ohne passende Zone sagt die Route warum (ns.profWhy) statt nur "keine Farmroute"
  local low, minNeed = nil, nil
  ns.profWhy = nil
  EnsureFishZones()
  for map, base in pairs(FISH_ZONE) do
    local picked = next(opt.zones) and opt.zones[map]
    local fits = false
    for _, it in pairs(want) do
      if FishFits(it, map, base) then fits = true end
      if db.prof.fishZone[map] and db.prof.fishZone[map][it.id] then fits = true end
    end
    if fits and (not minNeed or FishNeed(base) < minNeed) then minNeed = FishNeed(base) end
    if (skill >= FishNeed(base) or picked) and (not next(opt.zones) or opt.zones[map]) then
      if fits then
        zones[map] = base
        if skill < FishNeed(base) then low = { map = map, need = FishNeed(base) } end
      end
    end
  end
  if not next(zones) then
    ns.profWhy = minNeed and (TR"Angel Skill %d, die gewählten Fische gibt es erst ab Skill %d. Wähle die Zone selbst, dann geht es trotzdem."):format(skill, minNeed)
      or TR"Für die gewählten Fische ist keine Zone bekannt."
  elseif low then
    ns.Print((TR"Hinweis: in %s braucht es Angel Skill %d, du hast %d. Du fängst dort vielleicht noch wenig."):format(ns.ZoneName and ns.ZoneName(low.map) or "?", low.need, skill))
  end
  local best, bd
  local function Try(map, x, y, learned, hint)
    local d = (pm and ns.WorldDist and ns.WorldDist({ pm, px, py }, { map, x, y })) or 1e6
    if strict and not learned and not hint and ns.Karte and ns.Karte.ReachPoint then
      local okR, rx = pcall(ns.Karte.ReachPoint, map, x, y)
      if okR and rx then return end
    end
    if learned then d = d * 0.6 end
    -- ohne bekannte Stelle und ohne Wasser der Karte nur, wenn sonst nichts in der Naehe ist
    if hint then d = d * 3 + 2000 end
    local st = DangerAt(map, x, y)
    if (st == "elite" and opt.avoidElite) or (st == "danger" and opt.avoidDanger) then return end
    if not bd or d < bd then best, bd = { map = map, x = x, y = y, learned = learned, hint = hint, st = st }, d end
  end
  for map in pairs(zones) do
    local any = false
    for _, s in pairs(db.prof.fish[map] or {}) do Try(map, s.x, s.y, true); any = true end
    if not any then
      -- Wasser der Karte: Ufer an grossen Wasserflaechen (mindestens 8 Wasser Felder rundherum)
      local shore = ShoreSpots(map)
      local big = {}
      for _, sp in ipairs(shore) do if sp.wn >= 8 then big[#big + 1] = sp end end
      if #big == 0 then big = shore end
      -- nicht jedes Ufer Feld pruefen: jedes n-te reicht (sonst viele Abstaende)
      local step = math.max(1, math.floor(#big / 60))
      for i = 1, #big, step do
        local sp = big[i]
        -- etwas naeher am Questgebiet als am Rand: Ufer nahe beim Spieler gewinnt (Try nimmt den kuerzesten Weg)
        Try(map, sp.x, sp.y, false, false)
        any = true
      end
    end
    if not any then
      local fp = false
      for _, f in ipairs(ns.KnownFlightMasters and ns.KnownFlightMasters() or {}) do
        if f.map == map then Try(map, f.x, f.y, false, true); fp = true end
      end
      if not fp then Try(map, 0.5, 0.5, false, true) end
    end
  end
  if not best and strict then return FishSpot(sel, opt, true) end
  return best
end

-- gewaehlte Sachen nach Art
local function Selected()
  local sel = { node = {}, mob = {}, fish = {}, all = {} }
  for id in pairs(ns.ProfSel().items) do
    local it = BYID[id]
    if it then
      local k = PROF[it.prof].kind
      table.insert(sel[k], it)
      table.insert(sel.all, it)
    end
  end
  return sel
end
B.Selected = Selected

-- Plan rechnen. opt: { mode = "count"/"time", amount, minutes, avoidElite, avoidDanger, fishMode = "open"/"school" }
-- Ergebnis: { steps, min, items, zones = { map }, missing = { Text }, title, loops }
function ns.ProfPlan(opt, cb)
  opt = opt or {}
  opt.zones = opt.zones or ns.ProfSel().zones
  local sel = Selected()
  if #sel.all == 0 then if cb then cb({ steps = {}, missing = { TR"Noch nichts angehakt." } }) end return end
  local function Calc(idx)
    local res = { steps = {}, missing = {}, zones = {}, items = 0, min = 0 }
    local pm, px, py = PlayerPos()
    local pc, pwx, pwy
    if pm then pc, pwx, pwy = W(pm, px, py) end
    local speed = (ns.PlanSpeed and ns.PlanSpeed()) or ns.speed or 7
    -- Endlos: eine Runde, die immer wieder von vorne laeuft (bewertet wie eine Stunde farmen)
    local endless = opt.mode == "loop"
    local target = (opt.mode == "count") and (opt.amount or 20) or (endless and 3600 or ((opt.minutes or 30) * 60))
    -- Kandidaten Zonen
    local zones = {}
    if next(opt.zones) then
      for map in pairs(opt.zones) do zones[map] = true end
    else
      if #sel.node > 0 then for map in pairs(NodeZones()) do zones[map] = true end end
      if #sel.mob > 0 and idx then
        for _, it in ipairs(sel.mob) do
          for npc in pairs(MobsFor(it, idx)) do for map in pairs(MobSpawns(npc)) do zones[map] = true end end
          Tick()
        end
      end
      if #sel.fish > 0 and opt.fishMode == "school" then for map in pairs(FISH_ZONE) do zones[map] = true end end
      -- nicht im Gebiet der anderen Fraktion (Wachen, weite Reise)
      if ns.EnemyZone then for map in pairs(zones) do if ns.EnemyZone(map) then zones[map] = nil end end end
    end
    -- eine Zone bewerten: Stueck pro Stunde, mit Anreise
    local Lme = L0()
    -- 19.24: Startpunkt der Anreise (deine Stelle, dann das Ende der letzten Runde) fuer den Weg ueber das Netz
    local fromPt = pm and { map = pm, x = px, y = py, cont = pc, wx = pwx, wy = pwy } or nil
    local function Eval(map, sub, fromX, fromY, fromC, later)
      local pts, value, found = ZonePoints(map, sub, opt, idx)
      if #pts == 0 or value <= 0 then return nil, found end
      -- Zone viel hoeher als du (Mobs auf dem Weg, Wachen): weit drueber gar nicht, etwas drueber nur wenn nichts anderes geht
      local zl = ns.zones and ns.zones[map]
      local zlPen = 1
      if opt.avoidDanger and zl and zl.min then
        if zl.min > Lme + 8 then return nil, found end
        if zl.min > Lme + 3 then zlPen = 0.4 end
      end
      pts = B.Trim(pts)
      -- was die Runde nach dem Kuerzen wirklich enthaelt (found sagt nur: gibt es in der Zone)
      local inRound = {}
      for _, p in ipairs(pts) do for id in pairs(p.names or {}) do inRound[id] = true end end
      local v = 0
      for _, p in ipairs(pts) do v = v + (p.per or 0) end
      local t = Tour(pts, fromX, fromY)
      local loopT = TourLen(t) / speed
      for _, p in ipairs(t) do loopT = loopT + (p.dwell or ((p.per or 0) / (PER_NODE.herb) * GATHER_SEC + 10)) end
      loopT = math.max(60, loopT)
      local perHour = v / loopT * 3600
      if loopT < 300 then perHour = perHour * loopT / 300 end -- Respawn: zu kurze Runde findet weniger
      local travel = 0
      local c1 = t[1] and t[1].cont
      if fromX and fromC and c1 == fromC then
        local wy = fromPt and fromPt.wx == fromX and fromPt.wy == fromY and ns.WalkYards and ns.WalkYards(fromPt, t[1])
        travel = (wy or math.sqrt((t[1].wx - fromX) ^ 2 + (t[1].wy - fromY) ^ 2) * 1.2) / speed
      elseif fromX then
        -- anderer Kontinent: Schiff oder Zeppelin hin und wieder zurueck
        travel = 1800
      end
      -- kurze Sitzung: fuer den Rest (zweite Zone) nicht auf einen anderen Kontinent
      if later and travel >= 1800 and opt.mode ~= "count" and target <= 7200 then return nil, found end
      local score
      if opt.mode == "count" then
        local work = target / math.max(1, perHour) * 3600
        score = perHour * work / (work + travel)
      else
        -- Zeit Modus: die Anreise geht von der Zeit ab (Stueck in der ganzen Zeit)
        score = perHour * math.max(target * 0.25, target - travel) / target
      end
      score = score * zlPen
      -- Zonen mit allen gewaehlten Sachen vorziehen (gemischte Runde)
      local want, cov = 0, 0
      for _, it in ipairs(sub.all) do want = want + 1; if inRound[it.id] then cov = cov + 1 end end
      if want > 0 then score = score * (0.2 + 0.8 * cov / want) end
      return { map = map, pts = t, loopT = loopT, perHour = perHour, travel = travel, score = score, found = inRound, cov = cov }, found
    end
    -- Abschnitte: erst die beste Zone, fehlt dort etwas, eine zweite (und dritte) Zone nur dafuer
    local segs = {}
    local foundAll = {}
    local rest = {}
    for _, it in ipairs(sel.all) do
      if PROF[it.prof].kind ~= "fish" or opt.fishMode == "school" then rest[it.id] = it end
    end
    local fx, fy, fc = pwx, pwy, pc
    for _ = 1, 3 do
      if not next(rest) then break end
      local sub = { node = {}, mob = {}, fish = {}, all = {} }
      for _, it in pairs(rest) do local k = PROF[it.prof].kind; table.insert(sub[k], it); table.insert(sub.all, it) end
      local bestSeg
      local all1 = {}
      for map in pairs(zones) do
        Tick()
        if not (#segs == 0 and opt.skip and opt.skip[map]) then
          local sg, found = Eval(map, sub, fx, fy, fc, #segs > 0)
          for id in pairs(found or {}) do foundAll[id] = true end
          if sg and (not bestSeg or sg.score > bestSeg.score) then bestSeg = sg end
          if sg and #segs == 0 then all1[#all1 + 1] = sg end
        end
      end
      -- andere gute Zonen fuer die erste Runde (Knopf "Andere Zone")
      if #segs == 0 then
        table.sort(all1, function(a, b) return a.score > b.score end)
        res.alts = {}
        for i2, sg in ipairs(all1) do if i2 <= 6 then res.alts[i2] = { map = sg.map, perHour = sg.perHour, score = sg.score } end end
      end
      if not bestSeg then break end
      -- weitere Zone nur fuer den Rest: lohnt sie sich kaum (weniger als ein Drittel der ersten), lieber weglassen
      if #segs > 0 and bestSeg.score < segs[1].score * 0.33 then
        for id, it in pairs(rest) do
          if bestSeg.found[id] then
            table.insert(res.missing, (TR"%s liegt in einer anderen Zone und lohnt sich in dieser Runde kaum, die Route lässt es weg."):format(ns.ProfItemName(it)))
            rest[id] = nil; foundAll[id] = nil
          end
        end
        break
      end
      bestSeg.items = {}
      for id in pairs(bestSeg.found) do if rest[id] then bestSeg.items[id] = true; rest[id] = nil end end
      if not next(bestSeg.items) then break end
      table.insert(segs, bestSeg)
      local last = bestSeg.pts[#bestSeg.pts]
      fx, fy, fc = last.wx, last.wy, last.cont
      fromPt = last
    end
    for id, it in pairs(rest) do
      if not foundAll[id] then
        table.insert(res.missing, (TR"%s gibt es in %s nicht."):format(ns.ProfItemName(it), next(opt.zones) and TR"deinen Gebieten" or TR"den bekannten Gebieten für dich"))
      else
        table.insert(res.missing, (TR"%s passt in keine Runde, die Route lässt es weg."):format(ns.ProfItemName(it)))
      end
    end
    local L = L0()
    local steps = {}
    local tsum = 0
    local function Push(p, act)
      table.insert(steps, { map = p.map, x = p.x, y = p.y, lvl = L, t = tsum, acts = { act } })
    end
    local function Names(set)
      local out = {}
      for id in pairs(set or {}) do table.insert(out, ns.ProfItemName(id)) end
      table.sort(out)
      return table.concat(out, ", ")
    end
    -- Anteil Angeln (Open World) an der Zeit
    local fishOpen = #sel.fish > 0 and opt.fishMode ~= "school"
    local loopShare = (fishOpen and #segs > 0) and 0.5 or 1
    -- Kreislauf: eine Zone ohne offenes Angeln wird eine Runde, die sich wiederholt (Na 01:15)
    local closed = endless or (#segs == 1 and not fishOpen)
    -- Zeit (oder Menge) auf die Abschnitte nach Anzahl Sachen verteilen
    local nItems = 0
    for _, sg in ipairs(segs) do for _ in pairs(sg.items) do nItems = nItems + 1 end end
    res.loops = 0
    local travelSum = 0
    for si, sg in ipairs(segs) do
      local k = 0
      for _ in pairs(sg.items) do k = k + 1 end
      local share = loopShare * k / math.max(1, nItems)
      local work
      -- Zeit Modus: Anreise zaehlt zur Zeit (eine Stunde ist eine Stunde mit Hin und Weg)
      if opt.mode == "count" then work = target * share / math.max(1, sg.perHour) * 3600 else work = math.max(300, target * share - sg.travel) end
      local loops = closed and 1 or math.max(1, math.min(12, math.ceil(work / sg.loopT)))
      res.loops = res.loops + loops
      for _ = 1, loops do
        for _, p in ipairs(sg.pts) do
          tsum = tsum + (p.dwell or GATHER_SEC * 2)
          local warnTxt
          if p.st == "elite" then warnTxt = TR"Elite in der Nähe" elseif p.st == "danger" then warnTxt = TR"starke Mobs" end
          local names = {}
          for id in pairs(p.names or {}) do if sg.items[id] then names[id] = true end end
          if not next(names) then names = p.names end
          if p.kind == "mob" then
            local mobNames = {}
            for i, m in ipairs(p.mobs or {}) do if i > 3 then break end table.insert(mobNames, m.name) end
            Push(p, { k = "P", mob = true, what = Names(names), mobs = table.concat(mobNames, ", "), lo = p.lo, hi = p.hi, dwell = p.dwell, r = 90, warn = warnTxt })
          elseif p.kind == "school" then
            Push(p, { k = "P", school = true, what = Names(names), dwell = p.dwell, r = 30, warn = warnTxt })
          else
            Push(p, { k = "P", gather = true, what = Names(names), r = 40, warn = warnTxt })
          end
        end
      end
      table.insert(res.zones, sg.map)
      res.items = res.items + math.floor(sg.perHour * (work / 3600) + 0.5)
      res.min = res.min + (sg.travel + work) / 60
      travelSum = travelSum + sg.travel
    end
    if fishOpen then
      local spot = FishSpot(sel, opt)
      if spot then
        local secs = (opt.mode == "count") and (target * (#segs > 0 and 0.5 or 1) / 120 * 3600) or (target * (#segs > 0 and 0.5 or 1))
        local names = {}
        for _, it in ipairs(sel.fish) do names[it.id] = true end
        tsum = tsum + secs
        Push(spot, { k = "P", fish = true, what = Names(names), dwell = secs, r = 40, hint = spot.hint, warn = spot.st == "danger" and TR"starke Mobs" or (spot.st == "elite" and TR"Elite in der Nähe" or nil) })
        table.insert(res.zones, spot.map)
        res.items = res.items + math.floor(secs / 3600 * 120 + 0.5)
        res.min = res.min + secs / 60
        if spot.hint then table.insert(res.missing, (TR"In %s kennt Keine Zeit Leveling Guide noch keine Angelstelle: dort eine Stelle am Wasser suchen."):format(ns.ZoneName and ns.ZoneName(spot.map) or "?")) end
      else
        table.insert(res.missing, TR"Für deinen Angel Skill passt keine Zone in deiner Auswahl.")
      end
    elseif #sel.fish > 0 and opt.fishMode == "school" and #segs == 0 then
      table.insert(res.missing, ns.HasGatherMate() and TR"Für deine Fische sind noch keine Schwärme bekannt." or TR"Schwärme kennt Keine Zeit Leveling Guide nur mit GatherMate2.")
    end
    res.steps = steps
    res.endless = endless or nil
    res.closed = closed or nil
    if endless and #segs > 1 then
      -- endlos: nur die erste Zone im Kreis (eine zweite Zone waere ein Hin und Her)
      local keepMap = segs[1].map
      local kept = {}
      for _, st in ipairs(steps) do if st.map == keepMap or (st.acts[1] and st.acts[1].fish) then kept[#kept + 1] = st end end
      res.steps = kept
      res.zones = { keepMap }
    end
    local first = sel.all[1]
    res.title = (TR"Farmen: %s%s"):format(ns.ProfItemName(first), #sel.all > 1 and (TR" und " .. (#sel.all - 1) .. TR" mehr") or "")
    res.opt = opt
    res.sel = sel
    return res
  end
  if #sel.mob > 0 then
    ns.ProfMobIndex(function(ix) Job(function() return Calc(ix) end, function(r) if cb then cb(r or { steps = {}, missing = { TR"Fehler beim Rechnen." } }) end end) end)
  else
    Job(function() return Calc(nil) end, function(r) if cb then cb(r or { steps = {}, missing = { TR"Fehler beim Rechnen." } }) end end)
  end
end

------------------------------------------------------------
-- Farmroute laufen lassen
------------------------------------------------------------
local function Count(id) return ns.Api.GetItemCount and (Plain(ns.Api.GetItemCount(id)) or 0) or 0 end
local function SessCount(s)
  local n = 0
  for id, c0 in pairs(s.start or {}) do n = n + math.max(0, Count(id) - c0) end
  return n
end
local function SessDone(s)
  if not s then return true end
  if s.mode == "loop" then return false end
  if s.mode == "count" then return SessCount(s) >= (s.amount or 0) end
  return Now() - (s.t0 or 0) >= (s.secs or 0)
end

function ns.ProfStart(res)
  if not (res and res.steps and #res.steps > 0) then ns.Print(TR"Keine Farmroute gefunden." .. (ns.profWhy and (" " .. ns.profWhy) or "")); return end
  local db = ns.db
  local s = { t0 = Now(), mode = res.opt.mode, amount = res.opt.amount, secs = (res.opt.minutes or 30) * 60, start = {}, title = res.title }
  for _, it in ipairs(res.sel.all) do s.start[it.id] = Count(it.id) end
  -- Gold Mobs oder Ruf Mobs liefen noch: damit beendet
  ns.farmSess, ns.repFarm = nil, nil
  db.profSess = s
  -- 20.3y: Einstellungen merken, damit "Neu rechnen" die Farm Route neu rechnen kann
  if res.opt then local c = {}; for k, v in pairs(res.opt) do c[k] = v end; db.profLastOpt = c end
  if ns.OptLoad then ns.OptLoad(res.steps, { title = res.title, target = L0(), prof = true, loop = (res.endless or res.closed) or nil }) end
  db.opt.prof = true
  db.opt.loop = (res.endless or res.closed) or nil
  ns.profPreview = nil
  if ns.FarmActive and ns.FarmActive() and ns.FarmStop then ns.farmSess = nil end
  if ns.Draw then ns.Draw() end
end

function ns.ProfSession()
  local db = ns.db
  local s = db and db.profSess
  if not s then return nil end
  if not (db.opt and db.opt.prof) then db.profSess = nil; return nil end
  return s
end

-- 1.3zzg (P133 Teil b, K 04:18): gemessene Stueck pro Stunde je Sache und Gebiet, nur waehrend einer Berufe Route
-- (ns.curAct "beruf", also nicht AFK, nicht Pause, nicht in Instanz). db.prof.meas[map][item] = { t = Sekunden, n = Stueck }
ns.PROF_MEAS = { TICK_S = 5, MIN_S = 600, MAX_DT_S = 30, IDLE_S = 30 }
local meas = { at = nil, last = {}, said = {} }
function ns.ProfMeasTick()
  local db = DB()
  local s = db and ns.ProfSession()
  if not (s and ns.curAct == "beruf") then meas.at = nil; meas.last = {}; return end
  local map = ns.CurZone and ns.CurZone()
  -- 1.3zzl: Spielzeit statt Uhrzeit, Luecken ueber MAX_DT_S zaehlen nicht
  local now = GetTime()
  local dt = meas.at and (now - meas.at) or 0
  meas.at = now
  -- 1.3zzj (Pr 05:34: Stillstand zaehlte mit): ab IDLE_S ohne Ortswechsel zaehlt die Zeit nicht
  local okDt = map and dt > 0 and dt <= ns.PROF_MEAS.MAX_DT_S and (ns.stillFor or 0) < ns.PROF_MEAS.IDLE_S
  -- 1.3zzn (Pr 07:03: Stehen zaehlte noch mit): einmal je Steh Pause ins Log, warum nicht gezaehlt wird
  if map and dt > 0 and not okDt then
    if not meas.paused and ns.TestLog then ns.TestLog("BERUFE", ("Messung pausiert: still %d s, Luecke %d s"):format(math.floor(ns.stillFor or 0), math.floor(dt))) end
    meas.paused = true
  elseif okDt then meas.paused = nil end
  db.prof.meas = db.prof.meas or {}
  local zm = map and (db.prof.meas[map] or {})
  if map then db.prof.meas[map] = zm end
  for id in pairs(s.start or {}) do
    local c = Count(id)
    local l = meas.last[id]
    meas.last[id] = c
    if okDt and l then
      local e = zm[id] or { t = 0, n = 0 }
      zm[id] = e
      e.t = e.t + dt
      if c > l then e.n = e.n + (c - l) end
      local key = id .. ":" .. map
      if e.t >= ns.PROF_MEAS.MIN_S and not meas.said[key] and ns.TestLog then
        meas.said[key] = true
        ns.TestLog("BERUFE", ("gemessen %d in %d: %d Stueck in %d s, %.1f pro Std"):format(id, map, e.n, e.t, e.n / e.t * 3600))
      end
    end
  end
end
-- Stueck pro Stunde: eigene Messung (ab MIN_S), sonst geteilt (Art g). Gibt Wert, Quelle ("eigen", "geteilt"), Sekunden oder Absender
function ns.ProfMeasured(id, map)
  local db = DB()
  local e = db and db.prof.meas and db.prof.meas[map] and db.prof.meas[map][id]
  if e and e.t >= ns.PROF_MEAS.MIN_S then return e.n / e.t * 3600, "eigen", e.t end
  local G = ns.DATA_SHARE and ns.DATA_SHARE.G
  if G and ns.SharedValue and id and map then
    local v, n = ns.SharedValue("g", id * G.KEY_F + map)
    if v then return v / G.SCALE, "geteilt", n end
  end
end
-- alle eigenen Messungen zum Teilen: { [schluessel] = Stueck pro Std mal SCALE }
function ns.ProfMeasAll()
  local db = DB()
  local G = ns.DATA_SHARE and ns.DATA_SHARE.G
  local out = {}
  if not (db and db.prof.meas and G) then return out end
  for map, zm in pairs(db.prof.meas) do
    for id, e in pairs(zm) do
      if e.t >= ns.PROF_MEAS.MIN_S and map < G.KEY_F then out[id * G.KEY_F + map] = math.floor(e.n / e.t * 3600 * G.SCALE + 0.5) end
    end
  end
  return out
end

-- 1.3zj (Pr 09:55 PROF_HALT_NICHT_FERTIG, K 10:44 Punkt 1): Halt wurde nie fertig. Jetzt: Act gehoert zum jetzigen Schritt
-- (gleiche Tabelle oder gleicher Halt: k P und gleiches what), Abstand auch ohne Weltkoordinaten (gleiche Karte direkt), und
-- je Act einmal ein Log mit dem Grund, wenn er nicht fertig wird
-- 1.5a (M68, Pr VOR 20:10: 6427 Zeilen in 40 Min): der Grund traegt den Abstand ("noch n yd") und war damit fast jedes Mal
-- neu. Jetzt: neue Zeile, wenn sich der Grund ohne Zahl aendert, sonst nur bei mehr als 50 yd Unterschied und hoechstens
-- alle 10 s (ns.PROF_WHY_LOG)
ns.PROF_WHY_LOG = { YD = 50, S = 10 }
local profWhy = setmetatable({}, { __mode = "k" })
local function ProfWhy(a, why)
  if not ns.TestLog then return end
  why = tostring(why)
  local kind = why:gsub("%d+", "#")
  local d = tonumber(why:match("(%d+) yd"))
  local now = GetTime and GetTime() or 0
  local o = profWhy[a]
  if o and o.kind == kind then
    if not (d and o.d and math.abs(d - o.d) > ns.PROF_WHY_LOG.YD and now - o.t >= ns.PROF_WHY_LOG.S) then return end
  end
  profWhy[a] = { kind = kind, d = d, t = now }
  ns.TestLog("BERUFE", "Halt noch nicht fertig: " .. why)
end
function ns.ProfActDone(a)
  local s = ns.ProfSession()
  if not s then return true end
  if SessDone(s) then return true end
  local o = ns.db and ns.db.opt
  local st = o and o.steps and o.steps[o.idx or 1]
  local cur = false
  -- 1.3zk: nur die gleiche Tabelle. Der Vergleich ueber what aus 1.3zj liess Halte mit gleichem Kraut weiter hinten als
  -- fertig zaehlen (Abstand wird zum jetzigen Schritt gemessen), darum sprang die Route 1 auf 3, 5 auf 8 usw
  for _, b in ipairs(st and st.acts or {}) do if b == a then cur = true end end
  if not cur then return false end
  if a.skip then return true end   -- 1.3zzb (P132): Halt uebersprungen (ns.PROF_SKIP)
  local map, x, y = PlayerPos()
  if not map and C_Map and C_Map.GetBestMapForUnit then
    map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    if pos then x, y = pos:GetXY() else map = nil end
  end
  local d = map and ns.WorldDist and ns.WorldDist({ map, x, y }, { st.map, st.x, st.y })
  if not d and map and map == st.map and x and st.x and ns.ZoneYards then
    local w, h = ns.ZoneYards(map)
    if w and h then d = math.sqrt(((x - st.x) * w) ^ 2 + ((y - st.y) * h) ^ 2) end
  end
  if not d then ProfWhy(a, ("kein Abstand (Karte %s, Halt %s)"):format(tostring(map), tostring(st.map))); return false end
  if a.dwell then
    if a.arrive and a.arrive > GetTime() then a.arrive = nil end
    if not a.arrive then
      if d < (a.r or 80) then a.arrive = GetTime() else ProfWhy(a, ("noch %d yd"):format(math.floor(d))) end
      return false
    end
    return GetTime() - a.arrive >= a.dwell
  end
  if d < (a.r or 40) then return true end
  ProfWhy(a, ("noch %d yd"):format(math.floor(d)))
  return false
end

-- 1.3zzb (P132, S 03:37 "stur ein Punkt nach dem anderen, oder kann ein Punkt uebersprungen werden?"): bisher war ein
-- Sammel Halt erst fertig, wenn du bis auf a.r (40 yd) dran warst, sonst schickte der Pfeil dich zurueck. Jetzt alle
-- CHECK_S Sekunden: liegt einer der naechsten LOOK Halte um mehr als GAIN_YD naeher als der jetzige (Halt verpasst oder
-- schon am uebernaechsten), geht es dort weiter. Die uebersprungenen Halte zaehlen als erledigt, in der naechsten Runde
-- sind sie wieder dabei. Nicht bei Halten mit Wartezeit (Mobs, Angeln). Log FARM
ns.PROF_SKIP = { CHECK_S = 3, LOOK = 3, GAIN_YD = 30,
  -- 1.5.00027 (A195 C1, S Ja 22.11. 13:16, Hyjal 19 Min ohne Erz): kommst du STALL_S lang nicht um STALL_YD naeher an den
  -- jetzigen Halt (bester Abstand zaehlt) oder ist der Weg dorthin mehr als WEG_F mal die Luftlinie: Halt ueberspringen und die
  -- Stelle BLOCK_S sperren (in der naechsten Runde gleich ueberspringen). Nicht im Kampf, Flug, Pause
  STALL_S = 45, STALL_YD = 30, WEG_F = 3, WEG_MIN_YD = 150, BLOCK_S = 1800 }
ns.profBlock = ns.profBlock or {}
local function BlockKey(st) return st and st.map and st.x and ("%d:%d:%d"):format(st.map, math.floor(st.x * 1000 + 0.5), math.floor(st.y * 1000 + 0.5)) end
do
  local function Dist(map, x, y, st)
    if not (map and st and st.map and st.x) then return nil end
    return ns.WorldDist and ns.WorldDist({ map, x, y }, { st.map, st.x, st.y })
  end
  local function Plain(st)
    for _, a in ipairs(st and st.acts or {}) do if a.k ~= "P" or a.dwell or a.fish or a.mob or a.school then return false end end
    return st and st.acts and #st.acts > 0
  end
  local function SkipCheck()
    local o = ns.db and ns.db.opt
    if not (o and o.prof and o.steps and ns.ProfSession and ns.ProfSession()) then return end
    if ns.db.paused or (UnitOnTaxi and ns.Api.U(UnitOnTaxi, "player")) then return end
    local i = o.idx or 1
    local st = o.steps[i]
    if not Plain(st) then return end
    local map, x, y = PlayerPos()
    local dCur = Dist(map, x, y, st)
    if not dCur then return end
    -- C1: Halt nicht erreichbar
    local now = GetTime and GetTime() or 0
    local PS, key = ns.PROF_SKIP, BlockKey(st)
    local function Skip(why)
      for _, a in ipairs(st.acts or {}) do a.skip = true end
      if key then ns.profBlock[key] = now + PS.BLOCK_S end
      ns.profStallW = nil
      if ns.TestLog then ns.TestLog("BERUFE", ("Stelle uebersprungen (Halt %d, %d yd): %s"):format(i, math.floor(dCur), why)) end
    end
    if key and (ns.profBlock[key] or 0) > now then Skip("gesperrt, war vorher nicht erreichbar"); return end
    local w = ns.profStallW
    if not (w and w.i == i and w.st == st) then w = { i = i, st = st, best = dCur, t = now, weg = 0 }; ns.profStallW = w end
    if (InCombatLockdown and InCombatLockdown()) or (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then w.t = now
    elseif dCur < w.best - PS.STALL_YD then w.best, w.t = dCur, now
    elseif now - w.t >= PS.STALL_S then Skip(("%d s nicht naeher gekommen (bester Abstand %d yd)"):format(math.floor(now - w.t), math.floor(w.best))); return end
    if dCur > PS.WEG_MIN_YD and now - w.weg >= 15 and ns.GridDist and map == st.map then
      w.weg = now
      local g = ns.GridDist(map, x, y, st.x, st.y)
      if g and g > PS.WEG_F * dCur then Skip(("Weg %d yd, Luftlinie %d yd (Berg oder Schlucht)"):format(math.floor(g), math.floor(dCur))); return end
    end
    local best, bd
    for j = i + 1, math.min(#o.steps, i + ns.PROF_SKIP.LOOK) do
      if not Plain(o.steps[j]) then break end
      local dj = Dist(map, x, y, o.steps[j])
      if dj and (not bd or dj < bd) then best, bd = j, dj end
    end
    if not (best and bd + ns.PROF_SKIP.GAIN_YD < dCur) then return end
    for k = i, best - 1 do for _, a in ipairs(o.steps[k].acts or {}) do a.skip = true end end
    if ns.TestLog then ns.TestLog("FARM", ("weiter bei Halt %d, uebersprungen %d bis %d, Grund: naeher (%d yd statt %d yd)"):format(best, i, best - 1, math.floor(bd), math.floor(dCur))) end
  end
  if ns.Ticker then ns.Ticker(ns.PROF_SKIP.CHECK_S, function() pcall(SkipCheck) end) end
end

function ns.ProfActText(a, plainName)
  local col = "|cff66ff99"
  local t
  if a.fish then
    t = (TR"%sAngeln:|r %s%s"):format(col, a.what or TR"Fische", a.hint and TR" |cff9d9d9d(such dir hier eine Stelle am Wasser)|r" or "")
  elseif a.school then
    t = (TR"%sSchwarm abfischen:|r %s"):format(col, a.what or TR"Fische")
  elseif a.mob then
    t = (TR"%sFarmen:|r %s bei %s%s"):format(col, a.what or "?", a.mobs or TR"Mobs", a.lo and (TR" (Lvl %d bis %d)"):format(a.lo, a.hi or a.lo) or "")
  else
    t = (TR"%sSammeln:|r %s"):format(col, a.what or "?")
  end
  if a.warn then t = t .. " |cffff5050(" .. a.warn .. ")|r" end
  if plainName then t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
  return t
end

-- Zeile im Mini Fenster
function ns.ProfHudLine()
  local s = ns.ProfSession()
  if not s then return nil end
  local got = SessCount(s)
  local min = math.floor((Now() - (s.t0 or 0)) / 60)
  local rd = (s.round and s.round > 1) and (TR", Runde %d"):format(s.round) or ""
  if s.mode == "count" then return (TR"Farmen: %d von %d Stück, %d Min"):format(got, s.amount or 0, min) .. rd end
  if s.mode == "loop" then return (TR"Farmen: %d Stück in %d Min, Runde %d (endlos)"):format(got, min, s.round or 1) end
  return (TR"Farmen: %d Stück, %d von %d Min"):format(got, min, math.floor((s.secs or 0) / 60)) .. rd
end

-- Endlos Runde: am Ende wieder von vorne (true), solange die Sitzung laeuft
function ns.ProfLoopAgain(opt)
  local s = ns.ProfSession()
  if not (s and not SessDone(s) and opt and opt.prof and opt.loop and #(opt.steps or {}) > 0) then return false end
  for _, st in ipairs(opt.steps) do for _, a in ipairs(st.acts or {}) do a.arrive = nil; a.skip = nil end end
  opt.idx = 1
  s.round = (s.round or 1) + 1
  ns.Print((TR"Runde %d: wieder von vorne, die Stellen sind inzwischen nachgewachsen."):format(s.round))
  return true
end

-- Route zu Ende: kurze Bilanz, dann zurueck zum Leveln
function ns.ProfFinish()
  local db = ns.db
  local s = db and db.profSess
  if s then
    ns.Print((TR"Farmroute fertig: %d Stück in %d Min."):format(SessCount(s), math.floor((Now() - (s.t0 or 0)) / 60 + 0.5)))
  end
  if db then db.profSess = nil end
end

-- Pfeil zum besten Gebiet einer Sache
function ns.ProfArrowBest(id)
  local list = ns.ProfAreasCached(id) or ns.ProfAreas(id)
  local a = list and list[1]
  if not a then ns.Print(TR"Noch kein Gebiet bekannt."); return end
  local it = BYID[id]
  local x, y = 0.5, 0.5
  if it and it.nodes then
    local cells = ZoneCells(a.map)
    local bn
    for node in pairs(NodesOf(it)) do for _, c in ipairs(cells[node] or {}) do if not bn or c[3] > bn then bn, x, y = c[3], c[1], c[2] end end end
  end
  local nm = ns.ProfItemName(it or id) .. ": " .. (ns.ZoneName and ns.ZoneName(a.map) or "?")
  if ns.ZielNavi then ns.ZielNavi(a.map, x, y, nm, "prof")
  else ns.serviceTarget = { map = a.map, x = x, y = y, name = nm, kind = "prof" }; if ns.Draw then ns.Draw() end end
  ns.Print(TR"Pfeil zeigt zum besten Gebiet: " .. (ns.ZoneName and ns.ZoneName(a.map) or "?"))
end

------------------------------------------------------------
-- Gold Berufe: grobe Schaetzung Gold pro Stunde pro Farmstelle
------------------------------------------------------------
-- 1.3zm (K 14:27 Punkt 2): so lange zeigt die Berufe Seite "wird gerechnet", danach "keine Preise"
ns.PROF_GOLD_WAIT_S = 20
-- 1.3zza (P129): Angeln, Faenge pro Stunde fuer die Gold Schaetzung (Wurf und Einholen ca 20 s), mal Anteil des Fischs im Gebiet
ns.PROF_FISH_CATCH_H = 180
-- 1.4x (P172, S notizen berufe soll 1: "Optimale Route ... was am meisten Gold bringt, 5 Vorschlaege"): je Zone die
-- Sachen der gewaehlten Berufe (mit genug Skill) aus der Gold Rechnung (ns.profGold, passt sich mit Messungen an).
-- Die beste Sache voll, weitere mit PROF_BEST.MIX (sie liegen auf derselben Runde, kosten aber Zeit). Ergebnis die
-- besten PROF_BEST.N Zonen { map, gph, items = { {id, g, prof} }, ah = mehr Wert ueber AH }
ns.PROF_BEST = { N = 5, MIX = 0.6, ITEMS = 5 }
function ns.ProfBestRoutes(keys)
  local list = ns.profGold
  if not list then return nil end
  local byZone = {}
  for _, e in ipairs(list) do
    if keys[e.prof] and e.can then
      for map, g in pairs(e.zones or {}) do
        if type(g) == "number" and g > 0 then
          byZone[map] = byZone[map] or {}
          table.insert(byZone[map], { id = e.id, g = g, prof = e.prof })
        end
      end
    end
  end
  local out = {}
  for map, items in pairs(byZone) do
    table.sort(items, function(a, b) return a.g > b.g end)
    local tot, ah, use = 0, 0, {}
    for i, it in ipairs(items) do
      if i > ns.PROF_BEST.ITEMS then break end
      local f = (i == 1) and 1 or ns.PROF_BEST.MIX
      tot = tot + it.g * f
      local _, src = ns.ItemValue(it.id)
      if type(src) == "string" and src:find("^AH") then ah = ah + it.g * f end
      use[#use + 1] = it
    end
    out[#out + 1] = { map = map, gph = tot, items = use, ah = ah > tot / 2 }
  end
  table.sort(out, function(a, b) return a.gph > b.gph end)
  while #out > ns.PROF_BEST.N do table.remove(out) end
  return out
end

function ns.ProfGoldList(cb)
  local function Calc(idx)
    local out = {}
    local L = L0()
    local speed = (ns.PlanSpeed and ns.PlanSpeed()) or ns.speed or 7
    -- Lua 5.1: in einem pcall darf der Job nicht pausieren. Darum nur die kurzen Teile im pcall (ohne Pause),
    -- die Schleife ueber die Gebiete draussen (dort pausiert Tick).
    local function Safe(fn, ...)
      B.noYield = (B.noYield or 0) + 1
      local r = { pcall(fn, ...) }
      B.noYield = B.noYield - 1
      return (unpack or table.unpack)(r)
    end
    local function Prep(it)
      local price = ns.ItemValue and ns.ItemValue(it.id) or 0
      if price <= 0 then return end
      local can, miss, none = ns.ProfCan(it)
      local sel = { node = {}, mob = {}, fish = {}, all = { it } }
      local kind = PROF[it.prof].kind
      if kind == "fish" then return end
      table.insert(sel[kind], it)
      local zones = {}
      if kind == "node" then
        for map in pairs(NodeZones()) do zones[map] = true end
      elseif idx then
        for npc in pairs(MobsFor(it, idx)) do for map in pairs(MobSpawns(npc)) do zones[map] = true end end
      end
      if ns.EnemyZone then for map in pairs(zones) do if ns.EnemyZone(map) then zones[map] = nil end end end
      return { price = price, can = can, miss = miss, none = none, sel = sel, zones = zones }
    end
    local function Eval(it)
      local okP, pr = Safe(Prep, it)
      if not (okP and pr) then return end
      local price, can, miss, none, sel, zones = pr.price, pr.can, pr.miss, pr.none, pr.sel, pr.zones
      local best
      -- 1.3zv (P127, S 23:36: Gold/Std "unbekannt" fast ueberall): jedes Gebiet behalten, nicht nur das beste
      local perZone = {}
      for map in pairs(zones) do
        Tick()
        -- auch ohne Skill rechnen (Spalte Skill sagt dann "fehlt")
        local ok, pts, value = Safe(ZonePoints, map, sel, { avoidElite = true, avoidDanger = false, zones = {}, ignoreSkill = true }, idx)
        if ok and #pts > 0 then
          pts = B.Trim(pts)
          local v = 0
          for _, p in ipairs(pts) do v = v + (p.per or 0) end
          local t = Tour(pts)
          local loopT = TourLen(t) / speed
          for _, p in ipairs(t) do loopT = loopT + (p.dwell or ((p.per or 0) / (PER_NODE.herb) * GATHER_SEC + 10)) end
          loopT = math.max(60, loopT)
          local ph = v / loopT * 3600
          if loopT < 300 then ph = ph * loopT / 300 end
          local danger = false
          for _, p in ipairs(t) do if p.st then danger = true end end
          if ph > 0 then perZone[map] = ph * price end
          if not best or ph > best.ph then best = { map = map, ph = ph, danger = danger } end
        end
      end
      if best then
        table.insert(out, { id = it.id, prof = it.prof, map = best.map, perHour = best.ph, gph = best.ph * price, price = price,
          can = can, miss = miss, none = none, danger = best.danger, zones = perZone })
      end
    end
    -- 1.3zza (P129, S 03:10: Angeln und Kochen ohne Gold/Std; Pr 03:11: Mittleres Leder ueberall unbekannt): alle Sachen
    -- aller Sammel und Mob Berufe rechnen (auch Kochen Fleisch), nicht nur was zum Level passt. Die Liste nutzt nur die Berufe
    -- Seite (Gebiete), dort steht Skill oder Level ohnehin daneben. Angeln rechnet die Seite selbst aus der Fang Rate
    for _, key in ipairs({ "herb", "mine", "skin", "cloth", "cook" }) do
      for _, it in ipairs(ITEMS[key] or {}) do Eval(it) end
    end
    table.sort(out, function(a, b) if a.can ~= b.can then return a.can end return a.gph > b.gph end)
    return out
  end
  ns.itemInfoMissing = 0
  ns.ProfMobIndex(function(ix) Job(function() return Calc(ix) end, function(r)
    ns.profGold = r or {}; ns.profGoldAt = GetTime()
    if ns.TestLog then ns.TestLog("BERUFE", ("Gold/Std gerechnet: %d Eintraege, Preise fehlen %d"):format(#ns.profGold, ns.itemInfoMissing or 0)) end
    -- Preise fehlten (Items noch nicht im Spiel Cache, gleich nach dem Einloggen): bald nochmal rechnen, hoechstens 3 mal
    if (ns.itemInfoMissing or 0) > 0 and (B.goldRetry or 0) < 3 then
      B.goldRetry = (B.goldRetry or 0) + 1
      C_Timer.After(5, function() ns.profGold = nil; if ns.RefreshBig then pcall(ns.RefreshBig) end end)
    else
      B.goldRetry = 0
    end
    if cb then cb(ns.profGold) end
  end) end)
end

-- Route fuer eine Zeile von Gold Berufe: nur diese Sache, nur dieses Gebiet, 30 Minuten
function ns.ProfGoldRoute(row)
  if not row then return end
  local s = ns.ProfSel()
  local oldI, oldZ = s.items, s.zones
  s.items = { [row.id] = true }; s.zones = { [row.map] = true }
  local zones = s.zones
  -- die Auswahl wird beim Start des Plans gelesen: gleich wieder zuruecksetzen, deine Haken bleiben
  local ok = pcall(ns.ProfPlan, { mode = "time", minutes = 30, avoidElite = true, avoidDanger = false, zones = zones }, function(res)
    if res and res.steps and #res.steps > 0 then ns.ProfStart(res) else ns.Print(TR"Für diese Stelle gibt es gerade keine Route.") end
  end)
  s.items, s.zones = oldI, oldZ
  if not ok then ns.Print(TR"Für diese Stelle gibt es gerade keine Route.") end
end

-- 1.4zzw (P221 M60, S 23:19): Erz Kreis Route. Alle Erze bis zu deinem Bergbau Skill in einer Zone (Standard: wo du bist),
-- als Runde im Kreis (Modus loop der Farm Route: kurze Reihenfolge der Stellen, am Ende wieder von vorne, ProfLoopAgain).
-- Abbruch jederzeit mit ns.ErzKreisStop (gleich wie Farm Route beenden: zurueck zur Leveling Route).
-- Deine Haken bei Sachen und Gebieten bleiben, die Auswahl gilt nur fuer diese Rechnung.
-- Gibt die Liste der Erze zurueck (fuer Tests): { { id, skill, name } }
function ns.ErzKreisErze(skill)
  local out = {}
  for _, it in ipairs(ITEMS.mine or {}) do
    if (it.skill or 0) <= (skill or 0) then out[#out + 1] = { id = it.id, skill = it.skill or 0, name = ns.ProfItemName(it) } end
  end
  return out
end
function ns.ErzKreis(zone, skill, cb)
  local function Log(t) if ns.TestLog then ns.TestLog("ERZKREIS", t) end end
  zone = zone or (ns.CurZone and ns.CurZone()) or (ns.PlayerMap and ns.PlayerMap())
  skill = skill or ns.ProfSkill("mine")
  if not skill then
    Log("kein Bergbau gelernt")
    ns.Print(TR"Für die Erz Runde brauchst du Bergbau.")
    if cb then cb(nil, "kein Bergbau") end
    return
  end
  if not zone then Log("keine Zone"); if cb then cb(nil, "keine Zone") end return end
  local erze = ns.ErzKreisErze(skill)
  if #erze == 0 then
    Log(("Skill %d: kein Erz passt"):format(skill))
    ns.Print(TR"Für deinen Bergbau Skill passt noch kein Erz.")
    if cb then cb(nil, "kein Erz") end
    return
  end
  local names = {}
  for _, e in ipairs(erze) do names[#names + 1] = e.name .. " (" .. e.skill .. ")" end
  Log(("Start Zone %s (%s), Skill %d, Erze %d: %s"):format(tostring(zone), ns.ZoneName and ns.ZoneName(zone) or "?", skill, #erze, table.concat(names, ", ")))
  local s = ns.ProfSel()
  local oldI, oldZ = s.items, s.zones
  local items = {}
  for _, e in ipairs(erze) do items[e.id] = true end
  s.items = items; s.zones = { [zone] = true }
  local zones = s.zones
  local ok, err = pcall(ns.ProfPlan, { mode = "loop", avoidElite = true, avoidDanger = false, zones = zones, skillFor = { mine = skill } }, function(res)
    local n = res and res.steps and #res.steps or 0
    if n < 2 then
      Log(("keine Runde: %d Stellen%s"):format(n, res and res.missing and res.missing[1] and (", " .. res.missing[1]) or ""))
      ns.Print(TR"In dieser Zone kennt Keine Zeit Leveling Guide nicht genug Erz Stellen für eine Runde.")
      if cb then cb(res, "keine Runde") end
      return
    end
    -- Laenge der Runde (Yards) und Abstand letzte zu erster Stelle (schliesst den Kreis)
    local len, back = 0, nil
    local st = res.steps
    for i = 2, #st do
      local d = ns.WorldDist and ns.WorldDist({ st[i - 1].map, st[i - 1].x, st[i - 1].y }, { st[i].map, st[i].x, st[i].y })
      if d then len = len + d end
    end
    back = ns.WorldDist and ns.WorldDist({ st[#st].map, st[#st].x, st[#st].y }, { st[1].map, st[1].x, st[1].y })
    Log(("Runde %d Stellen, %d yd, zurueck zur ersten %d yd, ca %d Min je Runde"):format(n, math.floor(len + 0.5), math.floor((back or 0) + 0.5), math.floor((res.min or 0) + 0.5)))
    res.title = TR"Erz Runde" .. ": " .. (ns.ZoneName and ns.ZoneName(zone) or "?")
    res.erzKreis = { zone = zone, skill = skill, n = n, len = len, back = back }
    ns.ProfStart(res)
    if ns.db and ns.db.profSess then ns.db.profSess.erz = true end
    ns.Print((TR"Erz Runde gestartet: %d Stellen, ca %d Min je Runde. Sie läuft im Kreis, bis du sie beendest."):format(n, math.floor((res.min or 0) + 0.5)))
    if cb then cb(res) end
  end)
  s.items, s.zones = oldI, oldZ
  if not ok then Log("Fehler " .. tostring(err)); if cb then cb(nil, "Fehler") end end
end
function ns.ErzKreisAktiv()
  local s = ns.ProfSession and ns.ProfSession()
  return s and s.erz and true or false
end
function ns.ErzKreisStop()
  local an = ns.ErzKreisAktiv()
  if ns.TestLog then ns.TestLog("ERZKREIS", an and "beendet" or "beenden, lief nicht") end
  if an and ns.ExtraStop then ns.ExtraStop() end
  return an
end

-- fuer Tests
B.IS_FOREVER = IS_FOREVER
B.FISH_ZONE = FISH_ZONE
B.FishNeed = FishNeed
B.SessDone = SessDone
B.SessCount = SessCount


------------------------------------------------------------
-- 1.3h (P90, K 03:30 und 04:00): eigene Raten je Beruf und Gebiet aus eigenen Funden. Je Beute Fenster wird gezaehlt, von
-- welcher Art es war (Angeln, Kraut oder Ader, Kuerschnern, Mob) und welche Berufs Sachen drin waren. Rate = Fenster mit
-- dem Item durch alle Fenster dieser Art im Gebiet. Angezeigt ab RATE_MIN_N Fenstern, sonst die Rate anderer Spieler (P91)
------------------------------------------------------------
local RATE_MIN_N = 20
ns.PROF_RATE_MIN_N = RATE_MIN_N
local KIND_OF_PROF = { fish = "fish", herb = "node", mine = "node", skin = "skin", cloth = "mob", cook = "mob" }
ns.ProfRateKind = function(prof) return KIND_OF_PROF[prof] end
function ns.ProfRateCount(map, fishing, num)
  local db = DB()
  if not (db and map and num and num > 0) then return end
  local ids, fromObj, fromMob, anySkin = {}, false, false, false
  for slot = 1, num do
    local link = GetLootSlotLink and GetLootSlotLink(slot)
    local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
    if id and BYID[id] then
      ids[id] = true
      if BYID[id].prof == "skin" then anySkin = true end
    end
    local ok, src = pcall(function() return { GetLootSourceInfo(slot) } end)
    if ok and type(src) == "table" then
      for k = 1, #src, 2 do
        local g = Plain(src[k])
        if type(g) == "string" then
          if g:find("^GameObject") then fromObj = true elseif g:find("^Creature") then fromMob = true end
        end
      end
    end
  end
  local kind = fishing and "fish" or (fromObj and "node") or (anySkin and "skin") or (fromMob and "mob") or nil
  if not kind then return end
  if kind == "node" and not next(ids) then return end -- Truhe oder Objekt ohne Berufs Sachen zaehlt nicht
  local R = db.prof.rate
  R[kind] = R[kind] or {}
  local e = R[kind][map]
  if not e then e = { n = 0, i = {} }; R[kind][map] = e end
  e.n = e.n + 1
  for id in pairs(ids) do
    local p = BYID[id] and BYID[id].prof
    if KIND_OF_PROF[p] == kind or (kind == "mob" and (p == "cloth" or p == "cook")) then e.i[id] = (e.i[id] or 0) + 1 end
  end
end
-- Rate fuer ein Item in einem Gebiet: eigene (ab RATE_MIN_N), sonst geteilte von anderen. Gibt Anteil, Anzahl, Quelle
function ns.ProfOwnRate(prof, map, id)
  local db = DB()
  local kind = KIND_OF_PROF[prof]
  if not (db and kind and map and id) then return end
  local e = db.prof.rate[kind] and db.prof.rate[kind][map]
  if e and e.n >= RATE_MIN_N then return (e.i[id] or 0) / e.n, e.n, "own" end
  local sh = db.prof.rateShared[kind] and db.prof.rateShared[kind][map]
  if sh then
    local n, c = 0, 0
    for _, v in pairs(sh) do n = n + (v.n or 0); c = c + ((v.i and v.i[id]) or 0) end
    if n >= RATE_MIN_N then return c / n, n, "shared" end
  end
  if e and e.n > 0 then return nil, e.n, "few" end
end

------------------------------------------------------------
-- 1.3h (P91): Raten teilen, im selben Kanal und mit denselben Regeln wie die Wege (Sync.lua): nur Zahlen, Pruefsumme,
-- Pruefung gegen Unsinn, abschaltbar mit Wege teilen. Je Nachricht eine Art und ein Gebiet mit hoechstens RATE_SHARE_ITEMS
-- Items, nur ab RATE_MIN_N eigenen Fenstern und wenn seit dem letzten Teilen RATE_SHARE_STEP neue dazu kamen
------------------------------------------------------------
local RATE_SHARE_ITEMS, RATE_SHARE_STEP, RATE_SHARE_PER, RATE_SHARE_EVERY = 8, 10, 3, 1800
local RATE_N_MAX, RATE_SENDERS_MAX = 5000, 20
local KINDS = { fish = 1, node = 2, skin = 3, mob = 4 }
local KIND_BY_NUM = { "fish", "node", "skin", "mob" }
local function RChk(s)
  local h = 0
  for i = 1, #s do h = (h * 31 + s:byte(i)) % 9973 end
  return h
end
function ns.ProfRatesPackets()
  local db = DB()
  if not db then return {} end
  db.prof.rateSent = db.prof.rateSent or {}
  local out = {}
  for kind, maps in pairs(db.prof.rate) do
    for map, e in pairs(maps) do
      local key = kind .. ":" .. map
      if #out < RATE_SHARE_PER and e.n >= RATE_MIN_N and e.n - (db.prof.rateSent[key] or 0) >= RATE_SHARE_STEP then
        local items = {}
        for id, c in pairs(e.i) do items[#items + 1] = { id, c } end
        table.sort(items, function(a, b) return a[2] > b[2] end)
        local parts = {}
        for k = 1, math.min(#items, RATE_SHARE_ITEMS) do parts[#parts + 1] = items[k][1] .. ":" .. items[k][2] end
        local body = ("1|%d|%d|%d|%s"):format(KINDS[kind] or 0, map, math.min(e.n, RATE_N_MAX), table.concat(parts, ","))
        out[#out + 1] = "FWR" .. body .. "|" .. RChk(body)
        db.prof.rateSent[key] = e.n
      end
    end
  end
  return out
end
function ns.ProfRatesReceive(text, sbit)
  local db = DB()
  if not (db and type(text) == "string" and text:sub(1, 3) == "FWR") then return false, "Kennung" end
  local body, chk = text:sub(4):match("^(.*)|(%d+)$")
  if not body or tonumber(chk) ~= RChk(body) then return false, "Pruefsumme" end
  local ver, k, map, n, list = body:match("^(%d+)|(%d+)|(%d+)|(%d+)|(.*)$")
  k, map, n = tonumber(k), tonumber(map), tonumber(n)
  local kind = k and KIND_BY_NUM[k]
  if ver ~= "1" or not kind or not map or map < 1 or map > 5000 or not n or n < RATE_MIN_N or n > RATE_N_MAX then return false, "Werte" end
  local items, cnt = {}, 0
  for id, c in (list or ""):gmatch("(%d+):(%d+)") do
    id, c = tonumber(id), tonumber(c)
    if not (id and c and c >= 0 and c <= n and BYID[id]) then return false, "Item" end
    items[id] = c
    cnt = cnt + 1
    if cnt > RATE_SHARE_ITEMS then return false, "zu viele Items" end
  end
  local R = db.prof.rateShared
  R[kind] = R[kind] or {}
  R[kind][map] = R[kind][map] or {}
  local m = R[kind][map]
  if not m[sbit] then
    local nn = 0
    for _ in pairs(m) do nn = nn + 1 end
    if nn >= RATE_SENDERS_MAX then return false, "voll" end
  end
  m[sbit] = { n = n, i = items, t = time and time() or 0 }
  return true
end
if C_Timer then
  local rf = CreateFrame("Frame")
  ns.RegEv(rf, "PLAYER_LOGIN")
  rf:SetScript("OnEvent", function()
    if not ns.Ticker then return end
    ns.Ticker(RATE_SHARE_EVERY, function()
      if not (ns.ShareWaysOn and ns.ShareWaysOn() and ns.SyncQueue) then return end
      local ok, list = pcall(ns.ProfRatesPackets)
      if ok then for _, t in ipairs(list) do ns.SyncQueue(t, "rates") end end
    end, nil, true) -- 1.4zzg (M51, S 17:16): sammeln und teilen auch in der Pause
  end)
end
