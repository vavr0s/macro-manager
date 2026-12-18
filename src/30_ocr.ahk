; ============ text on the screen (Windows OCR) ============
; Reads the text of a screen rectangle with the OCR engine built into Windows 10/11 (Windows.Media.Ocr, the
; languages of the user's Windows profile) - nothing to install. The rectangle is copied with BitBlt (like a
; screenshot; the game is not touched), enlarged (small game fonts read better) and handed to the engine.
; OcrLines(x, y, w, h) -> array of text lines (screen coordinates), [] when nothing / OCR not available.

OcrLines(x, y, w, h, scale := 2) {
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
    W := Round(w * scale), H := Round(h * scale)
    ; screen -> 32-bit top-down DIB, enlarged
    sdc := DllCall("GetDC", "Ptr", 0, "Ptr")
    mdc := DllCall("CreateCompatibleDC", "Ptr", sdc, "Ptr")
    bi := Buffer(40, 0)
    NumPut("UInt", 40, "Int", W, "Int", -H, "UShort", 1, "UShort", 32, bi)
    hbm := DllCall("CreateDIBSection", "Ptr", mdc, "Ptr", bi, "UInt", 0, "Ptr*", &bits := 0, "Ptr", 0, "UInt", 0, "Ptr")
    obm := DllCall("SelectObject", "Ptr", mdc, "Ptr", hbm, "Ptr")
    DllCall("SetStretchBltMode", "Ptr", mdc, "Int", 4)                          ; HALFTONE: smooth enlargement
    DllCall("StretchBlt", "Ptr", mdc, "Int", 0, "Int", 0, "Int", W, "Int", H, "Ptr", sdc, "Int", x, "Int", y, "Int", w, "Int", h, "UInt", 0x00CC0020)
    DllCall("ReleaseDC", "Ptr", 0, "Ptr", sdc)
    lines := []
    sbmp := 0, bbuf := 0, mref := 0, op := 0, res := 0
    try {
        ; SoftwareBitmap (Bgra8 = 87) and its pixel memory
        ComCall(7, sbF, "Int", 87, "Int", W, "Int", H, "Int", 2, "Ptr*", &sbmp := 0)   ; CreateWithAlpha(.., Ignore): a screen copy has no alpha
        ComCall(15, sbmp, "Int", 2, "Ptr*", &bbuf := 0)                            ; LockBuffer(Write) -> IBitmapBuffer
        mb := ComObjQuery(bbuf, "{FBC4DD2A-245B-11E4-AF98-689423260CF8}")           ; IMemoryBuffer
        ComCall(6, mb, "Ptr*", &mref := 0)                                         ; CreateReference
        acc := ComObjQuery(mref, "{5B0D3235-4DBA-4D44-865E-8F1D0E4FD04D}")         ; IMemoryBufferByteAccess
        ComCall(3, acc, "Ptr*", &dst := 0, "UInt*", &cap := 0)
        pd := Buffer(16, 0)
        ComCall(7, bbuf, "Int", 0, "Ptr", pd)                                       ; GetPlaneDescription(0)
        stride := NumGet(pd, 12, "Int"), start := NumGet(pd, 0, "Int")
        loop H
            DllCall("RtlMoveMemory", "Ptr", dst + start + (A_Index - 1) * stride, "Ptr", bits + (A_Index - 1) * W * 4, "UPtr", W * 4)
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
