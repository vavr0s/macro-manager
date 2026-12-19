; ============ conquest overlay: timers of the occupied areas (4Story territory war) ============
; The war runs Monday - Saturday 21:00-21:30 (not on Sunday) (PC time = server time). When an area is conquered, the game says so on the
; screen (in English); the app reads that with OCR (OcrLines) and starts a 10 minute timer - the area can't be
; taken again until it runs out. An area conquered at 21:20 or later stays locked until the end of the war.
; The overlay lists all areas: Open / time left / Locked. It is its own window with its own settings (tray menu
; "Territory War overlay" and the Overlays window): on / off, the game (exe), the corner or own place, the time it
; appears and which areas it lists - nothing to do with the All macros overlay.
; Settings in macros.ini [main]: conquest=0|1, conqapp=TClient.exe, conqpos=tl|tc|tr|bl|br.


ConquestStart() {
    global ConqGui
    ConqGui := LayeredWindow()
    SetTimer(ConqTick, 500)
}

; seconds since midnight (the one clock of the module - tests shift it)
ConqNow() => A_Hour * 3600 + A_Min * 60 + A_Sec

ConqTick() {
    global ConqState, ConqDay
    static shown := false, lastKey := "", lastScan := 0
    if !IsSet(ConqGui) || !ConqGui || ConqDragging
        return
    now := ConqNow()
    if (!IsSet(ConqDay) || ConqDay != A_YYYY A_MM A_DD || now < ConqShowFrom * 60) {
        ConqReset()                                   ; every evening starts empty: who holds what is known only from the messages
        ConqDay := A_YYYY A_MM A_DD
    }
    warDay := A_WDay != 1                             ; Monday - Saturday (Sunday is the castle siege, no territory war)
    inWar := warDay && now >= ConqStart * 60 && now < ConqEnd * 60
    soon := warDay && now >= ConqShowFrom * 60 && now < ConqStart * 60
    rc := (ConqOn && (inWar || soon)) ? ConqTarget() : 0
    if (!rc && ConqPreview)                           ; preview: always visible, over the game or on the desktop
        rc := ConqTarget(true)
    if !rc {
        if shown {
            ConqGui.Hide(), shown := false
        }
        return
    }
    if (inWar && A_TickCount - lastScan >= 1000) {   ; read the screen once a second
        lastScan := A_TickCount
        ConqScan(rc, now)
    }
    s := A_ScreenDPI / 96
    demo := ConqPreview && !inWar && !soon
    key := (demo ? "demo" : ConqKey(now)) "|" Lang "|" s "|" ConqRev
    if (key != lastKey || !IsSet(ConqState) || !ConqState) {
        ConqPaint(s, now, demo)
        lastKey := key
    }
    xy := ConqPos = "xy" ? [rc.x + Round(ConqPX * Max(0, rc.w - ConqState.w)), rc.y + Round(ConqPY * Max(0, rc.h - ConqState.h))]
        : OverlayPlace(rc, ConqPos, ConqState.w, ConqState.h, s)
    LayeredBlit(ConqGui, ConqState, xy[1], xy[2])
    if !shown {
        ConqGui.Show("NA")
        shown := true
    }
}

; the game window in front -> its client area, else 0
ConqTarget(anyWin := false) {
    if anyWin {                                       ; preview without the game: primary screen
        try {
            if (rc := ConqTarget())
                return rc
        }
        MonitorGetWorkArea(MonitorGetPrimary(), &l, &t, &r, &b)
        return {x: l, y: t, w: r - l, h: b - t}
    }
    try {
        hwnd := WinExist("A")
        if (!hwnd || WinGetPID(hwnd) = ProcessExist() || StrLower(WinGetProcessName(hwnd)) != StrLower(ConqApp))
            return 0
        return OverlayClient(hwnd)
    }
    return 0
}

; ---- state of the areas: ConqUntil[i] = second of the day it opens again (0 = open), ConqLock[i] = locked,
; ConqOwner[i] = "V" (Valorian) / "D" (Derion) / "" (not known yet this evening)
ConqReset() {
    global ConqUntil, ConqLock, ConqOwner, ConqCount, ConqCrc
    ConqUntil := [], ConqLock := [], ConqOwner := [], ConqCount := [], ConqCrc := -1
    for a in ConqAreas
        ConqUntil.Push(0), ConqLock.Push(false), ConqOwner.Push(""), ConqCount.Push(0)
}

; one area was conquered at second `t` (by the country `owner`)
ConqTaken(i, t, owner) {
    if (owner != "")
        ConqOwner[i] := owner
    if (ConqLock[i] || ConqUntil[i] > t)
        return                                        ; already running / locked
    if (t >= ConqLockAt * 60)
        ConqLock[i] := true
    else
        ConqUntil[i] := t + ConqCooldown
}

; text of every area as shown now (changes once a second while timers run)
ConqKey(now) {
    k := now < ConqStart * 60 ? "pre" (ConqStart * 60 - now) : ""
    for i, a in ConqAreas
        k .= "|" ConqOwner[i] (ConqLock[i] ? "L" : ConqUntil[i] > now ? ConqUntil[i] - now : "o")
    return k
}

; ---- reading the screen. The game writes (green, in the message box at the bottom left):
;   [4Story] (Administrator) The guard from area <Lost Fort> was beaten by the guild <MONSTRILLO>.
;   The conquered areas now belong to Valorian.
; The box is read only when its picture changed; an area fires when there are more of its messages than before
; (an old message staying in the box does nothing, a new one below it counts).
ConqScan(rc, now) {
    global ConqCrc
    x := rc.x, y := rc.y + Round(rc.h * 0.45), w := Round(rc.w * 0.30), h := Round(rc.h * 0.40)
    lines := OcrLines(x, y, w, h, 3, true, ConqCrc, &crc)
    if !IsObject(lines)
        return                                        ; the same picture as last time
    ConqCrc := crc
    cnt := Map(), own := Map()
    for msg in ConqParse(lines) {
        cnt[msg.area] := cnt.Get(msg.area, 0) + 1
        if (msg.owner != "")
            own[msg.area] := msg.owner
    }
    for i, a in ConqAreas {
        c := cnt.Get(i, 0)
        if (c > ConqCount[i])
            ConqTaken(i, now, own.Get(i, ""))
        else if own.Has(i)
            ConqOwner[i] := own[i]
        ConqCount[i] := c
    }
    if ConqLog                                        ; tray menu "Log what is read": for tuning
        try FileAppend(FormatTime(, "HH:mm:ss") "`n" ConqJoin(lines, "`n") "`n----`n", ConfigDir "\conquest.log", "UTF-8")
}

; OCR lines -> conquest messages [{area: index, owner: "V" / "D" / ""}]
ConqParse(lines) {
    txt := ConqNorm(ConqJoin(lines, " "))
    out := [], from := 1
    ; every message ends with "belong to <country>" (OCR: belong / betong / helong ...)
    while (p := RegExMatch(txt, "[bhl][ec][lti][ou]n[gq]\s+(?:t[oa]\s+)?([a-z]*)", &m, from)) {
        chunk := SubStr(txt, from, p - from)
        from := p + m.Len
        ; the name sits between "area" and "was beaten by the guild" (any of these words may be misread)
        i := RegExMatch(chunk, "(?:area|rea|arca|aea)\s+(.*?)\s+(?:was|wa|beaten|bea|by|the|guild|guitd)\b", &a) ? ConqBest(a[1]) : 0
        if !i
            i := ConqBest(chunk)                      ; else anywhere in the message
        if i
            out.Push({area: i, owner: SubStr(m[1], 1, 1) = "v" ? "V" : SubStr(m[1], 1, 1) = "d" ? "D" : ""})
    }
    return out
}

ConqJoin(arr, sep) {
    s := ""
    for v in arr
        s .= (A_Index > 1 ? sep : "") v
    return s
}

; lower case, digits OCR mixes up with letters turned back into letters, anything else -> one space
ConqNorm(s) {
    s := StrLower(s)
    for d, c in Map("0", "o", "1", "l", "3", "a", "5", "s", "6", "b", "7", "t", "8", "a", "9", "g")
        s := StrReplace(s, d, c)
    return Trim(RegExReplace(RegExReplace(s, "[^a-z]+", " "), " +", " "))
}

; the area whose name fits `s` best (a few OCR mistakes allowed: at most about 1 in 3 letters), else 0
ConqBest(s) {
    best := 0, bestScore := 0.34
    for i, a in ConqAreas {
        name := ConqNorm(a)
        sc := ConqDist(name, s) / StrLen(name)
        if (sc < bestScore)
            best := i, bestScore := sc
    }
    return best
}

; edit distance of `name` against the best fitting part of `s`
ConqDist(name, s) {
    if InStr(s, name)
        return 0
    m := StrLen(name), n := StrLen(s)
    if !n
        return m
    prev := []
    loop n + 1
        prev.Push(0)
    loop m {
        i := A_Index, c := SubStr(name, i, 1)
        cur := [i]
        loop n
            cur.Push(Min(prev[A_Index] + (SubStr(s, A_Index, 1) = c ? 0 : 1), prev[A_Index + 1] + 1, cur[A_Index] + 1))
        prev := cur
    }
    best := m
    for v in prev
        best := Min(best, v)
    return best
}
; ---- drawing
ConqPaint(s, now, demo := false) {
    global ConqState
    LayerFree(IsSet(ConqState) ? ConqState : 0)
    if !GdipOn()
        return
    DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", "Segoe UI Semibold", "Ptr", 0, "Ptr*", &fam := 0)
    if !fam
        DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", "Segoe UI", "Ptr", 0, "Ptr*", &fam := 0)
    DllCall("gdiplus\GdipCreateFont", "Ptr", fam, "Float", 12 * s, "Int", 0, "Int", 2, "Ptr*", &font := 0)
    DllCall("gdiplus\GdipCreateFont", "Ptr", fam, "Float", 13 * s, "Int", 0, "Int", 2, "Ptr*", &fontH := 0)
    DllCall("gdiplus\GdipCreateStringFormat", "Int", 0x1000, "Int", 0, "Ptr*", &fmtL := 0)
    DllCall("gdiplus\GdipCreateStringFormat", "Int", 0x1000, "Int", 0, "Ptr*", &fmtR := 0)
    DllCall("gdiplus\GdipSetStringFormatAlign", "Ptr", fmtR, "Int", 2)          ; right
    shownAreas := []                                  ; only the areas picked in the settings
    for i, a in ConqAreas
        if !ConqHide.Has(a)
            shownAreas.Push(i)
    pad := Round(10 * s), rowH := Round(18 * s), headH := Round(30 * s)
    w := Round(250 * s), h := headH + shownAreas.Length * rowH + pad
    ConqState := LayerNew(w, h)
    gr := GrOn(ConqState.dc)
    DllCall("gdiplus\GdipSetTextRenderingHint", "Ptr", gr, "Int", 4)
    FillRoundA(gr, 0, 0, w, h, Round(12 * s), 0xD80B0B0D)
    FillRoundA(gr, 0.5 * s, 0.5 * s, w - s, h - s, Round(12 * s), 0, 0x90D0AE6B)
    ; header: crown, "Conquest", right: time to the start / to the end
    ch := Round(13 * s)
    DrawCrown(gr, pad, (headH - ch) / 2, ch, 0xFFD0AE6B)
    tx := pad + Round(ch * 1.3478) + Round(7 * s)
    ConqText(gr, "Territory War", fontH, fmtL, tx, 0, w - tx - pad, headH, 0xFFD0AE6B)
    right := demo ? _T("Preview") : now < ConqStart * 60 ? _T("starts in {1}", ConqMMSS(ConqStart * 60 - now)) : _T("ends in {1}", ConqMMSS(ConqEnd * 60 - now))
    ConqText(gr, right, font, fmtR, pad, 0, w - 2 * pad, headH, 0xFFA9ADB8)
    FillRoundA(gr, pad, headH - s, w - 2 * pad, s, s, 0x40D0AE6B)
    ; one row per area
    for row, i in shownAreas {
        a := ConqAreas[i]
        y := headH + (row - 1) * rowH
        owner := ConqOwner[i]
        if demo {                                     ; sample rows so the look can be checked any time
            owner := Mod(i, 3) = 0 ? "" : Mod(i, 2) ? "V" : "D"
            st := i = 4 ? _T("Locked") : i <= 3 ? ConqMMSS([581, 312, 48][i]) : _T("Open")
            col := i = 4 ? 0xFF6E7380 : i <= 3 ? 0xFFE3C486 : 0xFF3FE07F
            nameCol := i = 4 ? 0xFF6E7380 : 0xFFECECEF
        } else if ConqLock[i]
            st := _T("Locked"), col := 0xFF6E7380, nameCol := 0xFF6E7380
        else if (ConqUntil[i] > now)
            st := ConqMMSS(ConqUntil[i] - now), col := 0xFFE3C486, nameCol := 0xFFECECEF
        else if (now < ConqStart * 60)
            st := "-", col := 0xFF6E7380, nameCol := 0xFFA9ADB8
        else
            st := _T("Open"), col := 0xFF3FE07F, nameCol := 0xFFECECEF
        ConqText(gr, a, font, fmtL, pad, y, w - 2 * pad - Round(78 * s), rowH, nameCol)
        if (owner != "")                              ; who holds it: V = Valorian (blue), D = Derion (gold)
            ConqText(gr, owner, font, fmtR, pad, y, w - 2 * pad - Round(56 * s), rowH, owner = "V" ? 0xFF6FB4FF : 0xFFF2C94C)
        ConqText(gr, st, font, fmtR, pad, y, w - 2 * pad, rowH, col)
    }
    DllCall("gdiplus\GdipDeleteGraphics", "Ptr", gr)
    for f in [fmtL, fmtR]
        DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", f)
    DllCall("gdiplus\GdipDeleteFont", "Ptr", font), DllCall("gdiplus\GdipDeleteFont", "Ptr", fontH)
    DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", fam)
}

; text in a box, vertically centred
ConqText(gr, txt, font, fmt, x, y, w, h, argb) {
    DllCall("gdiplus\GdipSetStringFormatLineAlign", "Ptr", fmt, "Int", 1)
    r := Buffer(16)
    NumPut("Float", x, "Float", y, "Float", w, "Float", h, r)
    DllCall("gdiplus\GdipCreateSolidFill", "UInt", argb, "Ptr*", &b := 0)
    DllCall("gdiplus\GdipDrawString", "Ptr", gr, "WStr", txt, "Int", -1, "Ptr", font, "Ptr", r, "Ptr", fmt, "Ptr", b)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", b)
}

ConqMMSS(sec) => sec >= 3600 ? Format("{}:{:02}:{:02}", sec // 3600, Mod(sec // 60, 60), Mod(sec, 60)) : Format("{}:{:02}", sec // 60, Mod(sec, 60))

; "HH:MM" -> minute of the day (00:00 - 21:00, the start of the war); anything else -> def
ConqParseTime(t, def) {
    if !RegExMatch(Trim(t), "^(\d{1,2})[:.](\d{2})$", &m) || m[2] > 59 || m[1] * 60 + m[2] > ConqStart
        return def
    return m[1] * 60 + m[2]
}
ConqTimeText(min) => Format("{:02}:{:02}", min // 60, Mod(min, 60))
ConqHideText() {
    t := ""
    for a in ConqAreas
        if ConqHide.Has(a)
            t .= (t = "" ? "" : "|") a
    return t
}

; ---- tray menu: Territory War overlay > Show / Game: X... / corners
ConqMenu() {
    sub := Menu()
    sub.Add(_T("Show"), ConqToggle)
    sub.Add(_T("Preview (until restart)"), ConqTogglePreview)
    sub.Add(_T("Game: {1}", ConqApp), ConqPickApp)
    sub.Add(_T("Log what is read (for support)"), ConqToggleLog)
    sub.Add()
    for p in OverlayPlaces()
        if (p[1] != "off")
            sub.Add(p[2], ConqSetPos.Bind(p[1]))
    sub.Add(_T("Own position (drag the preview)"), ConqOwnPos)
    A_TrayMenu.Add(_T("Territory War overlay"), sub)
    ConqChecks(sub)
    return sub
}

ConqChecks(sub) {
    ConqOn ? sub.Check(_T("Show")) : sub.Uncheck(_T("Show"))
    ConqPreview ? sub.Check(_T("Preview (until restart)")) : sub.Uncheck(_T("Preview (until restart)"))
    ConqLog ? sub.Check(_T("Log what is read (for support)")) : sub.Uncheck(_T("Log what is read (for support)"))
    for p in OverlayPlaces()
        if (p[1] != "off")
            (p[1] = ConqPos) ? sub.Check(p[2]) : sub.Uncheck(p[2])
    (ConqPos = "xy") ? sub.Check(_T("Own position (drag the preview)")) : sub.Uncheck(_T("Own position (drag the preview)"))
}

ConqToggle(*) {
    global ConqOn
    ConqOn := !ConqOn
    ConqChecks(ConqMenuObj)
    OvDlgSync()
    Save()
    ConqTick()
}

; shows the overlay all the time (sample data outside the war) to check its look and corner; not saved
ConqTogglePreview(*) {
    global ConqPreview
    ConqPreview := !ConqPreview
    try WinSetExStyle(ConqPreview ? "-0x20" : "+0x20", ConqGui.Hwnd)   ; only the preview takes the mouse (to drag it)
    ConqChecks(ConqMenuObj)
    OvDlgSync()
    ConqTick()
}

; own position: turns the preview on, the overlay is then dragged with the mouse wherever it is wanted
ConqOwnPos(*) {
    if !ConqPreview
        ConqTogglePreview()
    TrayTip(_T("Drag the overlay with the mouse where you want it. Best with the game in front - the place is kept relative to the game window."), "ComboCrown")
}

; left button on the overlay in preview: move it with the mouse, then keep the place as a share of the free space
ConqLDown(wParam, lParam, msg, hwnd) {
    global ConqDragging, ConqPos, ConqPX, ConqPY
    if (!ConqPreview || !ConqGui || hwnd != ConqGui.Hwnd)
        return
    rc := ConqTarget(true)
    CoordMode("Mouse", "Screen")
    gx := lParam << 48 >> 48, gy := lParam << 32 >> 48              ; where in the overlay it was grabbed
    WinGetPos(, , &ww, &wh, ConqGui.Hwnd)
    ConqDragging := true
    loop {
        MouseGetPos(&x, &y)
        nx := Min(Max(x - gx, rc.x), rc.x + Max(0, rc.w - ww))
        ny := Min(Max(y - gy, rc.y), rc.y + Max(0, rc.h - wh))
        DllCall("SetWindowPos", "Ptr", ConqGui.Hwnd, "Ptr", 0, "Int", nx, "Int", ny, "Int", 0, "Int", 0, "UInt", 0x15)  ; NOSIZE|NOZORDER|NOACTIVATE
        if !GetKeyState("LButton")
            break
        Sleep(10)
    }
    WinGetPos(&wx, &wy, , , ConqGui.Hwnd)
    ConqPX := ConqFrac(rc.w > ww ? (wx - rc.x) / (rc.w - ww) : 0)
    ConqPY := ConqFrac(rc.h > wh ? (wy - rc.y) / (rc.h - wh) : 0)
    ConqPos := "xy"
    ConqDragging := false
    ConqChecks(ConqMenuObj)
    OvDlgSync()
    Save()
    return 0
}

ConqFrac(v) => IsNumber(v) ? Round(Min(Max(v + 0, 0), 1), 4) : 0

; writes every new OCR reading of the message box to config\conquest.log (to tune the recognition)
ConqToggleLog(*) {
    global ConqLog
    ConqLog := !ConqLog
    ConqChecks(ConqMenuObj)
    OvDlgSync()
    Save()
}

ConqSetPos(pos, *) {
    global ConqPos
    ConqPos := pos
    ConqChecks(ConqMenuObj)
    OvDlgSync()
    Save()
    ConqTick()
}

ConqPickApp(*) {
    global ConqApp
    old := _T("Game: {1}", ConqApp)
    exe := PickApp(Main, ConqApp)
    if (exe = "" || exe = ConqApp)
        return
    ConqApp := exe
    ConqMenuObj.Rename(old, _T("Game: {1}", ConqApp))
    Save()
    OvDlgSync()
}
