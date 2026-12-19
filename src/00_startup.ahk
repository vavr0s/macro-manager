#Requires AutoHotkey v2.0
;@Ahk2Exe-SetName ComboCrown
;@Ahk2Exe-SetDescription ComboCrown
;@Ahk2Exe-SetProductName ComboCrown
;@Ahk2Exe-SetInternalName ComboCrown
;@Ahk2Exe-SetOrigFilename Macro Manager.exe
;@Ahk2Exe-SetCompanyName vavr0s
;@Ahk2Exe-SetVersion 1.0.0
;@Ahk2Exe-UpdateManifest 1
#SingleInstance Force
Persistent
SendMode "Event"
SetKeyDelay -1, -1
ProcessSetPriority "High"
NoThrottle()

; Windows 11 slows the timers of apps whose window is hidden (this app sits in the tray) and may put them into
; "efficiency mode" - macro delays would then be longer than set. This opts the app out of both.
NoThrottle() {
    st := Buffer(12, 0)
    for mask in [0x5, 0x1] {                      ; EXECUTION_SPEED + IGNORE_TIMER_RESOLUTION (Win11), else only the first
        NumPut("UInt", 1, "UInt", mask, "UInt", 0, st)
        try if DllCall("SetProcessInformation", "Ptr", DllCall("GetCurrentProcess", "Ptr"), "Int", 4, "Ptr", st, "UInt", 12)
            return
    }
}
#HotIfTimeout 150      ; the keyboard hook waits at most this long for "only in app" checks (default 1000 ms stalls all keys)

; ============ language ============
; English text is the key: _T("English text") returns the translation when one exists, else the English text itself.
; {1}, {2} ... are placeholders filled from the extra arguments. _TL(id, English) is used for long help texts.
Lang := "en"                                   ; en (default) | cs | pl | de, chosen by the user (macros.ini, [main] language)
LangTable := Map()
LangNames := Map("en", "English", "cs", "Čeština", "pl", "Polski", "de", "Deutsch")
LangOrder := ["en", "cs", "pl", "de"]

InitLang(iniPath) {
    global Lang, LangTable
    l := "en"
    try l := IniRead(iniPath, "main", "language", "en")
    if !LangNames.Has(l)
        l := "en"
    Lang := l
    LangTable := (l = "cs") ? TrCs() : (l = "pl") ? TrPl() : (l = "de") ? TrDe() : Map()
}

_T(s, args*) {
    if (Lang != "en" && LangTable.Has(s))
        s := LangTable[s]
    for i, a in args
        s := StrReplace(s, "{" i "}", a)
    return s
}

_TL(id, s) => (Lang != "en" && LangTable.Has(id)) ? LangTable[id] : s

; ============ always run as administrator ============
if !A_IsAdmin {
    try {
        args := ""
        for a in A_Args
            args .= ' "' a '"'
        if A_IsCompiled
            Run '*RunAs "' A_ScriptFullPath '"' args
        else
            Run '*RunAs "' A_AhkPath '" "' A_ScriptFullPath '"' args
    }
    ExitApp
}

Roles := Map()         ; control hwnd -> role (hint / skip / code) used by the theme (also by the setup dialogs)
BtnLook := Map()       ; flat button hwnd -> {left, round, hover, badge, pad} (drawn by DrawBtn)
HelpBadgeOn := false   ; gold "!" on the help button: release notes of this version not opened yet
OnMessage(0x2B, DrawBtn)       ; WM_DRAWITEM: the flat buttons are drawn by the app
DarkOn := false

; ============ first run: install into a folder chosen by the user ============
if !FileExist(A_ScriptDir "\config\.installed") {
    Bootstrap()
    ExitApp
}

; ============ global state ============
ConfigDir := A_ScriptDir "\config"
IniFile := ConfigDir "\macros.ini"
ScriptsDir := ConfigDir "\scripts"
AssetsDir := ConfigDir "\assets"
IconFile := AssetsDir "\app.ico"
LogoFile := AssetsDir "\logo.png"
LogoWideFile := AssetsDir "\logo_wide.png"
CbIL := 0
CbDC := 0
CbBmp := 0             ; check box bitmap selected into CbDC
CbSz := 28
CbDarkFile := AssetsDir "\cb_dark.png"
CbLightFile := AssetsDir "\cb_light.png"
DiscordInvite := "NJUn6AmBSH"    ; ComboCrown community server (help banner: support)
SwOffFile := AssetsDir "\switch_off.png"
SwOnFile := AssetsDir "\switch_on.png"
AssetVersion := "12"    ; bump when the embedded logo/icon change
AppVersion := "1.24"     ; bump on every release (must match version.json in the GitHub repo)
UpdAvail := false       ; a newer version exists (icon in the banner turns green)
UpdInfo := Map()
UpdRepo := "vavr0s/macro-manager"
UpdBranch := "main"      ; the test (beta) build uses "beta"
UpdateUrl := "https://raw.githubusercontent.com/" UpdRepo "/" UpdBranch "/version.json"      ; fallback (cached by GitHub for ~5 min)
UpdEtag := ""            ; GitHub API answers "not modified" for free when nothing changed
UpdBody := ""
; release notes of THIS version, shown in Help (English + translations below; written by tools/set_notes.py from
; tools/notes.json). No double quotes here.
ReleaseNotes := "- Macro Manager is now called ComboCrown. Your macros, profiles and settings stay as they are, and your shortcuts get the new name by themselves.`n- New look of the logo and the app icon: just the crown, without the lettering.`n- The support link in Help is now a Join Discord button, the same as on the website.`n- New website: https://combocrown.pages.dev"
; the same notes in the other languages (keep this on one line - tools/set_notes.py rewrites it)
ReleaseNotesL := Map("cs", "- Macro Manager se teď jmenuje ComboCrown. Makra, profily i nastavení zůstávají, jak jsou, a zástupci dostanou nový název sami.`n- Nový vzhled loga a ikony aplikace: jen koruna, bez nápisu.`n- Odkaz na podporu v Nápovědě je teď tlačítko Přidej se na Discord, stejné jako na webu.`n- Nový web: https://combocrown.pages.dev", "pl", "- Macro Manager nazywa się teraz ComboCrown. Makra, profile i ustawienia zostają bez zmian, a skróty same dostaną nową nazwę.`n- Nowy wygląd logo i ikony aplikacji: sama korona, bez napisu.`n- Link do pomocy w Pomocy to teraz przycisk Dołącz do Discorda, taki sam jak na stronie.`n- Nowa strona: https://combocrown.pages.dev", "de", "- Macro Manager heißt jetzt ComboCrown. Deine Makros, Profile und Einstellungen bleiben, wie sie sind, und deine Verknüpfungen bekommen den neuen Namen von selbst.`n- Neues Logo und App-Symbol: nur die Krone, ohne Schriftzug.`n- Der Support-Link in der Hilfe ist jetzt ein Discord-beitreten-Button, genau wie auf der Website.`n- Neue Website: https://combocrown.pages.dev")
SeenVer := AppVersion   ; last version whose release notes the user has opened (! shown while different)
AutoUpd := true         ; check for updates when the app starts
Macros := []
MasterOn := true
OverlayPos := "tc"     ; in-game overlay of the All macros switch: off / tl / tc / tr / bl / br (macros.ini [main] overlay)
OvGui := 0, OvState := 0, OvMenu := 0
; conquest overlay (31_conquest.ahk): macros.ini [main] conquest / conqapp / conqpos
ConqOn := false, ConqApp := "TClient.exe", ConqPos := "tl", ConqLog := false, ConqPreview := false
ConqPX := 0, ConqPY := 0, ConqDragging := false   ; own position (conqpos=xy): share of the free space in the game window, 0..1
ConqGui := 0, ConqState := 0, ConqMenuObj := 0
ConqAreas := ["Mosud Spy Camp", "Teiyon Kaos Abbey", "Land of Fire", "Wanderer's Encampment", "Fort of the Admirer"
    , "Spirit Sanctuary", "Lost Fort", "Village of Lumberjacks", "Small Village", "Jungle Fort", "Hunters' Encampment", "Jullulia"]
ConqStart := 21 * 60, ConqEnd := 21 * 60 + 30, ConqLockAt := 21 * 60 + 20   ; minutes of the day
ConqCooldown := 600                    ; seconds after a conquest until the area opens again
ConqShowFrom := 20 * 60 + 55          ; minute of the day the overlay appears (countdown to 21:00); macros.ini conqfrom=HH:MM
ConqHide := Map()                      ; areas left out of the overlay (name -> true); macros.ini conqhide=name|name
ConqRev := 0                           ; bumped when the look settings change (repaint)
OvDlg := 0                             ; the Overlays settings window while open
Registered := []
Populating := false
HoverHwnd := 0
BtnAlias := Map()       ; picture hwnd -> button hwnd (a flag lying on a button hovers the button)
Recording := false
InjDown := Map()        ; trigger key -> a press from another program (mouse software, ...) is held
ForeignMod := Map()     ; virtual key -> Ctrl / Alt / Shift / Win held by another program (ModWatch leaves it alone)
PressBusy := Map()      ; trigger key -> its press modes are being told apart / played
DblWait := Map()        ; trigger key -> waiting for the 2nd press of a double tap
DblHit := Map()         ; trigger key -> the 2nd press came
DragOut := false
DragEnd := 0
DragStart := Map("row", 0, "x", 0, "y", 0, "last", "", "lock", false)
MasterKey := ""        ; optional hotkey that toggles "All macros"
HoldMs := 300          ; long press = trigger key held at least this long (macros.ini [main] holdms)
DblMs := 250           ; double tap = second press within this time (macros.ini [main] doublems)
HeldKeys := Map()      ; keys a macro holds down right now
MacroBusy := 0         ; number of macros playing right now (background update checks wait)
TogReg := []           ; registered toggle hotkeys
Profiles := ["Default"]
CurProfile := "Default"
ProfPop := 0
ProfClosed := 0
HelpGui := 0
View := []             ; macros of the current profile = rows of the list
SortCol := 0
SortAsc := true
Rec := {ih: 0, mode: "", cb: 0, down: [], chord: [], toks: [], mpend: [], btn: 0, undo: 0}
MouseToks := ["RButton", "MButton", "XButton1", "XButton2", "WheelUp", "WheelDown", "WheelLeft", "WheelRight"]
Procs := Map()          ; macro -> PID of running imported script
LibApi := "https://macro-manager-library.vavr0smacromanager.workers.dev/v1/macros"     ; macro library (server/)
UpdServer := "https://macro-manager-library.vavr0smacromanager.workers.dev/v1/app"     ; app updates through the same server
LibId := ""             ; random id of this install for the library (macros.ini [main] libid)
LibAuthor := ""         ; nickname last used for sharing (macros.ini [main] libauthor)
LibGui := 0, LibOpen := false, LibBusy := false, LibW := 440, LibH := 0
LibItems := [], LibSort := "top", LibMore := false
LibWho := "others"      ; library tab: others = macros of other players, mine = my shared macros
LibGameF := ""          ; library filter: one game ("" = all)
LibGames := []          ; games used in the library (game filter, share form)
LibGame := ""           ; game last used for sharing (macros.ini [main] libgame)
LibNew := Map()         ; downloaded macro -> its newer version in Macro Hub (LibCheckUpdates)
LibOff := Map(), LibIsOff := false      ; the "No connection" sign of the panel (hwnd -> control) / shown now
LibLV := 0, LibSearch := 0, LibDesc := 0, LibInfo := 0, LibBtn := Map()
EnsureAssets()          ; logo + icon are embedded in this file
SetAppIdentity()        ; notifications / taskbar: "ComboCrown" with its icon (not AutoHotkey)

; started from Windows "Apps & features" (or manually) with /uninstall
if (!FileExist(IniFile) && FileExist(IniFile ".bak"))
    try FileCopy(IniFile ".bak", IniFile)           ; saving was interrupted: take the last good copy
InitLang(IniFile)
for a in A_Args {
    if (a = "/uninstall") {
        UninstallApp(true)
        ExitApp
    }
}
RegisterUninstall()

Load()

; ============ main window ============
Main := Gui(, "ComboCrown")
Main.SetFont("s9", "Segoe UI")
try {
    Main.AddPicture("x10 y8 w820 h72", LogoWideFile)      ; black rounded banner with the logo
    Main.SetFont("s16 bold cD0AE6B", "Segoe UI")
    ttl := Main.AddText("x100 y29 w200 BackgroundTrans", "ComboCrown")
    Roles[ttl.Hwnd] := "skip"
    Main.SetFont("s9 norm cC9B27C", "Segoe UI")
    lbl := Main.AddText("x600 y50 w105 Right BackgroundTrans", _T("Dark mode"))
    Roles[lbl.Hwnd] := "skip"
    swPic := Main.AddPicture("x712 y44", DarkOn ? SwOnFile : SwOffFile)
    swPic.OnEvent("Click", OnDarkToggle)
    swPic.OnEvent("DoubleClick", OnDarkToggle)
    lbl2 := Main.AddText("x600 y18 w105 Right BackgroundTrans", _T("All macros"))
    Roles[lbl2.Hwnd] := "skip"
    swMaster := Main.AddPicture("x712 y12", MasterOn ? SwOnFile : SwOffFile)
    swMaster.OnEvent("Click", OnMaster)
    swMaster.OnEvent("DoubleClick", OnMaster)
    bProf := AddBtn(Main, "x330 y27 w150 h28", ProfBtnText(), ProfileMenu, "btnbanner")
    bLang := AddBtn(Main, "x490 y27 w108 h28 Left", "            " LangNames[Lang] "  ▾", LangMenu, "btnbanner")
    flB := Main.AddPicture("x498 y33 w24 h16", FlagFile(Lang))              ; flag of the current language
    flB.OnEvent("Click", LangMenu)
    Roles[flB.Hwnd] := "skip"
    BtnAlias[flB.Hwnd] := bLang.Hwnd
    Main.SetFont("s13 bold", "Segoe UI")
    ; help on top, updates below (same size). The help control is a bit larger than its button: the gold "!" badge
    ; (release notes not read yet) is drawn on the button's top right corner
    bHelp := AddBtn(Main, "x782 y12 w36 h30", "?", OpenHelp, "btnbanner")
    BtnLook[bHelp.Hwnd].pad := [0, 2, 8, 0]
    BtnLook[bHelp.Hwnd].badge := true
    HelpBadgeOn := (SeenVer != AppVersion)
    Main.SetFont("s12 norm", "Segoe MDL2 Assets")
    bUpd := AddBtn(Main, "x782 y46 w28 h28", Chr(0xE896), OnUpdIcon, "btnupd0")      ; download arrow: grey = up to date, green = new version
    Main.SetFont("s9 norm c000000", "Segoe UI")
}
try {
    TraySetIcon(IconFile)
    A_IconTip := "ComboCrown v" AppVersion
}
SetWinIcon(Main.Hwnd)
; column header strip (flat, themed) - the list itself has no native header
; search box above the list: shows only the macros whose name, key or application contains the text
eSearch := Main.AddEdit("x10 y92 w300 h26")
eSearch.OnEvent("Change", (*) => Refresh())
SendMessage(0x1501, 1, StrPtr(_T("Search (name, key or application)")), eSearch)     ; EM_SETCUEBANNER: grey hint text
bClear := AddBtn(Main, "x314 y92 w28 h26", Chr(0xD7), (*) => ClearSearch(), "btn")
bOverlays := AddBtn(Main, "x484 y92 w168 h26", _T("Overlays"), OverlaySettings)   ; settings of both overlays
bLib := AddBtn(Main, "x660 y92 w170 h26", _T("Macro Hub") "  " Chr(0x25B8), ToggleLibrary)    ; shared macros (panel on the right)
hdrNames := [_T("Name"), _T("Key"), _T("Application"), _T("Type"), _T("Share")]
hdrW := [270, 150, 190, 130, 80]
hdrCtl := []
hx := 10
for i, nm in hdrNames {
    h := Main.AddText("x" hx " y126 w" hdrW[i] " h28 +0x200" (i = 5 ? " Center" : ""), (i = 5 ? "" : "  ") nm)
    Roles[h.Hwnd] := "hdr"
    if (i < 5)                                ; (the share column is not sorted)
        h.OnEvent("Click", SortBy.Bind(i))
    hdrCtl.Push(h)
    hx += hdrW[i]
}
LV := Main.AddListView("x10 y154 w820 r13 -Hdr -E0x200 Checked Multi", [_T("Name"), _T("Key"), _T("Application"), _T("Type"), _T("Share")])
LV.SetFont("s10")
LV.Opt("+LV0x10020")                          ; LVS_EX_DOUBLEBUFFER (no flicker on repaint) + full-row select (a row can be picked / dragged anywhere)
for i, w in hdrW
    LV.ModifyCol(i, w)
LV.OnNotify(-12, OnLvDraw)                   ; custom draw: themed selection, no dotted focus rectangle
SendMessage(0x127, 0x10001, 0, LV.Hwnd)      ; WM_CHANGEUISTATE: hide focus rectangles
bAdd := AddBtn(Main, "x10 y+14 w130 h36", _T("Add"), (*) => EditMacro(0), "btnprimary")
bCopy := AddBtn(Main, "x+8 yp w130 h36", _T("Copy"), OnCopyBtn)
bEdit := AddBtn(Main, "x+8 yp w130 h36", _T("Edit"), OnEditBtn)
bDel := AddBtn(Main, "x+8 yp w130 h36", _T("Delete"), OnDelBtn, "btndanger")
bExport := AddBtn(Main, "x+8 yp w130 h36", _T("Export..."), OnExportBtn)
bImport := AddBtn(Main, "x+8 yp w130 h36", _T("Import..."), OnImportBtn)
bUp := AddBtn(Main, "x10 y+8 w130 h36", _T("Move up"), (*) => MoveRow(-1))
bDown := AddBtn(Main, "x+8 yp w130 h36", _T("Move down"), (*) => MoveRow(1))
bExpAll := AddBtn(Main, "x+8 yp w150 h36", _T("Export all..."), OnExportAll)
MKst := Map("key", MasterKey)
bMKey := AddBtn(Main, "x+8 yp w386 h36", KeyLabel(_T("All macros toggle key:") "  ", MKst["key"]), (*) => CaptureKey(bMKey, MKst, "key", true, _T("All macros toggle key:") "  ", OnMasterKey))
AddHint(Main, "x10 y+16 w620", _T("Tick a macro to turn it on. Double-click a row to edit. Drag over rows (or Ctrl / Shift+click) to select several. Click a column header to sort. Drop .ahk files onto the window to import them; drag selected macros out of the list (desktop, folder, chat) to export them. Closing the window keeps it running in the tray (right-click the icon → Exit)."))
bBackup := AddBtn(Main, "x645 yp w90 h28", _T("Backup..."), OnBackupBtn, "btnghost")
bUninst := AddBtn(Main, "x740 yp w90 h28", _T("Uninstall"), (*) => UninstallApp(), "btnghost")
verTxt := AddHint(Main, "x740 y+4 w90 Center", "v" AppVersion)

LV.OnEvent("ItemCheck", OnCheck)
OnMessage(0x201, OnLvLDown)
OnMessage(0x201, ConqLDown)          ; drag the conquest overlay while its preview is on
OnMessage(0x203, OnLvLDown)                ; mouse down on the list: drag over rows = select, drag out = export
DllCall("ole32\OleInitialize", "Ptr", 0)
LV.OnEvent("DoubleClick", OnDouble)
Main.OnEvent("Close", OnMainClose)
Main.OnEvent("DropFiles", OnDropFiles)
; the app runs elevated: allow drops from the (non-elevated) Explorer (WM_DROPFILES, WM_COPYDATA, WM_COPYGLOBALDATA)
for msg in [0x233, 0x4A, 0x49]
    DllCall("ChangeWindowMessageFilterEx", "Ptr", Main.Hwnd, "UInt", msg, "UInt", 1, "Ptr", 0)

A_TrayMenu.Delete()
A_TrayMenu.Add(_T("Open window"), (*) => (Main.Show(), AutoCheck(120000)))
A_TrayMenu.Add(_T("Check for updates..."), OnUpdIcon)
A_TrayMenu.Add(_T("Check for updates at start"), ToggleAutoUpd)
if AutoUpd
    A_TrayMenu.Check(_T("Check for updates at start"))
OvMenu := OverlayMenu()
ConqMenuObj := ConqMenu()
A_TrayMenu.Add(_T("Uninstall..."), (*) => UninstallApp())
A_TrayMenu.Add(_T("Exit"), (*) => ExitApp())
A_TrayMenu.Default := _T("Open window")
DarkMenus(DarkOn)
OnExit(ExitHandler)

Refresh()
Apply()
ApplyTheme(Main)
SetTimer(HoverTick, 40)
SetTimer(ModWatch, 250)              ; un-sticks Ctrl / Alt / Shift / Win that Windows still thinks are held
ModHookStart()                       ; ... except those another program holds on purpose
SetTimer(ScriptWatch, 1000)          ; a script macro whose script has finished is turned off
OverlayStart()                       ; the All macros switch over the game
ConquestStart()                      ; timers of the territory war over the game
try Hotkey("~*RAlt up", AltGrUp)     ; AltGr released: make sure its Ctrl is released too
OnMessage(0x18, OnMainShown)         ; WM_SHOWWINDOW: repaint the list when the window appears
OnMessage(0x3, LibFollow)            ; WM_MOVE: the library panel moves with the main window
Main.Show()
FitCols()                            ; (now that the window has its size: the last column fits, no horizontal scroll bar)
SetTimer(RedrawList, -300)
SetTimer(() => AutoCheck(), -4000)
SetTimer(() => LibCheckUpdates(true), -8000)   ; new versions of macros downloaded from Macro Hub (also when the
SetTimer(() => LibCheckUpdates(true), 900000)   ; window is opened and when Macro Hub is opened)
SetTimer(AutoCheck, 60000)         ; background check (at most every 2 minutes, see AutoCheck)
return
