; ============ conquest overlay: timers of the occupied areas (4Story territory war) ============
; The war runs every day 21:00-21:30 (PC time = server time). When an area is conquered, the game says so on the
; screen (in English); the app reads that with OCR (OcrLines) and starts a 10 minute timer - the area can't be
; taken again until it runs out. An area conquered at 21:20 or later stays locked until the end of the war.
; The overlay lists all areas: Open / time left / Locked. It is its own window with its own settings (tray menu
; "Conquest overlay"): on / off, the game (exe) and the corner - nothing to do with the All macros overlay.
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
    if !IsSet(ConqGui) || !ConqGui
        return
    now := ConqNow()
    if (!IsSet(ConqDay) || ConqDay != A_YYYY A_MM A_DD || now < (ConqStart - ConqShowBefore) * 60) {
        ConqReset()                                   ; a new evening starts clean
        ConqDay := A_YYYY A_MM A_DD
    }
    inWar := now >= ConqStart * 60 && now < ConqEnd * 60
    soon := now >= (ConqStart - ConqShowBefore) * 60 && now < ConqStart * 60
    rc := (ConqOn && (inWar || soon)) ? ConqTarget() : 0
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
    key := ConqKey(now) "|" Lang "|" s
    if (key != lastKey || !IsSet(ConqState) || !ConqState) {
        ConqPaint(s, now)
        lastKey := key
    }
    xy := OverlayPlace(rc, ConqPos, ConqState.w, ConqState.h, s)
    LayeredBlit(ConqGui, ConqState, xy[1], xy[2])
    if !shown {
        ConqGui.Show("NA")
        shown := true
    }
}

; the game window in front -> its client area, else 0
ConqTarget() {
    try {
        hwnd := WinExist("A")
        if (!hwnd || WinGetPID(hwnd) = ProcessExist() || StrLower(WinGetProcessName(hwnd)) != StrLower(ConqApp))
            return 0
        return OverlayClient(hwnd)
    }
    return 0
}

; ---- state of the areas: ConqUntil[i] = second of the day it opens again (0 = open), ConqLock[i] = locked
ConqReset() {
    global ConqUntil, ConqLock, ConqSeen, ConqGone
    ConqUntil := [], ConqLock := [], ConqSeen := [], ConqGone := []
    for a in ConqAreas
        ConqUntil.Push(0), ConqLock.Push(false), ConqSeen.Push(false), ConqGone.Push(99)
}

; one area was conquered at second `t`
ConqTaken(i, t) {
    if (ConqLock[i] || ConqUntil[i] > t)
        return                                        ; already running / locked: the same message again
    if (t >= ConqLockAt * 60)
        ConqLock[i] := true
    else
        ConqUntil[i] := t + ConqCooldown
}

; text of every area as shown now (changes once a second while timers run)
ConqKey(now) {
    k := now < ConqStart * 60 ? "pre" (ConqStart * 60 - now) : ""
    for i, a in ConqAreas
        k .= "|" (ConqLock[i] ? "L" : ConqUntil[i] > now ? ConqUntil[i] - now : "o")
    return k
}

; ---- reading the screen: a line with an area name and a conquest word, seen anew, starts its timer.
; A message can stay on the screen for a while (chat): an area fires only after its line was gone for 3 scans.
ConqScan(rc, now) {
    lines := OcrLines(rc.x, rc.y, rc.w, rc.h, rc.w <= 1100 ? 1.5 : 1)
    hit := Map()
    for ln in lines {
        n := ConqNorm(ln)
        word := false
        for w in ConqWords
            if InStr(n, w) {
                word := true
                break
            }
        if !word
            continue
        for i, a in ConqAreas
            if ConqHas(n, ConqNorm(a))
                hit[i] := true
    }
    for i, a in ConqAreas {
        if hit.Has(i) {
            if (ConqGone[i] >= 3)
                ConqTaken(i, now)
            ConqGone[i] := 0
        } else
            ConqGone[i] := Min(ConqGone[i] + 1, 99)
    }
}

; lower case letters and spaces only (OCR mixes up quotes, dots and brackets)
ConqNorm(s) => Trim(RegExReplace(RegExReplace(StrLower(s), "[^a-z ]", ""), " +", " "))

; does `line` contain `name`, allowing a few OCR mistakes (about 1 per 6 letters)?
ConqHas(line, name) {
    if InStr(line, name)
        return true
    m := StrLen(name), n := StrLen(line)
    if (n < m - 2)
        return false
    k := Max(1, m // 6)
    ; approximate substring match: edit distance of `name` against the best place in `line`
    prev := []
    loop n + 1
        prev.Push(0)
    loop m {
        i := A_Index, c := SubStr(name, i, 1)
        cur := [i]
        loop n {
            j := A_Index
            cost := (SubStr(line, j, 1) = c) ? 0 : 1
            cur.Push(Min(prev[j] + cost, prev[j + 1] + 1, cur[j] + 1))
        }
        prev := cur
    }
    best := 99
    for v in prev
        best := Min(best, v)
    return best <= k
}

; ---- drawing
ConqPaint(s, now) {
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
    pad := Round(10 * s), rowH := Round(18 * s), headH := Round(30 * s)
    w := Round(250 * s), h := headH + ConqAreas.Length * rowH + pad
    ConqState := LayerNew(w, h)
    gr := GrOn(ConqState.dc)
    DllCall("gdiplus\GdipSetTextRenderingHint", "Ptr", gr, "Int", 4)
    FillRoundA(gr, 0, 0, w, h, Round(12 * s), 0xD80B0B0D)
    FillRoundA(gr, 0.5 * s, 0.5 * s, w - s, h - s, Round(12 * s), 0, 0x90D0AE6B)
    ; header: crown, "Conquest", right: time to the start / to the end
    ch := Round(13 * s)
    DrawCrown(gr, pad, (headH - ch) / 2, ch, 0xFFD0AE6B)
    tx := pad + Round(ch * 1.3478) + Round(7 * s)
    ConqText(gr, _T("Conquest"), fontH, fmtL, tx, 0, w - tx - pad, headH, 0xFFD0AE6B)
    right := now < ConqStart * 60 ? _T("starts in {1}", ConqMMSS(ConqStart * 60 - now)) : _T("ends in {1}", ConqMMSS(ConqEnd * 60 - now))
    ConqText(gr, right, font, fmtR, pad, 0, w - 2 * pad, headH, 0xFFA9ADB8)
    FillRoundA(gr, pad, headH - s, w - 2 * pad, s, s, 0x40D0AE6B)
    ; one row per area
    for i, a in ConqAreas {
        y := headH + (i - 1) * rowH
        if ConqLock[i]
            st := _T("Locked"), col := 0xFF6E7380, nameCol := 0xFF6E7380
        else if (ConqUntil[i] > now)
            st := ConqMMSS(ConqUntil[i] - now), col := 0xFFE3C486, nameCol := 0xFFECECEF
        else if (now < ConqStart * 60)
            st := "-", col := 0xFF6E7380, nameCol := 0xFFA9ADB8
        else
            st := _T("Open"), col := 0xFF3FE07F, nameCol := 0xFFECECEF
        ConqText(gr, a, font, fmtL, pad, y, w - 2 * pad - Round(60 * s), rowH, nameCol)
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

ConqMMSS(sec) => Format("{}:{:02}", sec // 60, Mod(sec, 60))

; ---- tray menu: Conquest overlay > Show / Game: X... / corners
ConqMenu() {
    sub := Menu()
    sub.Add(_T("Show"), ConqToggle)
    sub.Add(_T("Game: {1}", ConqApp), ConqPickApp)
    sub.Add()
    for p in OverlayPlaces()
        if (p[1] != "off")
            sub.Add(p[2], ConqSetPos.Bind(p[1]))
    A_TrayMenu.Add(_T("Conquest overlay"), sub)
    ConqChecks(sub)
    return sub
}

ConqChecks(sub) {
    ConqOn ? sub.Check(_T("Show")) : sub.Uncheck(_T("Show"))
    for p in OverlayPlaces()
        if (p[1] != "off")
            (p[1] = ConqPos) ? sub.Check(p[2]) : sub.Uncheck(p[2])
}

ConqToggle(*) {
    global ConqOn
    ConqOn := !ConqOn
    ConqChecks(ConqMenuObj)
    Save()
    ConqTick()
}

ConqSetPos(pos, *) {
    global ConqPos
    ConqPos := pos
    ConqChecks(ConqMenuObj)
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
}
