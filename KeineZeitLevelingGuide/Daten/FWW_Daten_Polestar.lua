-- 1.5.00008 (A079, S Ja 19:34): fehlende Geber und Abgaben aus der Polestar forever-db (quest_start, quest_end, spawn,
-- ui_map), nur fuer Quests, die in warum_ps3 als "kein Geber" oder "keine Abgabe" auffielen. Quelle: github.com/fitzforge/polestar,
-- GPL 3, siehe LICENSE-DATA.txt. Questie und FWW_Daten_Korrektur gehen vor (hier wird nur ergaenzt).
FWW_DATEN_POLESTAR = { format = 1, stand = "2026-11-18 20:30 Polestar 1", forever = { quest = {
  [510] = { fehlt_geber = { name = "Syndicate Documents", objekt = true, id = 1738, map = 1416, x = 0.583, y = 0.6801 } },
  [511] = { fehlt_geber = { name = "Syndicate Documents", objekt = true, id = 1738, map = 1416, x = 0.583, y = 0.6801 } },
  [97265] = { fehlt_abgabe = { name = "Aka'rai", objekt = false, id = 268705, map = 1443, x = 0.2535, y = 0.6717 } },
  [97284] = { fehlt_geber = { name = "Vahlarriel Demonslayer", objekt = false, id = 5642, map = 1443, x = 0.6639, y = 0.1184 } },
  [98093] = { fehlt_geber = { name = "Sulhasa", objekt = false, id = 14242, map = 1451, x = 0.8005, y = 0.1703 } },
} } }
