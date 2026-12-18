; ============ text on the screen (Windows OCR) ============
; Reads the text of a screen rectangle with the OCR engine built into Windows 10/11 (Windows.Media.Ocr, the
; languages of the user's Windows profile) - nothing to install. The rectangle is copied with BitBlt (like a
; screenshot; the game is not touched), enlarged (small game fonts read better) and handed to the engine.
; OcrLines(x, y, w, h) -> array of text lines (screen coordinates), [] when nothing / OCR not available.

; lastCrc / &crc: checksum of the picture - when it equals lastCrc, OCR is skipped and -1 returned
OcrLines(x, y, w, h, scale := 2, green := false, lastCrc := -1, &crc := 0) {
    sdc := DllCall("GetDC", "Ptr", 0, "Ptr")
    lines := OcrFromDC(sdc, x, y, w, h, scale, green, lastCrc, &crc)
    DllCall("ReleaseDC", "Ptr", 0, "Ptr", sdc)
    return lines
}

; the same from any device context (a screen copy, or a picture in tests). green = keep only green text
; (4Story system messages): a colour matrix turns green into black and everything else into white before OCR
OcrFromDC(sdc, x, y, w, h, scale := 2, green := false, lastCrc := -1, &crc := 0) {
    static eng := 0, sbF := 0, failed := false
    if (failed || w < 8 || h < 8)
        return []
    if !eng {
        try {
            eng := OcrEngine()
            sbF := WinRtFactory("Windows.Graphics.Imaging.SoftwareBitmap", "{C99FEB69-2D62-4D47-A6B3-4FDB6A07FDF8}")   ; ISoftwareBitmapFactory
        } catch {
            failed := true
            return []
        }
    }
    BW := Round(w * scale), BH := Round(h * scale)
    ; source -> 32-bit top-down DIB, enlarged
    mdc := DllCall("CreateCompatibleDC", "Ptr", sdc, "Ptr")
    bi := Buffer(40, 0)
    NumPut("UInt", 40, "Int", BW, "Int", -BH, "UShort", 1, "UShort", 32, bi)
    hbm := DllCall("CreateDIBSection", "Ptr", mdc, "Ptr", bi, "UInt", 0, "Ptr*", &bits := 0, "Ptr", 0, "UInt", 0, "Ptr")
    obm := DllCall("SelectObject", "Ptr", mdc, "Ptr", hbm, "Ptr")
    DllCall("SetStretchBltMode", "Ptr", mdc, "Int", 4)                          ; HALFTONE: smooth enlargement
    DllCall("StretchBlt", "Ptr", mdc, "Int", 0, "Int", 0, "Int", BW, "Int", BH, "Ptr", sdc, "Int", x, "Int", y, "Int", w, "Int", h, "UInt", 0x00CC0020)
    if (green && GdipOn())
        OcrGreen(mdc, bits, BW, BH)
    if (IsSet(OcrDump) && OcrDump != "")                                       ; debugging: the picture OCR gets
        OcrSave(bits, BW, BH, OcrDump)
    crc := DllCall("ntdll\RtlComputeCrc32", "UInt", 0, "Ptr", bits, "UInt", BW * BH * 4, "UInt")
    if (crc = lastCrc) {
        DllCall("SelectObject", "Ptr", mdc, "Ptr", obm, "Ptr")
        DllCall("DeleteObject", "Ptr", hbm), DllCall("DeleteDC", "Ptr", mdc)
        return -1
    }
    lines := []
    sbmp := 0, bbuf := 0, mref := 0, op := 0, res := 0
    try {
        ; SoftwareBitmap (Bgra8 = 87) and its pixel memory
        ComCall(7, sbF, "Int", 87, "Int", BW, "Int", BH, "Int", 2, "Ptr*", &sbmp := 0)   ; CreateWithAlpha(.., Ignore): a screen copy has no alpha
        ComCall(15, sbmp, "Int", 2, "Ptr*", &bbuf := 0)                            ; LockBuffer(Write) -> IBitmapBuffer
        mb := ComObjQuery(bbuf, "{FBC4DD2A-245B-11E4-AF98-689423260CF8}")           ; IMemoryBuffer
        ComCall(6, mb, "Ptr*", &mref := 0)                                         ; CreateReference
        acc := ComObjQuery(mref, "{5B0D3235-4DBA-4D44-865E-8F1D0E4FD04D}")         ; IMemoryBufferByteAccess
        ComCall(3, acc, "Ptr*", &dst := 0, "UInt*", &cap := 0)
        pd := Buffer(16, 0)
        ComCall(7, bbuf, "Int", 0, "Ptr", pd)                                       ; GetPlaneDescription(0)
        stride := NumGet(pd, 12, "Int"), start := NumGet(pd, 0, "Int")
        loop BH
            DllCall("RtlMoveMemory", "Ptr", dst + start + (A_Index - 1) * stride, "Ptr", bits + (A_Index - 1) * BW * 4, "UPtr", BW * 4)
        acc := "", mb := ""
        ObjRelease(mref), mref := 0
        WinRtClose(bbuf), ObjRelease(bbuf), bbuf := 0
        ; recognise and wait for the result
        ComCall(6, eng, "Ptr", sbmp, "Ptr*", &op := 0)                             ; RecognizeAsync
        info := ComObjQuery(op, "{00000036-0000-0000-C000-000000000046}")           ; IAsyncInfo
        t0 := A_TickCount
        loop {
            ComCall(7, info, "Int*", &st := 0)                                     ; Status: 0 started, 1 done
            if (st != 0 || A_TickCount - t0 > 3000)
                break
            Sleep(10)
        }
        if (st = 1) {
            ComCall(8, op, "Ptr*", &res := 0)                                      ; GetResults -> IOcrResult
            ComCall(6, res, "Ptr*", &vec := 0)                                     ; Lines (IVectorView<OcrLine>)
            ComCall(7, vec, "UInt*", &n := 0)
            loop n {
                ComCall(6, vec, "UInt", A_Index - 1, "Ptr*", &ln := 0)
                ComCall(7, ln, "Ptr*", &hs := 0)                                   ; OcrLine.Text
                lines.Push(HStr(hs))
                ObjRelease(ln)
            }
            ObjRelease(vec)
        }
    }
    for p in [res, op, mref, bbuf]
        if p
            try ObjRelease(p)
    if sbmp {
        try WinRtClose(sbmp)
        try ObjRelease(sbmp)
    }
    DllCall("SelectObject", "Ptr", mdc, "Ptr", obm, "Ptr")
    DllCall("DeleteObject", "Ptr", hbm), DllCall("DeleteDC", "Ptr", mdc)
    return lines
}

; OCR engine for the languages of the user's profile (English preferred when it is installed)
OcrEngine() {
    f := WinRtFactory("Windows.Media.Ocr.OcrEngine", "{5BFFA85A-3384-3540-9940-699120D428A8}")   ; IOcrEngineStatics
    eng := 0
    try {
        lf := WinRtFactory("Windows.Globalization.Language", "{9B0252AC-0C27-44F8-B792-9793FB66C63E}")  ; ILanguageFactory
        ComCall(6, lf, "Ptr", HStrNew("en-US"), "Ptr*", &lang := 0)
        ComCall(9, f, "Ptr", lang, "Ptr*", &eng)                                    ; TryCreateFromLanguage
        ObjRelease(lang)
    }
    if !eng
        ComCall(10, f, "Ptr*", &eng)                                               ; TryCreateFromUserProfileLanguages
    if !eng
        throw Error("no OCR language")
    return eng
}

WinRtFactory(cls, iid) {
    static init := DllCall("combase\RoInitialize", "Int", 1)                     ; multithreaded (S_FALSE when already done)
    g := Buffer(16)
    DllCall("ole32\CLSIDFromString", "WStr", iid, "Ptr", g, "HRESULT")
    DllCall("combase\RoGetActivationFactory", "Ptr", HStrNew(cls), "Ptr", g, "Ptr*", &f := 0, "HRESULT")
    return f
}

; HSTRING made from text (kept alive for the run of the app - only a few fixed names are made)
HStrNew(s) {
    static keep := Map()
    if !keep.Has(s) {
        DllCall("combase\WindowsCreateString", "WStr", s, "UInt", StrLen(s), "Ptr*", &h := 0, "HRESULT")
        keep[s] := h
    }
    return keep[s]
}

HStr(h) {
    if !h
        return ""
    p := DllCall("combase\WindowsGetStringRawBuffer", "Ptr", h, "UInt*", &len := 0, "Ptr")
    s := StrGet(p, len, "UTF-16")
    DllCall("combase\WindowsDeleteString", "Ptr", h)
    return s
}

WinRtClose(p) {
    c := ComObjQuery(p, "{30D5A829-7FA4-4026-83BB-D75BAE4EA99E}")                 ; IClosable
    ComCall(6, c)
}

; keeps green text only, in place: out = 0.8 + 0.5 R - G + 0.5 B (each channel) -> green text dark, the rest light
OcrGreen(mdc, bits, W, H) {
    static m := 0, lastK := ""
    k := IsSet(OcrGreenK) ? OcrGreenK : [0.5, 1, 0.8]               ; [weight of red and blue, of green, offset]
    if (!m || lastK != k[1] "|" k[2] "|" k[3]) {
        lastK := k[1] "|" k[2] "|" k[3]
        m := Buffer(100, 0)
        a := k[1], g := k[2], o := k[3]
        vals := [a, a, a, 0, 0
            , -g, -g, -g, 0, 0
            , a, a, a, 0, 0
            , 0, 0, 0, 1, 0
            , o, o, o, 0, 1]
        for i, v in vals
            NumPut("Float", v, m, (i - 1) * 4)
    }
    copy := Buffer(W * H * 4)
    DllCall("RtlMoveMemory", "Ptr", copy, "Ptr", bits, "UPtr", W * H * 4)
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", W, "Int", H, "Int", W * 4, "Int", 0x22009, "Ptr", copy, "Ptr*", &src := 0)  ; 32bpp RGB
    DllCall("gdiplus\GdipCreateImageAttributes", "Ptr*", &ia := 0)
    DllCall("gdiplus\GdipSetImageAttributesColorMatrix", "Ptr", ia, "Int", 0, "Int", 1, "Ptr", m, "Ptr", 0, "Int", 0)
    DllCall("gdiplus\GdipCreateFromHDC", "Ptr", mdc, "Ptr*", &gr := 0)
    DllCall("gdiplus\GdipDrawImageRectRectI", "Ptr", gr, "Ptr", src, "Int", 0, "Int", 0, "Int", W, "Int", H
        , "Int", 0, "Int", 0, "Int", W, "Int", H, "Int", 2, "Ptr", ia, "Ptr", 0, "Ptr", 0)
    DllCall("gdiplus\GdipDeleteGraphics", "Ptr", gr)
    DllCall("gdiplus\GdipDisposeImageAttributes", "Ptr", ia)
    DllCall("gdiplus\GdipDisposeImage", "Ptr", src)
}

OcrSave(bits, W, H, file) {
    if !GdipOn()
        return
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", W, "Int", H, "Int", W * 4, "Int", 0x22009, "Ptr", bits, "Ptr*", &b := 0)
    clsid := Buffer(16)
    DllCall("ole32\CLSIDFromString", "WStr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "Ptr", clsid)   ; PNG encoder
    DllCall("gdiplus\GdipSaveImageToFile", "Ptr", b, "WStr", file, "Ptr", clsid, "Ptr", 0)
    DllCall("gdiplus\GdipDisposeImage", "Ptr", b)
}