local ADDON, ns = ...
local TR = ns.TR
-- 1.5.00009 (M91 M92, S 19:36): Dungeon Seite, Reiter "Alle Quests" wie OneForAll. Links alle Dungeon Quests aller
-- Dungeons in einer Liste (Farbe nach Status), rechts die gewaehlte Quest: Beginnt bei, Abgabe, Dungeon, Status, Ziel,
-- Questreihe mit Karte Knopf je Schritt. Keine Allianz und Horde Reiter (nur Quests fuer dich). Schalter
-- ns.DUNGEON_SEITE2 = false schaltet den Reiter ab. Gebaut wird der Teil von CharTab.lua (DungeonPage) mit dessen Helfern H.
-- 1.5.00020 (A122, S 21:19: das war nicht gemeint): Reiter "Alle Quests" nur noch mit ns.DUNGEON_SEITE2 = true (Standard aus).
-- Der gleiche Aufbau ist jetzt die Quest Seite jedes Dungeons (Reiter Quests und Schluessel), Schalter ns.DUNG_NEU
ns.DUNGEON_SEITE2 = ns.DUNGEON_SEITE2 == true

-- Farben wie OneForAll: gruen erledigt, halb gruen abgabebereit, Text gruen im Log, tuerkis Reihe begonnen, blass gesperrt
local FARBE = {
  done = { bg = { 0.15, 0.55, 0.15, 0.45 }, txt = "|cff7dff7d" },
  ready = { bg = { 0.15, 0.55, 0.15, 0.22 }, txt = "|cff7dff7d" },
  log = { bg = nil, txt = "|cff40ff40" },
  reihe = { bg = nil, txt = "|cff40e0d0" },
  open = { bg = nil, txt = "|cffffffff" },
  gesperrt = { bg = nil, txt = "|cff7f7f7f" },
}
-- 1.5.00024 (A162 2, S 18:04): Liste links: im Log oder Vorquest der Reihe im Log hellblau, nichts angenommen dunkelgrau,
-- erledigt und volle Reihe gruen. Je Quest ein Balken mit dem Stand der Reihe (gelb nach gruen)
FARBE.blau = { bg = nil, txt = "|cff7fd4ff" }
FARBE.grau = { bg = nil, txt = "|cff8c8c8c" }
FARBE.voll = { bg = nil, txt = "|cff7dff7d" }
local function ListArt(st, logInReihe, voll)
  if st == "done" then return FARBE.done end
  if st == "ready" then return FARBE.ready end
  if voll then return FARBE.voll end
  if st == "log" or logInReihe then return FARBE.blau end
  return FARBE.grau
end
local STATUS = { done = TR"Abgeschlossen", ready = TR"Abgabebereit", log = TR"Im Log", open = TR"Offen", level = TR"Level fehlt",
  rep = TR"Ruf fehlt", pre = TR"Vorquest fehlt" }

local function Art(st, reihe)
  if st == "done" then return FARBE.done end
  if st == "ready" then return FARBE.ready end
  if st == "log" then return FARBE.log end
  if st == "level" or st == "rep" or st == "pre" then return FARBE.gesperrt end
  if reihe then return FARBE.reihe end
  return FARBE.open
end

-- Belohnungen aus Daten\FWW_Quest_Belohnung.lua (Polestar), einmal gelesen. { feste = { {item, n} }, wahl = { {item, n} } }
local belohnung
local function Belohnung(qid)
  if not belohnung then
    belohnung = {}
    for q, rest in (ns.PS_BELOHNUNG or ""):gmatch("(%d+)=([^;]+)") do
      local b = { feste = {}, wahl = {} }
      for k, it, n in rest:gmatch("([ic])(%d+)x?(%d*)") do
        table.insert(k == "i" and b.feste or b.wahl, { tonumber(it), tonumber(n) or 1 })
      end
      belohnung[tonumber(q)] = b
    end
  end
  return belohnung[qid]
end
local function ItemText(it, n)
  local nm, link = nil, nil
  if GetItemInfo then nm, link = GetItemInfo(it) end
  local t = link or nm or ((TR"Gegenstand %d"):format(it))
  return (n and n > 1) and (t .. " x" .. n) or t
end

-- Reihe: Position der Quest und wie viele davon erledigt sind
local function Reihe(qid)
  local ch = ns.QuestChain and ns.QuestChain(qid) or {}
  if #ch < 2 then return nil end
  local pos, done, logVor = 0, 0, false
  for i, id in ipairs(ch) do
    if id == qid then pos = i end
    local st = ns.QuestStatus(id)
    if st == "done" then done = done + 1 end
    if pos == 0 and (st == "log" or st == "ready") then logVor = true end
  end
  return pos, #ch, done, logVor
end

-- opt (1.5.00020): suffix fuer eindeutige Frame Namen, anchor und y fuer die Lage (Dungeon Seite unter dem Banner)
function ns.DungeonAlleBuild(gal, H, opt)
  opt = opt or {}
  local sfx = opt.suffix or ""
  local f = CreateFrame("Frame", nil, gal)
  if opt.anchor then f:SetPoint("TOPLEFT", opt.anchor, "BOTTOMLEFT", 0, opt.y or -40) else f:SetPoint("TOPLEFT", 0, -56) end
  f:SetPoint("BOTTOMRIGHT")
  f:Hide()
  local left = H.Box(f)
  left:SetPoint("TOPLEFT"); left:SetPoint("BOTTOMLEFT"); left:SetWidth(380)
  local lsf = CreateFrame("ScrollFrame", "TaurenRouteDungAlleList" .. sfx, left, "UIPanelScrollFrameTemplate")
  lsf:SetPoint("TOPLEFT", 4, -4); lsf:SetPoint("BOTTOMRIGHT", -26, 4)
  H.Skin(lsf)
  local lchild = CreateFrame("Frame", nil, lsf)
  lchild:SetSize(346, 10)
  lsf:SetScrollChild(lchild)
  local right = H.Box(f)
  right:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0); right:SetPoint("BOTTOMRIGHT")
  local name = right:CreateFontString(nil, "OVERLAY", ns.FontName("GameFontNormalLarge"))
  name:SetPoint("TOPLEFT", 12, -12); name:SetPoint("RIGHT", -12, 0); name:SetJustifyH("LEFT")
  local txt = H.Text(right, "TaurenRouteDungAlleText" .. sfx, ns.FontName("GameFontHighlight"))
  txt:SetPoint("TOPLEFT", 10, -40); txt:SetPoint("BOTTOMRIGHT", -26, ns.DUNG_KNOEPFE == true and 72 or 10)
  local bGeber = H.Btn(right, TR"Karte: Geber", 120, 22)
  bGeber:SetPoint("BOTTOMLEFT", 10, 10)
  local bAbgabe = H.Btn(right, TR"Karte: Abgabe", 120, 22)
  bAbgabe:SetPoint("LEFT", bGeber, "RIGHT", 6, 0)
  local bPfeil = H.Btn(right, TR"Pfeil zum Geber", 130, 22)
  bPfeil:SetPoint("LEFT", bAbgabe, "RIGHT", 6, 0)
  -- 1.5.00020: Karte zum Dungeon Eingang (Zeile Dungeon)
  local bEingang = H.Btn(right, TR"Karte: Eingang", 120, 22)
  bEingang:SetPoint("BOTTOMLEFT", bGeber, "TOPLEFT", 0, 6)
  bEingang:SetScript("OnClick", function()
    local d = cur and f.dungObj and f.dungObj[cur.id]
    local e = d and d.entrance
    if e then ns.ShowTempPin(e[1], e[2], e[3], TR"Eingang " .. (d.name or "?")) end
  end)
  -- 1.5.00020: Zugang folgen (Reiter Schluessel), wie bisher der Knopf im Quest Verzeichnis
  local bZugang = H.Btn(right, TR"Zugang folgen", 120, 22)
  bZugang:SetPoint("LEFT", bEingang, "RIGHT", 6, 0)
  bZugang:Hide()
  bZugang:SetScript("OnClick", function()
    local d = f.zugangD
    if not (d and ns.AttuneRoute) then return end
    local steps, info, later = ns.AttuneRoute(d)
    if steps then
      info.dungeonRoute = true; ns.OptLoad(steps, info); ns.db.opt.dungeonRoute = true
      if later then ns.Print((TR"Der Rest der Reihe geht ab Level %d weiter."):format(later)) end
    else ns.Print(TR"Zugang: " .. tostring(info)) end
  end)
  -- 1.5.00024 (A162 2, S 18:04): Knoepfe unten (Karte Eingang, Geber, Abgabe, Pfeil, Zugang) weg. Wieder an: ns.DUNG_KNOEPFE = true
  local function KnoepfeAus() if ns.DUNG_KNOEPFE ~= true then bGeber:Hide(); bAbgabe:Hide(); bPfeil:Hide(); bEingang:Hide(); bZugang:Hide() end end
  KnoepfeAus()
  -- Kopfzeile ueber der Liste (Reiter Schluessel: Zugang, Fortschritt)
  local head = left:CreateFontString(nil, "OVERLAY", ns.FontName("GameFontNormal"))
  head:SetPoint("TOPLEFT", 8, -6); head:SetPoint("RIGHT", -8, 0); head:SetJustifyH("LEFT")
  head:Hide()
  f.rows, f.chainB = {}, {}
  local cur

  local function Zeige(qid)
    local q = ns.DungeonQuestInfo and ns.DungeonQuestInfo(qid) or { name = tostring(qid), chain = {} }
    cur = q
    name:SetText(q.name or "?")
    local pos, n, done = Reihe(qid)
    local L = {}
    -- Chips: Ab Level, Quest Level, Dungeon Quest, Status (farbig)
    local a = Art(q.st, pos and done and done > 0)
    L[#L + 1] = (TR"|cffffd100[ Ab %d ]|r  |cff9d9d9d[ Quest Level %d ]|r  |cff66ccff[ Dungeon Quest ]|r  %s[ %s ]|r"):format(q.req or 0, q.level or 0,
      a.txt, STATUS[q.st] or (q.st or "?"))
    L[#L + 1] = ""
    L[#L + 1] = H.Section(TR"Beginnt bei") .. "  " .. (q.giver or "?") .. (q.giverZone and (", " .. q.giverZone) or "")
    L[#L + 1] = H.Section(TR"Abgabe") .. "  " .. (q.ender or "?") .. (q.enderZone and (", " .. q.enderZone) or "")
    L[#L + 1] = H.Section(TR"Dungeon") .. "  " .. (f.dungOf[qid] or "?")
    local st = STATUS[q.st] or (q.st or "?")
    L[#L + 1] = H.Section(TR"Status") .. "  " .. (q.stText and q.stText ~= "" and q.stText or st) .. (pos and (TR"  |cff9d9d9d(Schritt %d von %d der Reihe)|r"):format(pos, n) or "")
    if q.text then L[#L + 1] = ""; L[#L + 1] = H.Section(TR"Ziel"); L[#L + 1] = q.text end
    local bel = Belohnung(qid)
    if bel and (#bel.feste > 0 or #bel.wahl > 0) then
      L[#L + 1] = ""; L[#L + 1] = H.Section(TR"Belohnungen") .. (#bel.wahl > 0 and TR"  |cff9d9d9d(eine wählen)|r" or "")
      for _, e in ipairs(bel.wahl) do L[#L + 1] = "  " .. ItemText(e[1], e[2]) end
      if #bel.feste > 0 and #bel.wahl > 0 then L[#L + 1] = TR"  |cff9d9d9ddazu:|r" end
      for _, e in ipairs(bel.feste) do L[#L + 1] = "  " .. ItemText(e[1], e[2]) end
    end
    if q.chain and #q.chain > 1 then L[#L + 1] = ""; L[#L + 1] = H.Section(TR"Questreihe") .. (done and (TR"  |cff9d9d9d%d von %d erledigt|r"):format(done, n) or "") end
    for _, b in ipairs(f.chainB) do b:Hide() end
    txt.extraH = 0
    txt.Set(L)
    local child, fs = txt:GetScrollChild(), nil
    for _, r in ipairs({ child:GetRegions() }) do if r.GetText and r:GetObjectType() == "FontString" then fs = fs or r end end
    if q.chain and #q.chain > 1 and child and fs then
      local prev, extra = nil, 0
      local machbar, aktuell
      for ci, c in ipairs(q.chain) do
        local b = f.chainB[ci]
        if not b then
          b = CreateFrame("Button", nil, child)
          b:SetHeight(20)
          b.fs = b:CreateFontString(nil, "OVERLAY", ns.FontName("GameFontHighlight"))
          b.fs:SetPoint("LEFT", 2, 0); b.fs:SetJustifyH("LEFT")
          b.karte = H.Btn(b, TR"Karte", 60, 18)
          b.karte:SetPoint("RIGHT", -66, 0)
          -- 1.5.00021 (A132 1, S 00:39): Knopf Route hinter Karte, nur beim Schritt, der jetzt machbar ist
          b.route = H.Btn(b, TR"Route", 60, 18)
          b.route:SetPoint("RIGHT", -2, 0)
          local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.06)
          f.chainB[ci] = b
        end
        local cs = c.st
        local stt = cs == "done" and TR"|cff7dff7dFertig|r" or (cs == "ready" and TR"|cff7dff7dAbgabebereit|r" or (cs == "log" and TR"|cff40ff40Im Log|r" or ""))
        local col = c.id == qid and "|cffffd100" or (cs == "done" and "|cff7dff7d" or "|cffffffff")
        b.fs:SetText(("%s%d.  %s|r   %s"):format(col, ci, c.name or "?", stt))
        -- machbar: der erste Schritt der Reihe, der nicht fertig ist, und nur wenn er jetzt geht (im Log oder annehmbar)
        if machbar == nil then
          machbar = false
          for _, c2 in ipairs(q.chain) do
            if c2.st ~= "done" then
              local s2 = c2.st
              if s2 ~= "log" and s2 ~= "ready" then s2 = ns.QuestStatus(c2.id) end
              if s2 == "open" or s2 == "log" or s2 == "ready" then machbar = c2.id end
              break
            end
          end
        end
        -- 1.5.00024 (A162 2, S 18:04: Route geht nicht, nur beim Schritt zeigen, bei dem du gerade bist): aktueller Schritt =
        -- der erste nicht fertige der Reihe. Knopf nur dort, immer klickbar. Klick plant die Quest in deine Route ein
        -- (db.forceQ, Neu rechnen) und stellt den Pfeil. Fehlt Level oder Vorquest, sagt er was fehlt
        if aktuell == nil then
          aktuell = false
          for _, c2 in ipairs(q.chain) do if c2.st ~= "done" and ns.QuestStatus(c2.id) ~= "done" then aktuell = c2.id; break end end
        end
        b.route:SetShown(aktuell == c.id)
        b.route:SetEnabled(true)
        b.route:SetScript("OnClick", function()
          local qi = ns.DungeonQuestInfo(c.id) or {}
          local st2 = ns.QuestStatus(c.id)
          if st2 == "level" or st2 == "rep" or st2 == "pre" then
            ns.Print((TR"%s: noch nicht machbar (%s)."):format(c.name or "?", STATUS[st2] or st2))
          elseif ns.db then
            ns.db.forceQ = ns.db.forceQ or {}
            ns.db.forceQ[c.id] = true
            if ns.AutoOpt then ns.AutoOpt("hand") end
            ns.Print((TR"%s kommt in deine Route."):format(c.name or "?"))
          end
          local m, x, y, wer
          if st2 == "ready" and qi.em then m, x, y, wer = qi.em, qi.ex, qi.ey, qi.ender
          elseif st2 == "log" then
            local dob = f.dungObj and f.dungObj[qid]
            local e = dob and dob.entrance
            if e then m, x, y, wer = e[1], e[2], e[3], TR"Eingang " .. (dob.name or "?")
            elseif qi.em then m, x, y, wer = qi.em, qi.ex, qi.ey, qi.ender end
          elseif qi.gm then m, x, y, wer = qi.gm, qi.gx, qi.gy, qi.giver end
          if m and ns.ZielNavi then
            ns.ZielNavi(m, x, y, (wer or c.name or "?"), "quest")
            ns.Print(TR"Pfeil zeigt zu " .. (wer or "?") .. TR" für " .. (c.name or "?"))
          else ns.Print(TR"Für diesen Schritt ist kein Ort bekannt.") end
        end)
        b:SetWidth(math.max(200, fs:GetWidth() or 300))
        b:ClearAllPoints()
        if prev then b:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -2) else b:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -4) end
        b.karte:SetScript("OnClick", function()
          local qi = ns.DungeonQuestInfo(c.id)
          if qi.gm then ns.ShowTempPin(qi.gm, qi.gx, qi.gy, (qi.giver or c.name) .. " (" .. (c.name or "?") .. ")")
          else ns.Print(TR"Für diese Quest ist kein Ort bekannt.") end
        end)
        b:SetScript("OnClick", function() Zeige(c.id) end)
        b:Show()
        prev = b
        extra = extra + 22
      end
      txt.extraH = extra
      child:SetHeight((fs:GetStringHeight() or 0) + 20 + extra)
      if txt.UpdateBar then txt.UpdateBar() end
    end
    bGeber:SetEnabled(q.gm ~= nil); bAbgabe:SetEnabled(q.em ~= nil); bPfeil:SetEnabled(q.gm ~= nil and q.st ~= "done")
    local dob = f.dungObj and f.dungObj[qid]
    bEingang:SetEnabled(dob and dob.entrance ~= nil or false)
    for _, r in ipairs(f.rows) do if r.SetSelected then r.SetSelected(r.qid == qid) end end
  end
  bGeber:SetScript("OnClick", function() local q = cur; if q and q.gm then ns.ShowTempPin(q.gm, q.gx, q.gy, (q.giver or "?") .. " (" .. q.name .. ")") end end)
  bAbgabe:SetScript("OnClick", function() local q = cur; if q and q.em then ns.ShowTempPin(q.em, q.ex, q.ey, (q.ender or "?") .. " (" .. q.name .. ")") end end)
  bPfeil:SetScript("OnClick", function()
    local q = cur
    if q and q.gm and ns.ZielNavi then ns.ZielNavi(q.gm, q.gx, q.gy, q.giver or q.name, "quest"); ns.Print(TR"Pfeil zeigt zu " .. (q.giver or "?") .. TR" für " .. q.name) end
  end)

  -- 1.5.00020: dd = nur dieser Dungeon, ids = nur diese Quests (zb Zugang Reihe), ordered = Reihenfolge behalten,
  -- headText = Kopfzeile ueber der Liste, zugang = Knopf Zugang folgen zeigen
  function f.Fill(dd, ids, ordered, headText, zugang, emptyText)
    local list, seen = {}, {}
    f.dungOf, f.dungObj = {}, {}
    -- Legende ueber der Liste (Dungeon Seite)
    if dd and not headText then headText = TR"|cff7dff7dErledigt|r  |cff7fd4ffIm Log oder Reihe im Log|r  |cff8c8c8cNoch nicht angenommen|r" end
    f.zugangD = zugang and dd or nil
    bZugang:SetShown(f.zugangD ~= nil)
    KnoepfeAus()
    head:SetText(headText or ""); head:SetShown(headText ~= nil)
    lsf:ClearAllPoints(); lsf:SetPoint("TOPLEFT", 4, headText and -28 or -4); lsf:SetPoint("BOTTOMRIGHT", -26, 4)
    local src = dd and { { name = dd.name, quests = ids or dd.quests or {}, entrance = dd.entrance } } or (ns.dungeons or {})
    for _, d in ipairs(src) do
      for _, qid in ipairs(d.quests or {}) do
        if not seen[qid] then
          seen[qid] = true
          f.dungOf[qid] = d.name; f.dungObj[qid] = d
          local st = ns.QuestStatus(qid)
          local okL, lv = pcall(ns.QuestReqLevel or function() return 0 end, qid)
          local pos, n, done, logVor = Reihe(qid)
          list[#list + 1] = { qid = qid, st = st, lv = okL and tonumber(lv) or 0, name = (ns.QuestName and ns.QuestName(qid)) or ("Quest " .. qid),
            pos = pos, n = n, reihe = done and done > 0, logVor = logVor }
        end
      end
    end
    -- offene zuerst nach Level, erledigte ans Ende (Zugang Reihe: Reihenfolge bleibt)
    if not ordered then table.sort(list, function(a, b)
      local da, db = a.st == "done", b.st == "done"
      if da ~= db then return db end
      if a.lv ~= b.lv then return a.lv < b.lv end
      return a.name < b.name
    end) end
    local y = 0
    for i, e in ipairs(list) do
      local r = f.rows[i]
      if not r then
        r = H.Row(lchild, "", 344, 40)
        r.bg = r:CreateTexture(nil, "BACKGROUND", nil, 2)
        r.bg:SetPoint("TOPLEFT", 1, -1); r.bg:SetPoint("BOTTOMRIGHT", -1, 1)
        if r.fs then r.fs:SetWordWrap(true); r.fs:SetJustifyV("MIDDLE") end
        r.barBg = r:CreateTexture(nil, "ARTWORK")
        r.barBg:SetPoint("BOTTOMLEFT", 8, 3); r.barBg:SetPoint("BOTTOMRIGHT", -8, 3); r.barBg:SetHeight(3)
        r.barBg:SetColorTexture(1, 1, 1, 0.08)
        r.bar = r:CreateTexture(nil, "OVERLAY")
        r.bar:SetPoint("BOTTOMLEFT", r.barBg, "BOTTOMLEFT", 0, 0); r.bar:SetHeight(3)
        f.rows[i] = r
      end
      local voll = e.pos and e.n and e.pos >= e.n
      local a = ListArt(e.st, e.logVor, voll)
      r.qid = e.qid
      if e.pos and e.n and e.n > 0 then
        local fr = math.min(1, e.pos / e.n)
        local w = math.max(1, (r.barBg:GetWidth() > 0 and r.barBg:GetWidth() or 328) * fr)
        r.bar:SetWidth(w)
        if voll then r.bar:SetColorTexture(0.3, 0.9, 0.3, 0.9)
        else r.bar:SetColorTexture(1 - 0.7 * fr, 0.82 + 0.08 * fr, 0.1 + 0.2 * fr, 0.9) end
        r.bar:Show(); r.barBg:Show()
      else r.bar:Hide(); r.barBg:Hide() end
      if a.bg then r.bg:SetColorTexture(a.bg[1], a.bg[2], a.bg[3], a.bg[4]); r.bg:Show() else r.bg:Hide() end
      local meta = dd and (TR"Ab %d | %s"):format(e.lv, STATUS[e.st] or "") or (TR"Ab %d | %s | %s"):format(e.lv, f.dungOf[e.qid] or "?", STATUS[e.st] or "")
      if e.pos then meta = meta .. (" | " .. TR"Reihe" .. " %d/%d"):format(e.pos, e.n) end
      r:SetText(("%s%s%s|r\n|cffbfbfbf%s|r"):format(ordered and ("|cffff9a30%d.|r "):format(i) or "", a.txt, e.name, meta))
      r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y)
      r:SetScript("OnClick", function() Zeige(e.qid) end)
      r:Show()
      y = y + 42
    end
    for i = #list + 1, #f.rows do f.rows[i]:Hide() end
    lchild:SetHeight(y + 4)
    f.n = #list
    -- erste offene Quest zeigen (sonst die erste)
    local firstOpen
    for _, e in ipairs(list) do if e.st ~= "done" then firstOpen = e.qid; break end end
    if list[1] and not (cur and seen[cur.id]) then Zeige(firstOpen or list[1].qid) elseif cur and seen[cur.id] then Zeige(cur.id) end
    if #list == 0 then
      name:SetText(TR"Keine Quests"); txt.Set({ emptyText or (dd and dd.vorOrt) or TR"Für deine Fraktion, Klasse oder dein Volk gibt es hier keine Quests." }); cur = nil
      bGeber:SetEnabled(false); bAbgabe:SetEnabled(false); bPfeil:SetEnabled(false); bEingang:SetEnabled(false)
    end
    return #list
  end
  return f
end
