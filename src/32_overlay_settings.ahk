; ============ Overlays: settings window of both overlays (button next to the search box) ============
; Everything applies at once (same as the tray menu items, which stay too); the window only shows the state.
; Toggle buttons: gold = on.

OverlaySettings(*) {
    global OvDlg
    if (OvDlg && WinExist("ahk_id " OvDlg.g.Hwnd)) {
        WinActivate("ahk_id " OvDlg.g.Hwnd)
        return
    }
    g := Gui("+Owner" Main.Hwnd " +ToolWindow", _T("Overlays"))
    g.SetFont("s9", "Segoe UI")
    d := {g: g, ov: Map(), pos: Map(), areas: []}
    W := 610, x0 := 16

    ; --- All macros overlay
    g.SetFont("s10 bold")
    g.AddText("x" x0 " y14 w" (W - 32), _T("In-game overlay"))
    g.SetFont("s9 norm")
    AddHint(g, "x" x0 " y+2 w" (W - 32), _T("A small bar over the game: is All macros on or off."))
    y := 64, x := x0
    for p in OverlayPlaces() {
        d.ov[p[1]] := AddBtn(g, "x" x " y" y " w90 h28", p[2], OvDlgDo.Bind(OverlaySet.Bind(p[1])))
        x += 96
    }

    ; --- Territory War overlay
    y += 50
    g.SetFont("s10 bold")
    g.AddText("x" x0 " y" y " w" (W - 32), "Territory War")
    g.SetFont("s9 norm")
    AddHint(g, "x" x0 " y+2 w" (W - 32), _T("4Story, every day 21:00 - 21:30. The areas start empty every evening and fill in from the messages of the game."))
    y += 50
    d.show := AddBtn(g, "x" x0 " y" y " w90 h28", _T("Show"), OvDlgDo.Bind(ConqToggle))
    d.app := AddBtn(g, "x" (x0 + 96) " y" y " w186 h28", "", OvDlgDo.Bind(ConqPickApp))
    g.AddText("x" (x0 + 300) " y" y " w110 h28 +0x200 Right", _T("Show from") "  ")
    d.from := g.AddEdit("x" (x0 + 414) " y" (y + 1) " w64 h26 Center", ConqTimeText(ConqShowFrom))
    d.from.OnEvent("Change", OvDlgFrom)
    d.fromHint := AddHint(g, "x" (x0 + 484) " y" y " w95 h28 +0x200", _T("at most 21:00"))
    y += 38, x := x0
    for p in OverlayPlaces()
        if (p[1] != "off") {
            d.pos[p[1]] := AddBtn(g, "x" x " y" y " w90 h28", p[2], OvDlgDo.Bind(ConqSetPos.Bind(p[1])))
            x += 96
        }
    d.pos["xy"] := AddBtn(g, "x" x " y" y " w90 h28", _T("Own position"), OvDlgDo.Bind(ConqOwnPos))
    y += 34
    d.prev := AddBtn(g, "x" x0 " y" y " w282 h28", _T("Preview (until restart)"), OvDlgDo.Bind(ConqTogglePreview))
    d.log := AddBtn(g, "x" (x0 + 288) " y" y " w282 h28", _T("Log what is read (for support)"), OvDlgDo.Bind(ConqToggleLog))
    y += 34
    AddHint(g, "x" x0 " y" y " w" (W - 32), _T("Own position: turn on the preview and drag the overlay with the mouse (best with the game in front)."))

    ; --- which areas
    y += 32
    g.AddText("x" x0 " y" y " w" (W - 32), _T("Areas in the overlay"))
    y += 22
    for i, a in ConqAreas {
        col := Mod(i - 1, 3), row := (i - 1) // 3
        d.areas.Push(AddBtn(g, "x" (x0 + col * 194) " y" (y + row * 34) " w188 h28", a, OvDlgDo.Bind(ConqAreaToggle.Bind(a))))
    }
    y += ((ConqAreas.Length + 2) // 3) * 34 + 14
    AddBtn(g, "x" (W - 16 - 120) " y" y " w120 h32", _T("Close"), OvDlgClose, "btnprimary")

    g.OnEvent("Close", OvDlgClose)
    g.OnEvent("Escape", OvDlgClose)
    OvDlg := d
    OvDlgSync()
    ApplyTheme(g)
    ShowOver(g, "w" W " h" (y + 46))
}

; runs a setting, then shows the new state
OvDlgDo(fn, *) {
    fn()
    OvDlgSync()
}

OvDlgClose(*) {
    global OvDlg
    if !OvDlg
        return
    g := OvDlg.g
    OvDlg := 0
    try g.Destroy()
}

; the time the overlay appears: applied as soon as it is a valid HH:MM (at most the start of the war)
OvDlgFrom(ctl, *) {
    global ConqShowFrom, ConqRev
    t := ConqParseTime(ctl.Value, -1)
    try OvDlg.fromHint.SetFont(t < 0 ? "cE06C75" : "c" (DarkOn ? "A9ADB8" : "6A6A74"))
    if (t < 0 || t = ConqShowFrom)
        return
    ConqShowFrom := t
    ConqRev++
    Save()
    ConqTick()
}

; an area in / out of the overlay
ConqAreaToggle(a, *) {
    global ConqRev
    if ConqHide.Has(a)
        ConqHide.Delete(a)
    else
        ConqHide[a] := true
    ConqRev++
    Save()
    ConqTick()
}

; gold = on, for every toggle in the window (also after a change from the tray menu)
OvDlgSync() {
    if !OvDlg
        return
    d := OvDlg
    try {
        for k, c in d.ov
            OvDlgMark(c, k = OverlayPos)
        OvDlgMark(d.show, ConqOn)
        d.app.Text := _T("Game: {1}", ConqApp)
        PaintBtn(d.app.Hwnd, false)
        for k, c in d.pos
            OvDlgMark(c, k = ConqPos)
        OvDlgMark(d.prev, ConqPreview)
        OvDlgMark(d.log, ConqLog)
        for i, c in d.areas
            OvDlgMark(c, !ConqHide.Has(ConqAreas[i]))
    }
}

OvDlgMark(c, on) {
    role := on ? "btnprimary" : "btn"
    if (Roles.Has(c.Hwnd) && Roles[c.Hwnd] = role)
        return
    Roles[c.Hwnd] := role
    PaintBtn(c.Hwnd, false)
}
