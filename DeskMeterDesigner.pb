; DeskMeter Designer - draws your own interfaces for DeskMeter. What you see is painted by the same module as on the desktop.
; Author: ZebnClaude
;
;   Left: click an item or drag it onto the canvas; below it the layers, the topmost first. Right: the properties.
;   Canvas: Ctrl+click = select several, Alt+click = the item below, drag on the background = frame, wheel = zoom, space+drag = move the view
;           arrows = 1 unit, with Shift 10, Shift while resizing = same proportions, Ctrl while dragging = no snapping
;   Pictures can be dropped onto the canvas from the Explorer. They are copied into the folder "Skins\images".
;   /test file   writes the result of the self-test, and ends       /shot file.png [design]   saves a picture of the window, and ends
EnableExplicit
CompilerIf #PB_Compiler_Thread = 0
  CompilerError "Please turn on 'Create threadsafe executable' in the compiler options."
CompilerEndIf
XIncludeFile "AsmUI/AsmUI.pbi"
XIncludeFile "Hardware.pbi"
XIncludeFile "Skin.pbi"
UsePNGImageEncoder()
UseModule SKIN

#App = "DeskMeter Designer"
#Left = 216
#Right = 330
#Bar = 48
#Foot = 26
#Tile = 62 ; height of a tile on the left
#Snap = 6
#History = 200
Enumeration #PB_Event_FirstCustomValue + 100
  #Ev_Selected ; other items are selected: new properties
  #Ev_Changed ; the design has changed: layers, title
  #Ev_Place ; only positions have changed
  #Ev_Text ; double-click: edit the text
  #Ev_Values
EndEnumeration
Enumeration 1 ; shortcuts
  #S_Save
  #S_Open
  #S_New
  #S_SaveAs
EndEnumeration
Enumeration ; what the mouse does
  #Do_Nothing
  #Do_Move
  #Do_Size
  #Do_Frame
  #Do_Pan
EndEnumeration

Structure CTL ; a control among the properties
  key.l
  part.l ; 0 = the value itself, 1 = colour field, 2 = opacity, 3 = choose a file, 4 = insert a value, 5 = swatch
  kind.l
EndStructure
Structure AREA
  x.d
  y.d
  w.d
  h.d
EndStructure

Global doc.DOC, folder$ = GetPathPart(ProgramFilename()) + "Skins\"
Global Dim selected.b(#MaxItems + 1)
Global Dim history$(#History), histPos = -1, histLast = -1, histTag$, histTime.q, saved$
Global view, canvas, palette, layers, inspector, editor, status, inspectorTop
Global bNew, bOpen, bSave, bSaveAs, bUndo, bRedo, bArrange, bJson, bShow, sGrid, sLive, zoomLabel, bFit, layerLabel, bUp, bDown, bCopy, bDelete
Global menuOpen, menuArrange, menuContext
Global NewMap openItem$() ; menu item -> file
Global NewMap command$() ; menu item or button -> command
Global NewMap ctl.CTL()
Global scale.f = 1, panX.f, panY.f, fit = #True, grid, json, live, started, demoSecond = 141, statusError, testing, showTill.q
Global doing, handle, downX.f, downY.f, moved, guideX.f = -1e9, guideY.f = -1e9, frameX.f, frameY.f, bounds.AREA, space
Global Dim start.AREA(#MaxItems + 1)
Global paletteHover = -1, paletteDown = -1
Global Dim sample.DOC(#Types)
Global NewList fontNames$()
Global failed, tests, report$

; --- Helpers ---

Procedure Items() : ProcedureReturn ListSize(doc\item()) : EndProcedure
Procedure ItemAt(index) : ProcedureReturn SelectElement(doc\item(), index) : EndProcedure ; -> *ITEM
Procedure SelCount() : Protected i, n : For i = 1 To Items() - 1 : n + selected(i) : Next : ProcedureReturn n : EndProcedure
Procedure SelFirst() : Protected i : For i = 1 To Items() - 1 : If selected(i) : ProcedureReturn i : EndIf : Next : EndProcedure ; 0 = the canvas
Procedure SelectNone() : Protected i : For i = 0 To #MaxItems : selected(i) = 0 : Next : EndProcedure
Procedure SelectOnly(index) : SelectNone() : If index > 0 : selected(index) = 1 : EndIf : EndProcedure
Procedure Down(key) : ProcedureReturn Bool(GetKeyState_(key) & $8000) : EndProcedure

Procedure Say(text$, isError = #False)
  statusError = isError
  If AUI::ControlGetText(status) <> text$ : AUI::ControlSetText(status, text$) : EndIf
  AUI::CustomRedraw(status)
EndProcedure

Procedure.s LayerName(*i.ITEM)
  Protected text$ = type(*i\type)\label$
  If *i\type = #T_Canvas : ProcedureReturn "Canvas" : EndIf
  If type(*i\type)\has[#K_Text] : text$ = ReplaceString(*i\s$[#K_Text], #LF$, " ")
  ElseIf *i\type = #T_Image : text$ + "  " + GetFilePart(ReplaceString(*i\s$[#K_Image], "/", "\"))
  ElseIf type(*i\type)\has[#K_Value] : text$ + "  " + *i\s$[#K_Value]
  ElseIf *i\type = #T_List : text$ + "  " + *i\s$[#K_List] : EndIf
  ProcedureReturn text$
EndProcedure

Procedure UpdateTitle()
  Protected name$ = GetFilePart(doc\file$, #PB_FileSystem_NoExtension)
  If name$ = "" : name$ = "new design" : EndIf
  If histPos >= 0 And history$(histPos) <> saved$ : name$ + " *" : EndIf
  SetWindowTitle(0, name$ + " - " + #App)
  AUI::ControlEnable(bUndo, Bool(histPos > 0)) : AUI::ControlEnable(bRedo, Bool(histPos < histLast))
EndProcedure

Procedure UpdateLayers()
  Protected i, n = Items(), row = -1, count = AUI::ListCount(layers), text$
  For i = n - 1 To 0 Step -1
    text$ = LayerName(ItemAt(i))
    If n - 1 - i < count : If AUI::ListGetText(layers, n - 1 - i) <> text$ : AUI::ListSetText(layers, n - 1 - i, text$) : EndIf : Else : AUI::ListAdd(layers, text$) : EndIf
  Next
  While AUI::ListCount(layers) > n : AUI::ListRemove(layers, AUI::ListCount(layers) - 1) : Wend
  If SelCount() <= 1 : row = n - 1 - SelFirst() : EndIf
  If AUI::ControlGetValue(layers) <> row : AUI::ControlSetValue(layers, row) : EndIf
  AUI::ControlEnable(bUp, Bool(SelCount() > 0)) : AUI::ControlEnable(bDown, Bool(SelCount() > 0)) : AUI::ControlEnable(bCopy, Bool(SelCount() > 0)) : AUI::ControlEnable(bDelete, Bool(SelCount() > 0))
EndProcedure

; --- History: every step is the whole design as text, that is small and cannot forget anything ---

Procedure Remember(tag$ = "") ; after a change. The same tag within a moment is one step, for example typing in a field
  Protected text$ = Text(@doc), i
  If histPos >= 0 And history$(histPos) = text$ : ProcedureReturn : EndIf
  If tag$ And tag$ = histTag$ And ElapsedMilliseconds() - histTime < 1200 And histPos > 0
    history$(histPos) = text$
  Else
    If histPos = #History : For i = 1 To #History : history$(i - 1) = history$(i) : Next : histPos - 1 : EndIf
    histPos + 1 : history$(histPos) = text$
  EndIf
  histLast = histPos : histTag$ = tag$ : histTime = ElapsedMilliseconds()
  PostEvent(#Ev_Changed)
EndProcedure

Procedure Step_(direction)
  Protected count = Items()
  If histPos + direction < 0 Or histPos + direction > histLast : ProcedureReturn : EndIf
  histPos + direction : histTag$ = "" : Parse(@doc, history$(histPos))
  If Items() <> count : SelectNone() : EndIf ; otherwise go on with the same items
  AUI::CustomRedraw(canvas) : PostEvent(#Ev_Selected) : PostEvent(#Ev_Changed)
EndProcedure

Procedure Begin() ; a design was loaded or created
  histPos = -1 : histLast = -1 : histTag$ = "" : saved$ = Text(@doc) : Remember()
  SelectNone() : fit = #True : AUI::CustomRedraw(canvas) : PostEvent(#Ev_Selected) : PostEvent(#Ev_Changed)
EndProcedure

; --- Canvas: units of the design <-> units of the control ---

Procedure Fit_(X.f, Y.f)
  Protected *c.ITEM = ItemAt(0), before.f = scale
  If fit
    scale = (X - 48) / *c\n[#K_W] : If (Y - 48) / *c\n[#K_H] < scale : scale = (Y - 48) / *c\n[#K_H] : EndIf
    If scale > 2 : scale = 2 : ElseIf scale < 0.05 : scale = 0.05 : EndIf
    panX = Round((X - *c\n[#K_W] * scale) / 2, #PB_Round_Nearest) : panY = Round((Y - *c\n[#K_H] * scale) / 2, #PB_Round_Nearest)
    If scale <> before : PostEvent(#Ev_Place) : EndIf ; the zoom is shown
  EndIf
EndProcedure

Procedure Around(*area.AREA) ; the frame around all selected items
  Protected i, *i.ITEM, first = #True, x2.d, y2.d
  For i = 1 To Items() - 1
    If selected(i) = 0 : Continue : EndIf
    *i = ItemAt(i)
    If first : *area\x = *i\n[#K_X] : *area\y = *i\n[#K_Y] : x2 = *i\n[#K_X] + *i\n[#K_W] : y2 = *i\n[#K_Y] + *i\n[#K_H] : first = #False
    Else
      If *i\n[#K_X] < *area\x : *area\x = *i\n[#K_X] : EndIf : If *i\n[#K_Y] < *area\y : *area\y = *i\n[#K_Y] : EndIf
      If *i\n[#K_X] + *i\n[#K_W] > x2 : x2 = *i\n[#K_X] + *i\n[#K_W] : EndIf : If *i\n[#K_Y] + *i\n[#K_H] > y2 : y2 = *i\n[#K_Y] + *i\n[#K_H] : EndIf
    EndIf
  Next
  *area\w = x2 - *area\x : *area\h = y2 - *area\y
  ProcedureReturn Bool(first = #False)
EndProcedure

Procedure Hit(x.f, y.f, below = #False) ; the topmost item here, 0 = the canvas, -1 = outside. below = the next one under the selected one
  Protected i, *i.ITEM, from = Items() - 1
  If below And SelCount() = 1 : from = SelFirst() - 1 : EndIf
  For i = from To 1 Step -1
    *i = ItemAt(i)
    If x >= *i\n[#K_X] And y >= *i\n[#K_Y] And x < *i\n[#K_X] + *i\n[#K_W] And y < *i\n[#K_Y] + *i\n[#K_H] : ProcedureReturn i : EndIf
  Next
  *i = ItemAt(0) : If x >= 0 And y >= 0 And x < *i\n[#K_W] And y < *i\n[#K_H] : ProcedureReturn 0 : EndIf
  ProcedureReturn -1
EndProcedure

Procedure Handle_(x.f, y.f) ; 1 to 8 clockwise from the top left corner, 0 = none. x, y in units of the control
  Protected a.AREA, k, hx.f, hy.f
  If SelCount() <> 1 : ProcedureReturn 0 : EndIf
  Around(@a)
  For k = 1 To 8
    hx = panX + (a\x + a\w * Val(StringField("0,1,2,2,2,1,0,0", k, ",")) / 2) * scale : hy = panY + (a\y + a\h * Val(StringField("0,0,0,1,2,2,2,1", k, ",")) / 2) * scale
    If Abs(x - hx) <= 6 And Abs(y - hy) <= 6 : ProcedureReturn k : EndIf
  Next
EndProcedure

Procedure SetPlace(index, x.d, y.d, w.d, h.d)
  Protected *i.ITEM = ItemAt(index)
  Set(*i, #K_X, StrD(x, 1)) : Set(*i, #K_Y, StrD(y, 1)) : Set(*i, #K_W, StrD(w, 1)) : Set(*i, #K_H, StrD(h, 1))
EndProcedure

Procedure.d Attract(value.d, target.d, *best.Double, *guide.Float) ; remembers the smallest correction
  If Abs(target - value) < Abs(*best\d) : *best\d = target - value : *guide\f = target : EndIf
EndProcedure

Procedure SnapTo(left.d, middle.d, right.d, horizontal, *move.Double) ; edges and centres of the canvas and of the other items
  Protected i, k, *i.ITEM, best.d = #Snap / scale, guide.f = -1e9, a.d, b.d, limit.d = best, value.d, *c.ITEM = ItemAt(0)
  For i = 0 To Items() - 1
    If i And selected(i) : Continue : EndIf
    *i = ItemAt(i)
    If horizontal : a = *i\n[#K_X] : b = *i\n[#K_W] : Else : a = *i\n[#K_Y] : b = *i\n[#K_H] : EndIf
    If i = 0 : a = 0 : EndIf
    For k = 0 To 2
      If k = 0 : value = left : ElseIf k = 1 : value = middle : Else : value = right : EndIf
      If value < -1e8 : Continue : EndIf
      Attract(value, a, @best, @guide) : Attract(value, a + b, @best, @guide) : Attract(value, a + b / 2, @best, @guide)
    Next
  Next
  If guide > -1e8 : *move\d = best
  ElseIf grid
    value = left : If value < -1e8 : value = right : EndIf
    *move\d = Round(value / 5, #PB_Round_Nearest) * 5 - value
  Else : *move\d = 0 : EndIf
  If horizontal : guideX = guide : Else : guideY = guide : EndIf
EndProcedure

Procedure MoveSelection(dx.d, dy.d, free)
  Protected i, mx.d, my.d, *i.ITEM
  guideX = -1e9 : guideY = -1e9
  If free = 0
    SnapTo(bounds\x + dx, bounds\x + dx + bounds\w / 2, bounds\x + dx + bounds\w, #True, @mx) : SnapTo(bounds\y + dy, bounds\y + dy + bounds\h / 2, bounds\y + dy + bounds\h, #False, @my)
  EndIf
  For i = 1 To Items() - 1 : If selected(i) : SetPlace(i, Round((start(i)\x + dx + mx) * 2, #PB_Round_Nearest) / 2, Round((start(i)\y + dy + my) * 2, #PB_Round_Nearest) / 2, start(i)\w, start(i)\h) : EndIf : Next
EndProcedure

Procedure SizeSelection(dx.d, dy.d, free, proportional)
  Protected i = SelFirst(), left = Bool(handle = 1 Or handle = 7 Or handle = 8), right = Bool(handle >= 3 And handle <= 5), top = Bool(handle <= 3), bottom = Bool(handle >= 5 And handle <= 7), move.d
  Protected x.d = start(i)\x, y.d = start(i)\y, w.d = start(i)\w, h.d = start(i)\h, factor.d
  guideX = -1e9 : guideY = -1e9
  If left : If free = 0 : SnapTo(x + dx, -1e9, -1e9, #True, @move) : dx + move : EndIf : x + dx : w - dx : EndIf
  If right : If free = 0 : SnapTo(-1e9, -1e9, x + w + dx, #True, @move) : dx + move : EndIf : w + dx : EndIf
  If top : If free = 0 : SnapTo(y + dy, -1e9, -1e9, #False, @move) : dy + move : EndIf : y + dy : h - dy : EndIf
  If bottom : If free = 0 : SnapTo(-1e9, -1e9, y + h + dy, #False, @move) : dy + move : EndIf : h + dy : EndIf
  If proportional And start(i)\w > 0 And start(i)\h > 0
    If (left Or right) And (Not (top Or bottom) Or w / start(i)\w > h / start(i)\h) : factor = w / start(i)\w : Else : factor = h / start(i)\h : EndIf
    w = start(i)\w * factor : h = start(i)\h * factor
    If left : x = start(i)\x + start(i)\w - w : EndIf
    If top : y = start(i)\y + start(i)\h - h : EndIf
  EndIf
  If w < 2 : If left : x = start(i)\x + start(i)\w - 2 : EndIf : w = 2 : EndIf
  If h < 2 : If top : y = start(i)\y + start(i)\h - 2 : EndIf : h = 2 : EndIf
  SetPlace(i, x, y, w, h)
EndProcedure

Procedure ZoomAt(x.f, y.f, factor.f)
  Protected before.f = scale, *c.ITEM = ItemAt(0), w.f = AUI::ControlGetWidth(canvas), h.f = AUI::ControlGetHeight(canvas)
  scale * factor : If scale < 0.1 : scale = 0.1 : ElseIf scale > 8 : scale = 8 : EndIf
  panX = x - (x - panX) * scale / before : panY = y - (y - panY) * scale / before : fit = #False
  If *c\n[#K_W] * scale <= w : panX = Round((w - *c\n[#K_W] * scale) / 2, #PB_Round_Nearest) : EndIf ; a design that is smaller than the view stays in its centre
  If *c\n[#K_H] * scale <= h : panY = Round((h - *c\n[#K_H] * scale) / 2, #PB_Round_Nearest) : EndIf
EndProcedure

; --- Commands ---

Procedure.s SelectionText() ; the selected items as a small design
  Protected part.DOC, i, *i.ITEM, *new.ITEM
  If SelCount() = 0 : ProcedureReturn "" : EndIf
  *i = ItemAt(0) : *new = Clear(@part) : CopyStructure(*i, *new, ITEM)
  For i = 1 To Items() - 1 : If selected(i) : *i = ItemAt(i) : *new = Add(@part, *i\type) : CopyStructure(*i, *new, ITEM) : EndIf : Next
  ProcedureReturn Text(@part)
EndProcedure

Procedure CopySelection() : If SelCount() : SetClipboardText(SelectionText()) : Say(Str(SelCount()) + " copied") : EndIf : EndProcedure

Procedure InsertItems(json$, offset.d) ; also from another design, or written by hand
  Protected part.DOC, *i.ITEM, *new.ITEM, n
  If Parse(@part, json$) = 0 Or ListSize(part\item()) < 2 : ProcedureReturn #False : EndIf
  SelectNone()
  ForEach part\item()
    If ListIndex(part\item()) = 0 Or Items() > #MaxItems : Continue : EndIf
    *i = @part\item() : *new = Add(@doc, *i\type) : CopyStructure(*i, *new, ITEM) : n = Items() - 1
    SetPlace(n, *new\n[#K_X] + offset, *new\n[#K_Y] + offset, *new\n[#K_W], *new\n[#K_H]) : selected(n) = 1
  Next
  ProcedureReturn #True
EndProcedure

Procedure DeleteSelection()
  Protected i
  For i = Items() - 1 To 1 Step -1 : If selected(i) : ItemAt(i) : DeleteElement(doc\item()) : EndIf : Next
  SelectNone()
EndProcedure

Procedure Reorder(way) ; 1 = forward, -1 = backward, 2 = to the front, -2 = to the back
  Protected i, n = Items(), changed, k, rounds = 1
  If Abs(way) = 2 : rounds = n : EndIf
  For k = 1 To rounds
    changed = #False
    If way > 0
      For i = n - 2 To 1 Step -1 : If selected(i) And selected(i + 1) = 0 : SwapElements(doc\item(), ItemAt(i), ItemAt(i + 1)) : Swap selected(i), selected(i + 1) : changed = #True : EndIf : Next
    Else
      For i = 2 To n - 1 : If selected(i) And selected(i - 1) = 0 : SwapElements(doc\item(), ItemAt(i), ItemAt(i - 1)) : Swap selected(i), selected(i - 1) : changed = #True : EndIf : Next
    EndIf
    If changed = 0 : Break : EndIf
  Next
EndProcedure

Procedure AlignTo(way$) ; one item on the canvas, several among themselves
  Protected a.AREA, i, *i.ITEM, *c.ITEM = ItemAt(0), x.d, y.d, n = SelCount(), total.d, at.d, best, k
  If n = 0 : ProcedureReturn : EndIf
  If n = 1 : a\w = *c\n[#K_W] : a\h = *c\n[#K_H] : Else : Around(@a) : EndIf
  If way$ = "spread x" Or way$ = "spread y" ; equal gaps
    Protected key = #K_X, size = #K_W, done.d = -1e9 : If way$ = "spread y" : key = #K_Y : size = #K_H : EndIf
    If n < 3 : Say("Select three or more items to distribute them", #True) : ProcedureReturn : EndIf
    For i = 1 To Items() - 1 : If selected(i) : *i = ItemAt(i) : total + *i\n[size] : EndIf : Next
    If key = #K_X : total = (a\w - total) / (n - 1) : at = a\x : Else : total = (a\h - total) / (n - 1) : at = a\y : EndIf
    Protected Dim used.b(Items())
    For k = 1 To n
      best = 0
      For i = 1 To Items() - 1 : *i = ItemAt(i) : If selected(i) And used(i) = 0 : If best = 0 : best = i : done = *i\n[key] : ElseIf *i\n[key] < done : best = i : done = *i\n[key] : EndIf : EndIf : Next
      *i = ItemAt(best) : used(best) = 1 : Set(*i, key, StrD(at, 1)) : at + *i\n[size] + total
    Next
    ProcedureReturn
  EndIf
  For i = 1 To Items() - 1
    If selected(i) = 0 : Continue : EndIf
    *i = ItemAt(i) : x = *i\n[#K_X] : y = *i\n[#K_Y]
    Select way$
      Case "left" : x = a\x
      Case "center" : x = a\x + (a\w - *i\n[#K_W]) / 2
      Case "right" : x = a\x + a\w - *i\n[#K_W]
      Case "top" : y = a\y
      Case "middle" : y = a\y + (a\h - *i\n[#K_H]) / 2
      Case "bottom" : y = a\y + a\h - *i\n[#K_H]
    EndSelect
    SetPlace(i, x, y, *i\n[#K_W], *i\n[#K_H])
  Next
EndProcedure

Procedure.s ImportPicture(path$) ; copies it beside the designs, so the design can be passed on with it. Returns the name for the file
  Protected name$ = GetFilePart(path$), target$ = folder$ + "images\" + name$, n = 1
  If LCase(Left(path$, Len(folder$))) = LCase(folder$) : ProcedureReturn ReplaceString(Mid(path$, Len(folder$) + 1), "\", "/") : EndIf
  If FindString("png,jpg,jpeg,bmp", LCase(GetExtensionPart(path$))) = 0 : Say("Only PNG, JPEG and BMP can be used: " + name$, #True) : ProcedureReturn "" : EndIf
  CreateDirectory(folder$ + "images")
  While FileSize(target$) >= 0 ; the same picture is used again, another one with this name gets a number
    If FileSize(target$) = FileSize(path$) And FileFingerprint(target$, #PB_Cipher_MD5) = FileFingerprint(path$, #PB_Cipher_MD5) : Break : EndIf
    n + 1 : target$ = folder$ + "images\" + GetFilePart(name$, #PB_FileSystem_NoExtension) + " " + Str(n) + "." + GetExtensionPart(name$)
  Wend
  If FileSize(target$) < 0 And CopyFile(path$, target$) = 0 : Say("The picture could not be copied to " + target$, #True) : ProcedureReturn "" : EndIf
  ProcedureReturn "images/" + GetFilePart(target$)
EndProcedure

Procedure AddAt(type, x.d, y.d) ; x, y = centre
  Protected *i.ITEM
  If Items() > #MaxItems : Say("A design can have " + Str(#MaxItems) + " items at most", #True) : ProcedureReturn 0 : EndIf
  *i = Add(@doc, type) : SelectOnly(Items() - 1)
  SetPlace(Items() - 1, Round(x - *i\n[#K_W] / 2, #PB_Round_Nearest), Round(y - *i\n[#K_H] / 2, #PB_Round_Nearest), *i\n[#K_W], *i\n[#K_H])
  ProcedureReturn *i
EndProcedure

Procedure AddPicture(path$, x.d, y.d)
  Protected name$ = ImportPicture(path$), image, *i.ITEM, w.d, h.d, *c.ITEM
  If name$ = "" : ProcedureReturn : EndIf
  image = LoadImage(#PB_Any, FilePath(name$)) : If image = 0 : Say("This picture cannot be read: " + GetFilePart(path$), #True) : ProcedureReturn : EndIf
  w = ImageWidth(image) : h = ImageHeight(image) : FreeImage(image) : *c = ItemAt(0)
  If w > *c\n[#K_W] : h * *c\n[#K_W] / w : w = *c\n[#K_W] : EndIf
  If h > *c\n[#K_H] : w * *c\n[#K_H] / h : h = *c\n[#K_H] : EndIf
  *i = AddAt(#T_Image, x, y) : Set(*i, #K_Image, name$) : SetPlace(Items() - 1, Round(x - w / 2, #PB_Round_Nearest), Round(y - h / 2, #PB_Round_Nearest), Round(w, #PB_Round_Nearest), Round(h, #PB_Round_Nearest))
  Say("Right button > Make it the background, if this picture shall lie under everything")
EndProcedure

Procedure MakeBackground()
  Protected *i.ITEM = ItemAt(SelFirst()), name$
  If SelCount() <> 1 Or *i\type <> #T_Image : Say("Select one picture first", #True) : ProcedureReturn : EndIf
  name$ = *i\s$[#K_Image] : DeleteSelection() : Set(ItemAt(0), #K_Image, name$)
EndProcedure

Declare SaveDesign(asNew)
Procedure MaySwitch() ; unsaved changes?
  Protected answer
  If histPos < 0 Or history$(histPos) = saved$ : ProcedureReturn #True : EndIf
  answer = MessageRequester(#App, "Save the changes first?", #PB_MessageRequester_YesNoCancel | #PB_MessageRequester_Info)
  If answer = #PB_MessageRequester_Yes : ProcedureReturn SaveDesign(#False) : EndIf ; not saved: stay here
  ProcedureReturn Bool(answer = #PB_MessageRequester_No)
EndProcedure

Procedure OpenDesign(file$)
  If Load(@doc, file$) = 0 : Say(GetFilePart(file$) + ": " + error$, #True) : ProcedureReturn #False : EndIf
  Begin() : Say(GetFilePart(file$) + ", " + Str(Items() - 1) + " items")
  ProcedureReturn #True
EndProcedure

Procedure SaveDesign(asNew)
  Protected file$ = doc\file$, *c.ITEM = ItemAt(0), name$, i
  If file$ = "" Or asNew
    name$ = *c\s$[#K_Name] : For i = 1 To 9 : name$ = ReplaceString(name$, Mid("\/:*?<>|" + #DQUOTE$, i, 1), "") : Next
    file$ = SaveFileRequester("Save the design", folder$ + name$ + ".json", "Designs|*.json", 0)
    If file$ = "" : ProcedureReturn #False : EndIf
    If LCase(GetExtensionPart(file$)) <> "json" : file$ + ".json" : EndIf
    If LCase(file$) <> LCase(doc\file$) And FileSize(file$) >= 0
      If MessageRequester(#App, GetFilePart(file$) + " exists already. Replace it?", #PB_MessageRequester_YesNo | #PB_MessageRequester_Warning) <> #PB_MessageRequester_Yes : ProcedureReturn #False : EndIf
    EndIf
    If *c\s$[#K_Name] = "My design" Or asNew : Set(*c, #K_Name, GetFilePart(file$, #PB_FileSystem_NoExtension)) : Remember() : PostEvent(#Ev_Selected) : EndIf
  EndIf
  If Save(@doc, file$) = 0 : Say(error$ + ": " + file$, #True) : ProcedureReturn #False : EndIf
  saved$ = Text(@doc) : UpdateTitle() : Say("Saved: " + file$)
  ProcedureReturn #True
EndProcedure

Procedure ShowOnDesktop()
  Protected path$ = GetPathPart(ProgramFilename()), file, mutex, code
  If SaveDesign(#False) = 0 : ProcedureReturn : EndIf
  If LCase(GetPathPart(doc\file$)) <> LCase(folder$) : Say("DeskMeter only shows designs from " + folder$, #True) : ProcedureReturn : EndIf
  file = CreateFile(#PB_Any, path$ + "Show.txt") : If file : WriteString(file, GetFilePart(doc\file$), #PB_UTF8) : CloseFile(file) : EndIf
  mutex = OpenMutex_(#SYNCHRONIZE, #False, "DeskMeter_ZebnClaude") : code = GetLastError_()
  showTill = ElapsedMilliseconds() + 5000
  If mutex : CloseHandle_(mutex)
  ElseIf code = #ERROR_FILE_NOT_FOUND
    If RunProgram(path$ + "DeskMeter.exe", "", path$) = 0 : Say("DeskMeter.exe is not beside the designer", #True) : showTill = 0 : DeleteFile(path$ + "Show.txt") : ProcedureReturn : EndIf
    showTill + 15000 ; it has to start first
  EndIf
  Say("Waiting for DeskMeter …")
EndProcedure

Procedure CheckShown() ; DeskMeter deletes Show.txt when it has read it
  Protected show$ = GetPathPart(ProgramFilename()) + "Show.txt"
  If showTill = 0 : ProcedureReturn : EndIf
  If FileSize(show$) < 0 : showTill = 0 : Say("DeskMeter shows it now. Every time you save, the desktop follows.")
  ElseIf ElapsedMilliseconds() > showTill
    showTill = 0 : DeleteFile(show$) : Say("DeskMeter does not answer. Is it running from another folder? Exit it there, then try again.", #True)
  EndIf
EndProcedure

Procedure SetJson(on)
  json = on
  If on : AUI::ControlSetText(editor, ReplaceString(Text(@doc), #CRLF$, #LF$)) : AUI::ControlSetText(bJson, "Design") : Else : AUI::ControlSetText(bJson, "JSON") : EndIf
  AUI::ControlShow(editor, on) : AUI::ControlShow(canvas, Bool(on = 0))
  If on : AUI::ControlFocus(editor) : Say("Every valid change is taken over at once") : Else : AUI::ControlFocus(canvas) : Say("") : EndIf
EndProcedure

Procedure SetLive(on)
  Protected i, k
  If Bool(on) = Bool(live) : ProcedureReturn : EndIf
  live = on
  If on = 0
    HW::pause = #True : HW::Lock() : HW::KeepValues() : Demo(demoSecond) : HW::Unlock()
    Say("Invented values, so every gauge has something to show") : ProcedureReturn
  EndIf
  HW::Lock()
  For i = 0 To ArraySize(HW::history(), 1) : For k = 0 To HW::#Points - 1 : HW::history(i, k) = -1 : Next : Next
  For i = 0 To HW::#TopVram : HW::topCount(i) = 0 : Next
  ClearList(HW::drive())
  HW::RestoreValues() ; names and sizes are only read once, so they were kept
  HW::Unlock()
  HW::pause = #False
  If started = 0 : started = #True : HW::Start(0) : EndIf
  Say("The values of this PC")
EndProcedure
Procedure Command(name$)
  Protected change = #True, *c.ITEM = ItemAt(0)
  Select name$
    Case "undo" : Step_(-1) : change = #False
    Case "redo" : Step_(1) : change = #False
    Case "copy" : CopySelection() : change = #False
    Case "cut" : CopySelection() : DeleteSelection()
    Case "paste" : If InsertItems(GetClipboardText(), 12) = 0 : Say("There are no items of a design in the clipboard", #True) : change = #False : EndIf
    Case "duplicate"
      If SelCount() : InsertItems(SelectionText(), 12) : EndIf ; not through the clipboard, that belongs to the user
    Case "delete" : DeleteSelection()
    Case "all" : Protected i : For i = 1 To Items() - 1 : selected(i) = 1 : Next : change = #False
    Case "front" : Reorder(2)
    Case "forward" : Reorder(1)
    Case "backward" : Reorder(-1)
    Case "back" : Reorder(-2)
    Case "background" : MakeBackground()
    Case "fit" : fit = #True : change = #False
    Default : AlignTo(name$)
  EndSelect
  AUI::CustomRedraw(canvas) : PostEvent(#Ev_Selected)
  If change : Remember() : Else : PostEvent(#Ev_Changed) : EndIf
EndProcedure

; --- Canvas control ---

Procedure PaintCanvas(X.f, Y.f)
  Protected *c.ITEM, i, k, a.AREA, hx.f, hy.f, accent = AUI::ThemeGetColor(AUI::#Palette_Accent), px.f, py.f, w.f, h.f, size.f, text$, tw.f
  AUI::PaintBox(0, 0, X, Y, $FF1B1816, 0, 0)
  Fit_(X, Y) : *c = ItemAt(0) : w = *c\n[#K_W] * scale : h = *c\n[#K_H] * scale
  AUI::PaintClip(panX, panY, w, h) : AUI::PaintBox(panX, panY, w, h, $FF4A4642, 0, 0) ; chequers show where the design is transparent
  size = 10
  Protected x1 = -panX / size, y1 = -panY / size, column, row
  If x1 < 0 : x1 = 0 : EndIf : If y1 < 0 : y1 = 0 : EndIf
  If Alpha(*c\n[#K_Color]) < 255 Or *c\n[#K_Radius] > 0
    AUI::PathMove(panX, panY)
    For row = y1 To (Y - panY) / size : If row * size > h : Break : EndIf
      For column = x1 To (X - panX) / size : If column * size > w : Break : EndIf
        If (row + column) & 1 : AUI::PathMove(panX + column * size, panY + row * size) : AUI::PathLine(panX + column * size + size, panY + row * size) : AUI::PathLine(panX + column * size + size, panY + row * size + size) : AUI::PathLine(panX + column * size, panY + row * size + size) : AUI::PathClose() : EndIf
      Next
    Next
    AUI::PathFill($FF5C5854)
  EndIf
  AUI::PaintClip(0, 0, X, Y)
  HW::Lock() : Paint(@doc, panX, panY, scale, #True) : HW::Unlock()
  AUI::PaintClip(0, 0, X, Y)
  AUI::PaintBox(panX - 1, panY - 1, w + 2, h + 2, $50FFFFFF, 0, 1)
  If grid
    For i = 1 To *c\n[#K_W] / 20 : AUI::PaintLine(panX + i * 20 * scale, panY, panX + i * 20 * scale, panY + h, $18FFFFFF, 1) : Next
    For i = 1 To *c\n[#K_H] / 20 : AUI::PaintLine(panX, panY + i * 20 * scale, panX + w, panY + i * 20 * scale, $18FFFFFF, 1) : Next
  EndIf
  For i = 1 To Items() - 1
    If selected(i) = 0 : Continue : EndIf
    *c = ItemAt(i) : AUI::PaintBox(panX + *c\n[#K_X] * scale - 1, panY + *c\n[#K_Y] * scale - 1, *c\n[#K_W] * scale + 2, *c\n[#K_H] * scale + 2, accent, 0, 1.5)
  Next
  If doing = #Do_Move Or doing = #Do_Size
    If guideX > -1e8 : AUI::PaintLine(panX + guideX * scale, 0, panX + guideX * scale, Y, $FFB040FF, 1) : EndIf
    If guideY > -1e8 : AUI::PaintLine(0, panY + guideY * scale, X, panY + guideY * scale, $FFB040FF, 1) : EndIf
  EndIf
  If Around(@a)
    If SelCount() = 1
      For k = 1 To 8
        hx = panX + (a\x + a\w * Val(StringField("0,1,2,2,2,1,0,0", k, ",")) / 2) * scale : hy = panY + (a\y + a\h * Val(StringField("0,0,0,1,2,2,2,1", k, ",")) / 2) * scale
        AUI::PaintBox(hx - 4.5, hy - 4.5, 9, 9, $FFFFFFFF, 2, 0) : AUI::PaintBox(hx - 4.5, hy - 4.5, 9, 9, accent, 2, 1.5)
      Next
    EndIf
    If doing = #Do_Move : text$ = StrD(a\x, 0) + ", " + StrD(a\y, 0) : ElseIf doing = #Do_Size : text$ = StrD(a\w, 0) + " x " + StrD(a\h, 0) : EndIf
    If text$
      tw = AUI::PaintTextWidth(text$, 0, 11) + 14 : px = panX + (a\x + a\w / 2) * scale - tw / 2 : py = panY + (a\y + a\h) * scale + 12 : If py > Y - 24 : py = panY + a\y * scale - 32 : EndIf
      AUI::PaintBox(px, py, tw, 20, accent, 4, 0) : AUI::PaintText(px, py, tw, 20, text$, AUI::ThemeGetColor(AUI::#Palette_AccentText), AUI::#Text_Center, 11)
    EndIf
  EndIf
  If doing = #Do_Frame And moved
    px = downX : py = downY : w = frameX - downX : h = frameY - downY : If w < 0 : px + w : w = -w : EndIf : If h < 0 : py + h : h = -h : EndIf
    AUI::PaintBox(px, py, w, h, $30FFFFFF, 0, 0) : AUI::PaintBox(px, py, w, h, $C0FFFFFF, 0, 1)
  EndIf
EndProcedure

Procedure KeyPressed(key)
  Protected i, amount = 1, dx, dy, *i.ITEM, control = Down(#VK_CONTROL)
  If control
    Select key
      Case 'Z' : If Down(#VK_SHIFT) : Command("redo") : Else : Command("undo") : EndIf
      Case 'Y' : Command("redo")
      Case 'C' : Command("copy")
      Case 'X' : Command("cut")
      Case 'V' : Command("paste")
      Case 'D' : Command("duplicate")
      Case 'A' : Command("all")
      Case '0' : Command("fit")
    EndSelect
    ProcedureReturn
  EndIf
  If Down(#VK_SHIFT) : amount = 10 : EndIf
  Select key
    Case #VK_DELETE : Command("delete")
    Case #VK_ESCAPE : SelectNone() : AUI::CustomRedraw(canvas) : PostEvent(#Ev_Selected)
    Case #VK_PRIOR : Command("forward")
    Case #VK_NEXT : Command("backward")
    Case #VK_SPACE : space = #True : AUI::CustomSetCursor(canvas, AUI::#Cursor_Hand)
    Case #VK_LEFT : dx = -amount
    Case #VK_RIGHT : dx = amount
    Case #VK_UP : dy = -amount
    Case #VK_DOWN : dy = amount
  EndSelect
  If (dx Or dy) And SelCount()
    For i = 1 To Items() - 1 : If selected(i) : *i = ItemAt(i) : SetPlace(i, *i\n[#K_X] + dx, *i\n[#K_Y] + dy, *i\n[#K_W], *i\n[#K_H]) : EndIf : Next
    AUI::CustomRedraw(canvas) : Remember("arrows") : PostEvent(#Ev_Place)
  EndIf
EndProcedure

Procedure EndMouse(good)
  Protected i, *i.ITEM, x1.f, y1.f, x2.f, y2.f
  Select doing
    Case #Do_Move, #Do_Size
      If good = 0 And moved : For i = 1 To Items() - 1 : If selected(i) : SetPlace(i, start(i)\x, start(i)\y, start(i)\w, start(i)\h) : EndIf : Next : EndIf
      If moved : Remember() : PostEvent(#Ev_Place) : EndIf
    Case #Do_Frame
      If good And moved
        x1 = (downX - panX) / scale : x2 = (frameX - panX) / scale : y1 = (downY - panY) / scale : y2 = (frameY - panY) / scale : If x1 > x2 : Swap x1, x2 : EndIf : If y1 > y2 : Swap y1, y2 : EndIf
        For i = 1 To Items() - 1 : *i = ItemAt(i) : If *i\n[#K_X] >= x1 And *i\n[#K_Y] >= y1 And *i\n[#K_X] + *i\n[#K_W] <= x2 And *i\n[#K_Y] + *i\n[#K_H] <= y2 : selected(i) = 1 : EndIf : Next ; what lies in it completely
        PostEvent(#Ev_Selected)
      EndIf
  EndSelect
  doing = #Do_Nothing : guideX = -1e9 : guideY = -1e9 : AUI::CustomRedraw(canvas)
EndProcedure

Procedure.l CanvasProc(Control.i, *Info, Event.l, Value.l, X.f, Y.f)
  Protected i, k, *i.ITEM, dx.d, dy.d
  Select Event
    Case AUI::#Custom_Paint : PaintCanvas(X, Y)
    Case AUI::#Custom_MouseDown
      AUI::ControlFocus(Control) : downX = X : downY = Y : moved = #False : handle = Handle_(X, Y)
      If space : doing = #Do_Pan : fit = #False : ProcedureReturn 1 : EndIf
      If handle : doing = #Do_Size
      Else
        i = Hit((X - panX) / scale, (Y - panY) / scale, Down(#VK_MENU))
        If i > 0
          If Down(#VK_CONTROL) : selected(i) = 1 - selected(i) : ElseIf selected(i) = 0 : SelectOnly(i) : EndIf
          doing = #Do_Move
        Else : If Down(#VK_CONTROL) = 0 : SelectNone() : EndIf : doing = #Do_Frame : frameX = X : frameY = Y : EndIf
        PostEvent(#Ev_Selected)
      EndIf
      For i = 1 To Items() - 1 : *i = ItemAt(i) : start(i)\x = *i\n[#K_X] : start(i)\y = *i\n[#K_Y] : start(i)\w = *i\n[#K_W] : start(i)\h = *i\n[#K_H] : Next
      Around(@bounds) : AUI::CustomRedraw(Control)
      ProcedureReturn 1
    Case AUI::#Custom_MouseMove
      If Value And doing
        If moved = 0 And Abs(X - downX) < 3 And Abs(Y - downY) < 3 : ProcedureReturn 0 : EndIf
        dx = (X - downX) / scale : dy = (Y - downY) / scale
        If moved = 0 And doing = #Do_Move And SelCount() = 0 : doing = #Do_Nothing : ProcedureReturn 0 : EndIf
        moved = #True
        Select doing
          Case #Do_Move : MoveSelection(dx, dy, Down(#VK_CONTROL)) : PostEvent(#Ev_Place)
          Case #Do_Size : SizeSelection(dx, dy, Down(#VK_CONTROL), Down(#VK_SHIFT)) : PostEvent(#Ev_Place)
          Case #Do_Frame : frameX = X : frameY = Y
          Case #Do_Pan : panX + X - downX : panY + Y - downY : downX = X : downY = Y
        EndSelect
        AUI::CustomRedraw(Control)
      ElseIf space = 0
        k = Handle_(X, Y)
        If k = 2 Or k = 6 : AUI::CustomSetCursor(Control, AUI::#Cursor_SizeY) : ElseIf k = 4 Or k = 8 : AUI::CustomSetCursor(Control, AUI::#Cursor_SizeX) : ElseIf k : AUI::CustomSetCursorHandle(Control, LoadCursor_(0, 32642 + Bool(k = 3 Or k = 7)))
        ElseIf Hit((X - panX) / scale, (Y - panY) / scale) > 0 : AUI::CustomSetCursor(Control, AUI::#Cursor_Move) : Else : AUI::CustomSetCursor(Control, AUI::#Cursor_Arrow) : EndIf
      EndIf
    Case AUI::#Custom_MouseUp : EndMouse(#True)
    Case AUI::#Custom_MouseCancel : EndMouse(#False)
    Case AUI::#Custom_DoubleClick : If SelCount() = 1 : PostEvent(#Ev_Text) : EndIf
    Case AUI::#Custom_MouseWheel : ZoomAt(X, Y, Pow(1.15, Value / 120.0)) : AUI::CustomRedraw(Control) : PostEvent(#Ev_Place) : ProcedureReturn 1
    Case AUI::#Custom_KeyDown : KeyPressed(Value) : ProcedureReturn 1
    Case AUI::#Custom_KeyUp : If Value = #VK_SPACE : space = #False : AUI::CustomSetCursor(Control, AUI::#Cursor_Arrow) : EndIf
    Case AUI::#Custom_Menu
      If Value = 0 : i = Hit((X - panX) / scale, (Y - panY) / scale) : If i > 0 And selected(i) = 0 : SelectOnly(i) : AUI::CustomRedraw(Control) : PostEvent(#Ev_Selected) : EndIf : EndIf
      AUI::MenuShow(menuContext, Control)
  EndSelect
EndProcedure

; --- What can be added: every tile is a small design of its own ---

Procedure Samples()
  Protected t, *i.ITEM, *c.ITEM
  For t = 1 To #Types - 1
    *c = Clear(@sample(t)) : Set(*c, #K_W, "96") : Set(*c, #K_H, "44") : Set(*c, #K_Color, "none") : *i = Add(@sample(t), t)
    Set(*i, #K_X, "8") : Set(*i, #K_Y, "6") : Set(*i, #K_W, "80") : Set(*i, #K_H, "32")
    Select t
      Case #T_Text : Set(*i, #K_Text, "Abc {cpu}") : Set(*i, #K_Align, "center")
      Case #T_Digits : Set(*i, #K_Thick, "3.4")
      Case #T_Box : Set(*i, #K_Color, "#40C8FF") : Set(*i, #K_Color2, "#7A3CFF")
      Case #T_Bar : Set(*i, #K_Y, "17") : Set(*i, #K_H, "10") : Set(*i, #K_Segments, "14") : Set(*i, #K_Radius, "1") : Set(*i, #K_Color2, "#FF5C8A")
      Case #T_Ring : Set(*i, #K_Y, "3") : Set(*i, #K_H, "40") : Set(*i, #K_Thick, "6") : Set(*i, #K_Color2, "#FF5C8A")
      Case #T_Dial : Set(*i, #K_Y, "2") : Set(*i, #K_H, "44") : Set(*i, #K_Major, "8") : Set(*i, #K_Minor, "0") : Set(*i, #K_Scale, "0") : Set(*i, #K_Thick, "3")
      Case #T_Cores : Set(*i, #K_Gap, "1") : Set(*i, #K_Radius, "0")
      Case #T_List : Set(*i, #K_Rows, "3") : Set(*i, #K_Size, "9")
      Case #T_Drives : Set(*i, #K_Rows, "2") : Set(*i, #K_Size, "7") : Set(*i, #K_Thick, "3")
    EndSelect
  Next
EndProcedure

Procedure TileAt(x.f, y.f)
  Protected t = Int(y / #Tile) * 2 + Bool(x >= (#Left - 24) / 2) + 1
  If x < 0 Or y < 0 Or x > #Left - 24 Or t < 1 Or t >= #Types : ProcedureReturn -1 : EndIf
  ProcedureReturn t
EndProcedure

Procedure.l PaletteProc(Control.i, *Info, Event.l, Value.l, X.f, Y.f)
  Protected t, px.f, py.f, w.f, column, row, *c.ITEM, color
  Select Event
    Case AUI::#Custom_Paint
      w = X / 2
      For t = 1 To #Types - 1
        column = (t - 1) & 1 : row = (t - 1) / 2 : px = column * w : py = row * #Tile
        color = AUI::ThemeGetColor(AUI::#Palette_Surface) : If t = paletteHover : color = AUI::ThemeGetColor(AUI::#Palette_Border) : EndIf
        AUI::PaintBox(px + 2, py + 2, w - 4, #Tile - 4, color, 6, 0)
        If t = #T_Image : AUI::PaintBox(px + w / 2 - 18, py + 8, 36, 26, $FFC89060, 3, 0) : AUI::PaintCircle(px + w / 2 + 9, py + 15, 3.5, $FF80E8FF, 0) : AUI::PathMove(px + w / 2 - 16, py + 32) : AUI::PathLine(px + w / 2 - 6, py + 18) : AUI::PathLine(px + w / 2 + 2, py + 28) : AUI::PathLine(px + w / 2 + 7, py + 23) : AUI::PathLine(px + w / 2 + 16, py + 32) : AUI::PathClose() : AUI::PathFill($FF406030)
        Else : HW::Lock() : Paint(@sample(t), px + (w - 96) / 2, py, 1) : HW::Unlock() : AUI::PaintClip(0, 0, X, Y) : EndIf
        AUI::PaintText(px, py + #Tile - 20, w, 14, type(t)\label$, AUI::ThemeGetColor(AUI::#Palette_Text), AUI::#Text_Center, 10.5)
      Next
      AUI::PaintFocus()
    Case AUI::#Custom_MouseMove
      t = TileAt(X, Y) : If t <> paletteHover : paletteHover = t : AUI::CustomRedraw(Control) : If t > 0 : Say(type(t)\label$ + ": " + type(t)\help$ + ". Click, or drag it onto the canvas") : EndIf : EndIf
    Case AUI::#Custom_MouseDown : paletteDown = TileAt(X, Y) : ProcedureReturn 1
    Case AUI::#Custom_MouseUp
      If paletteDown > 0 And json = 0
        *c = ItemAt(0)
        If TileAt(X, Y) = paletteDown : AddAt(paletteDown, *c\n[#K_W] / 2, *c\n[#K_H] / 2)
        Else ; dropped somewhere else: only onto the canvas
          px = X + AUI::ControlGetX(Control) - AUI::ControlGetX(canvas) : py = Y + AUI::ControlGetY(Control) - AUI::ControlGetY(canvas)
          If px > 0 And py > 0 And px < AUI::ControlGetWidth(canvas) And py < AUI::ControlGetHeight(canvas) : AddAt(paletteDown, (px - panX) / scale, (py - panY) / scale) : Else : paletteDown = -1 : EndIf
        EndIf
        If paletteDown > 0 : Remember() : AUI::CustomRedraw(canvas) : AUI::ControlFocus(canvas) : PostEvent(#Ev_Selected) : EndIf
      EndIf
      paletteDown = -1
    Case AUI::#Custom_MouseCancel : paletteDown = -1
  EndSelect
EndProcedure

; --- Properties ---

Procedure.l SwatchProc(Control.i, *Info, Event.l, Value.l, X.f, Y.f)
  Protected *i.ITEM = ItemAt(SelFirst()), color.l = *i\n[*Info]
  If Event = AUI::#Custom_Paint
    AUI::PaintBox(0, 0, X, Y, $FFFFFFFF, 5, 0) : AUI::PaintBox(0, 0, X / 2, Y / 2, $FFB0B0B0, 5, 0) : AUI::PaintBox(X / 2, Y / 2, X / 2, Y / 2, $FFB0B0B0, 5, 0)
    If color : AUI::PaintBox(0, 0, X, Y, color, 5, 0) : Else : AUI::PathMove(4, Y - 4) : AUI::PathLine(X - 4, 4) : AUI::PathStroke($FF3030E0, 2) : EndIf
    AUI::PaintBox(0, 0, X, Y, AUI::ThemeGetColor(AUI::#Palette_Border), 5, 1) : AUI::PaintFocus()
  EndIf
EndProcedure

Procedure.i Remind(control, key, kind, part = 0)
  ctl(Str(control))\key = key : ctl()\kind = kind : ctl()\part = part
  ProcedureReturn control
EndProcedure

Procedure IsWide(key) ; numbers that do not fit into a number field
  ProcedureReturn Bool(key = #K_Min Or key = #K_Max Or key = #K_Warn Or key = #K_Hot Or key = #K_Scale)
EndProcedure

Procedure FillField(control, *i.ITEM, key, kind, part) ; the value into the control
  Protected k, n, text$ = *i\s$[key], color.l
  Select kind
    Case #Kind_Number : If IsWide(key) : AUI::ControlSetText(control, text$) : Else : AUI::ControlSetValue(control, Round(*i\n[key] * 10, #PB_Round_Nearest)) : EndIf
    Case #Kind_Text : If part = 0 : AUI::ControlSetText(control, ReplaceString(text$, #LF$, "\n")) : EndIf
    Case #Kind_File : If part = 0 : AUI::ControlSetText(control, text$) : EndIf
    Case #Kind_Switch : AUI::ControlSetValue(control, *i\n[key])
    Case #Kind_Choice : AUI::ControlSetValue(control, *i\n[key])
    Case #Kind_Color
      color = *i\n[key]
      If part = 1 : AUI::ControlSetText(control, text$) : ElseIf part = 2 : AUI::ControlSetValue(control, Round(Alpha(color) / 2.55, #PB_Round_Nearest)) : Else : AUI::CustomRedraw(control) : EndIf
    Case #Kind_Value, #Kind_Font
      n = -1 : For k = 0 To AUI::ListCount(control) - 1 : If LCase(StringField(AUI::ListGetText(control, k), 1, "  ")) = LCase(text$) : n = k : Break : EndIf : Next
      If text$ And n < 0 : n = AUI::ListAdd(control, text$) - 1 : EndIf
      If text$ = "" And kind = #Kind_Value : n = 0 : EndIf
      AUI::ControlSetValue(control, n)
  EndSelect
EndProcedure

Procedure RefreshFields(except = 0, onlyPlace = #False)
  Protected *i.ITEM = ItemAt(SelFirst())
  ForEach ctl()
    If Val(MapKey(ctl())) = except Or (onlyPlace And (ctl()\key < #K_X Or ctl()\key > #K_H)) : Continue : EndIf
    FillField(Val(MapKey(ctl())), *i, ctl()\key, ctl()\kind, ctl()\part)
  Next
EndProcedure

Procedure.s ShortLabel(key) : ProcedureReturn StringField(prop(key)\label$, 1, " (") : EndProcedure

Procedure BuildInspector()
  Protected *i.ITEM = ItemAt(SelFirst()), type = *i\type, order$ = type(type)\order$, k, m, key, y = 6, area, control, kind, w = #Right - 34, label = 104, common, *o.ITEM, i, name$, field = #Right - 34 - 104, half
  ClearMap(ctl())
  If inspector : AUI::ObjectFree(inspector) : EndIf
  inspector = AUI::ScrollAreaCreate(view, WindowWidth(0) - #Right + 6, #Bar + 34, #Right - 12, WindowHeight(0) - #Bar - #Foot - 40) : area = inspector
  If SelCount() > 1 : AUI::ControlSetText(inspectorTop, Str(SelCount()) + " items: common properties") : Else : AUI::ControlSetText(inspectorTop, type(type)\label$ + "  -  " + type(type)\help$) : EndIf
  For k = 1 To CountString(order$, ";")
    name$ = StringField(order$, k, ";") : key = -1 : For m = 0 To #Props - 1 : If prop(m)\key$ = name$ : key = m : Break : EndIf : Next
    common = #True
    For i = 1 To Items() - 1 : *o = ItemAt(i) : If selected(i) And type(*o\type)\has[key] = 0 : common = #False : EndIf : Next
    If common = 0 : Continue : EndIf
    *i = ItemAt(SelFirst()) : kind = prop(key)\kind
    half = Bool(key = #K_X Or key = #K_Y Or key = #K_W Or key = #K_H)
    If half
      m = Bool(key = #K_Y Or key = #K_H) * (w / 2 + 3)
      AUI::LabelCreate(area, m, y, 44, 30, ShortLabel(key), 0) : control = AUI::NumberFieldCreate(area, m + 46, y, w / 2 - 49, 30, prop(key)\min * 10, prop(key)\max * 10) : AUI::NumberFieldSetDecimals(control, 1) : AUI::NumberFieldSetStep(control, 10)
      FillField(Remind(control, key, kind), *i, key, kind, 0) : If m : y + 36 : EndIf
      Continue
    EndIf
    AUI::LabelCreate(area, 0, y, label - 4, 30, ShortLabel(key), 0)
    Select kind
      Case #Kind_Number
        If IsWide(key) : control = AUI::TextFieldCreate(area, label, y, field, 30, "")
        Else
          control = AUI::NumberFieldCreate(area, label, y, field, 30, prop(key)\min * 10, prop(key)\max * 10) : AUI::NumberFieldSetDecimals(control, 1)
          If key = #K_Weight : AUI::NumberFieldSetStep(control, 1000) : ElseIf key = #K_Angle Or key = #K_Start Or key = #K_Sweep : AUI::NumberFieldSetStep(control, 50) : Else : AUI::NumberFieldSetStep(control, 10) : EndIf
        EndIf
        AUI::ControlSetTooltip(control, prop(key)\label$) : FillField(Remind(control, key, kind), *i, key, kind, 0)
      Case #Kind_Text
        control = AUI::TextFieldCreate(area, label, y, field, 30, "") : FillField(Remind(control, key, kind), *i, key, kind, 0)
        If key = #K_Text
          AUI::ControlSetTooltip(control, "{cpu} shows a value, {cpu.clock/1000:2} divided by 1000 with two decimals, {time:%hh:%ii:%ss} the time, \n a new line")
          y + 34 : control = AUI::ComboCreate(area, label, y, field, 30) : AUI::ListAdd(control, "Insert a value …") : AUI::ControlSetAccessibleName(control, "Insert a value")
          For m = 1 To CountString(Names(), #LF$) + 1 : name$ = StringField(Names(), m, #LF$) : AUI::ListAdd(control, StringField(name$, 1, "|") + "  " + StringField(name$, 2, "|")) : Next
          AUI::ControlSetValue(control, 0) : Remind(control, key, kind, 4)
        EndIf
      Case #Kind_Color
        control = AUI::CustomCreate(area, label, y, 30, 30, prop(key)\label$, AUI::#Role_Button, @SwatchProc(), key) : AUI::ControlSetTooltip(control, "Choose a colour") : Remind(control, key, kind, 5)
        control = AUI::TextFieldCreate(area, label + 34, y, 78, 30, "") : AUI::ControlSetAccessibleName(control, prop(key)\label$) : FillField(Remind(control, key, kind, 1), *i, key, kind, 1)
        control = AUI::SliderCreate(area, label + 116, y, field - 116, 30, 0, 100) : AUI::ControlSetAccessibleName(control, "Opacity") : AUI::ControlSetTooltip(control, "Opacity, 0 = no colour") : FillField(Remind(control, key, kind, 2), *i, key, kind, 2)
      Case #Kind_Choice
        control = AUI::ComboCreate(area, label, y, field, 30)
        For m = 1 To CountString(prop(key)\choices$, ",") + 1 : AUI::ListAdd(control, StringField(prop(key)\choices$, m, ",")) : Next
        FillField(Remind(control, key, kind), *i, key, kind, 0)
      Case #Kind_Switch : control = AUI::SwitchCreate(area, label, y, field, 30, "") : AUI::ControlSetAccessibleName(control, prop(key)\label$) : FillField(Remind(control, key, kind), *i, key, kind, 0)
      Case #Kind_Font
        control = AUI::ComboCreate(area, label, y, field, 30) : ForEach fontNames$() : AUI::ListAdd(control, fontNames$()) : Next : FillField(Remind(control, key, kind), *i, key, kind, 0)
      Case #Kind_Value
        control = AUI::ComboCreate(area, label, y, field, 30) : AUI::ListAdd(control, "(none)")
        For m = 1 To CountString(Names(), #LF$) + 1 : name$ = StringField(Names(), m, #LF$) : AUI::ListAdd(control, StringField(name$, 1, "|") + "  " + StringField(name$, 2, "|")) : Next
        AUI::ListAdd(control, "Another one …") : FillField(Remind(control, key, kind), *i, key, kind, 0)
      Case #Kind_File
        control = AUI::TextFieldCreate(area, label, y, field - 40, 30, "") : FillField(Remind(control, key, kind), *i, key, kind, 0)
        control = AUI::ButtonCreate(area, label + field - 36, y, 36, 30, "…") : AUI::ControlSetAccessibleName(control, "Choose a picture") : Remind(control, key, kind, 3)
    EndSelect
    y + 36
  Next
EndProcedure

Procedure Apply(key, value$, tag$)
  Protected i, n = SelCount()
  If n = 0 : Set(ItemAt(0), key, value$) : Else : For i = 1 To Items() - 1 : If selected(i) : Set(ItemAt(i), key, value$) : EndIf : Next : EndIf
  AUI::CustomRedraw(canvas) : Remember(tag$)
EndProcedure

Procedure FieldChanged(control)
  Protected key = ctl(Str(control))\key, part = ctl()\part, kind = ctl()\kind, tag$ = "field" + Str(control), *i.ITEM = ItemAt(SelFirst()), value$, color.l = *i\n[key], choice, k
  Select kind
    Case #Kind_Number : If IsWide(key) : Apply(key, AUI::ControlGetText(control), tag$) : Else : Apply(key, StrD(AUI::ControlGetValue(control) / 10.0, 1), tag$) : EndIf
    Case #Kind_Text
      If part = 4
        k = AUI::ControlGetValue(control) : AUI::ControlSetValue(control, 0) : If k < 1 : ProcedureReturn : EndIf
        value$ = "{" + StringField(StringField(Names(), k, #LF$), 1, "|") + "}"
        ForEach ctl() : If ctl()\key = #K_Text And ctl()\part = 0 : k = Val(MapKey(ctl())) : AUI::TextFieldReplace(k, value$) : Apply(#K_Text, ReplaceString(AUI::ControlGetText(k), "\n", #LF$), "") : AUI::ControlFocus(k) : Break : EndIf : Next
      Else : Apply(key, ReplaceString(AUI::ControlGetText(control), "\n", #LF$), tag$) : EndIf
    Case #Kind_File
      If part = 3
        value$ = OpenFileRequester("Choose a picture", folder$ + "images\", "Pictures|*.png;*.jpg;*.jpeg;*.bmp", 0) : If value$ : value$ = ImportPicture(value$) : EndIf
        If value$ : Apply(key, value$, "") : RefreshFields() : EndIf
      Else : Apply(key, AUI::ControlGetText(control), tag$) : EndIf
    Case #Kind_Switch : Apply(key, Str(AUI::ControlGetValue(control)), "")
    Case #Kind_Choice : Apply(key, AUI::ListGetText(control, AUI::ControlGetValue(control)), "")
    Case #Kind_Font : Apply(key, AUI::ListGetText(control, AUI::ControlGetValue(control)), "")
    Case #Kind_Value
      value$ = AUI::ListGetText(control, AUI::ControlGetValue(control))
      If value$ = "Another one …"
        value$ = LCase(Trim(InputRequester(#App, "Name of the value, for example core.7, drive.D.busy or top.gpu.2.percent", *i\s$[key], 0, WindowID(0)))) : If value$ : Apply(key, value$, "") : EndIf : RefreshFields()
      ElseIf value$ = "(none)" : Apply(key, "", "") : Else : Apply(key, StringField(value$, 1, "  "), "") : EndIf
    Case #Kind_Color
      Select part
        Case 1
          value$ = Trim(AUI::ControlGetText(control)) : k = Len(RemoveString(value$, "#"))
          If ColorOf(value$) Or LCase(value$) = "none" Or (k = 8 And Right(value$, 2) = "00") : Apply(key, value$, tag$) : RefreshFields(control) : EndIf ; while typing it is not complete yet
        Case 2
          k = Round(AUI::ControlGetValue(control) * 2.55, #PB_Round_Nearest) : If color = 0 : color = $FFFFFF : EndIf
          If k = 0 : Apply(key, "none", tag$) : Else : Apply(key, ColorText(RGBA(Red(color), Green(color), Blue(color), k)), tag$) : EndIf
          RefreshFields(control)
        Case 5
          choice = ColorRequester(color & $FFFFFF, WindowID(0))
          If choice >= 0 : k = Alpha(color) : If k = 0 : k = 255 : EndIf : Apply(key, ColorText(RGBA(Red(choice), Green(choice), Blue(choice), k)), "") : RefreshFields() : EndIf
      EndSelect
  EndSelect
EndProcedure

; --- Window ---

Procedure.l FontFound(*font.LOGFONT, *metric, type, parameter)
  Protected name$ = PeekS(@*font\lfFaceName[0])
  If Left(name$, 1) <> "@" : AddElement(fontNames$()) : fontNames$() = name$ : EndIf
  ProcedureReturn 1
EndProcedure

Procedure CollectFonts()
  Protected dc = GetDC_(0), font.LOGFONT, last$
  font\lfCharSet = #DEFAULT_CHARSET : EnumFontFamiliesEx_(dc, @font, @FontFound(), 0, 0) : ReleaseDC_(0, dc)
  SortList(fontNames$(), #PB_Sort_Ascending | #PB_Sort_NoCase)
  ForEach fontNames$() : If fontNames$() = last$ : DeleteElement(fontNames$()) : Else : last$ = fontNames$() : EndIf : Next
EndProcedure

Procedure.l StatusProc(Control.i, *Info, Event.l, Value.l, X.f, Y.f)
  Protected color = AUI::ThemeGetColor(AUI::#Palette_Text)
  If Event = AUI::#Custom_Paint : If statusError : color = $FF7A7AFF : EndIf : AUI::PaintText(0, 0, X, Y, AUI::ControlGetText(Control), color, 0, 11.5) : EndIf
EndProcedure

Procedure Resize_()
  Protected w = WindowWidth(0), h = WindowHeight(0), top = #Bar, height = h - #Bar - #Foot, list = #Tile * 6 + 34
  AUI::ViewResize(view, 0, 0, w, h)
  AUI::ControlResize(canvas, #Left, top, w - #Left - #Right, height) : AUI::ControlResize(editor, #Left, top, w - #Left - #Right, height)
  AUI::ControlResize(layerLabel, 12, top + list - 28, 80, 26)
  AUI::ControlResize(layers, 10, top + list, #Left - 20, height - list - 44)
  AUI::ControlResize(bUp, 10, top + height - 38, 34, 30) : AUI::ControlResize(bDown, 48, top + height - 38, 34, 30) : AUI::ControlResize(bCopy, 86, top + height - 38, 56, 30) : AUI::ControlResize(bDelete, 146, top + height - 38, 60, 30)
  AUI::ControlResize(inspectorTop, w - #Right + 8, top + 4, #Right - 16, 28)
  If inspector : AUI::ControlResize(inspector, w - #Right + 6, top + 34, #Right - 12, height - 40) : EndIf
  AUI::ControlResize(status, #Left, h - #Foot, w - #Left - #Right, #Foot) : AUI::ControlResize(zoomLabel, w - #Right + 8, h - #Foot, 120, #Foot)
  AUI::ControlResize(bShow, w - 160, 8, 150, 32)
EndProcedure

Procedure.i Button(*x.Integer, width, text$, command$, tip$)
  Protected control = AUI::ButtonCreate(view, *x\i, 8, width, 32, text$)
  AUI::ControlSetTooltip(control, tip$) : *x\i + width + 6 : If command$ : command$(Str(control)) = command$ : EndIf
  ProcedureReturn control
EndProcedure

Procedure MenuCommand(menu, text$, name$) : command$(Str(AUI::MenuAdd(menu, text$))) = name$ : EndProcedure

Procedure BuildWindow()
  Protected x = 10, sub, k, names$ = "Left edges,left,Centres,center,Right edges,right,Top edges,top,Middles,middle,Bottom edges,bottom,Equal gaps side by side,spread x,Equal gaps one below the other,spread y"
  OpenWindow(0, 0, 0, 1320, 840, #App, #PB_Window_SystemMenu | #PB_Window_SizeGadget | #PB_Window_MaximizeGadget | #PB_Window_MinimizeGadget | #PB_Window_ScreenCentered | #PB_Window_Invisible)
  WindowBounds(0, 1060, 640, #PB_Ignore, #PB_Ignore)
  SetWindowColor(0, AUI::ThemeBackground()) : AUI::ThemeTitleBar(WindowID(0))
  view = AUI::ViewCreate(WindowID(0), 0, 0, WindowWidth(0), WindowHeight(0))
  bNew = Button(@x, 54, "New", "", "An empty canvas (Ctrl+N)") : bOpen = Button(@x, 70, "Open …", "", "Ctrl+O") : bSave = Button(@x, 54, "Save", "", "Ctrl+S") : bSaveAs = Button(@x, 74, "Save as …", "", "Under a new name, so the original stays") : x + 10
  bUndo = Button(@x, 56, "Undo", "undo", "Ctrl+Z") : bRedo = Button(@x, 56, "Redo", "redo", "Ctrl+Y") : bArrange = Button(@x, 84, "Arrange …", "", "Align, distribute, front and back") : bFit = Button(@x, 68, "Centre", "fit", "The whole design, in the middle (Ctrl+0)") : x + 8
  sGrid = AUI::SwitchCreate(view, x, 8, 86, 32, "Grid") : x + 92 : sLive = AUI::SwitchCreate(view, x, 8, 116, 32, "Live values") : x + 122
  bJson = Button(@x, 64, "JSON", "", "The design as text")
  bShow = AUI::ButtonCreate(view, 0, 0, 150, 32, "Show on desktop") : AUI::ControlSetTooltip(bShow, "Saves the design and shows it in DeskMeter")
  palette = AUI::CustomCreate(view, 12, #Bar + 2, #Left - 24, #Tile * 6, "Items to add", AUI::#Role_General, @PaletteProc(), 0)
  layerLabel = AUI::LabelCreate(view, 0, 0, 0, 0, "Layers", 0) : layers = AUI::ListCreate(view, 0, 0, 0, 0)
  bUp = AUI::ButtonCreate(view, 0, 0, 0, 0, "▲") : AUI::ControlSetTooltip(bUp, "Forward (Page up)") : command$(Str(bUp)) = "forward"
  bDown = AUI::ButtonCreate(view, 0, 0, 0, 0, "▼") : AUI::ControlSetTooltip(bDown, "Backward (Page down)") : command$(Str(bDown)) = "backward"
  bCopy = AUI::ButtonCreate(view, 0, 0, 0, 0, "Copy") : AUI::ControlSetTooltip(bCopy, "Duplicate (Ctrl+D)") : command$(Str(bCopy)) = "duplicate"
  bDelete = AUI::ButtonCreate(view, 0, 0, 0, 0, "Delete") : command$(Str(bDelete)) = "delete"
  canvas = AUI::CustomCreate(view, 0, 0, 100, 100, "Canvas", AUI::#Role_General, @CanvasProc(), 0) : AUI::DropEnable(canvas, AUI::#Drop_Files)
  editor = AUI::EditorCreate(view, 0, 0, 100, 100, "") : AUI::ControlSetAccessibleName(editor, "The design as JSON") : k = AUI::FontCreate("Consolas", 400, 0, 0) : AUI::ControlSetFont(editor, k, 12.5) : AUI::EditorSetWrap(editor, #False) : AUI::ControlShow(editor, #False)
  inspectorTop = AUI::LabelCreate(view, 0, 0, 0, 0, "", 0)
  status = AUI::CustomCreate(view, 0, 0, 0, 0, "", AUI::#Role_Text, @StatusProc(), 0) : zoomLabel = AUI::LabelCreate(view, 0, 0, 0, 0, "", 0)
  menuArrange = AUI::MenuCreate(view) : menuContext = AUI::MenuCreate(view)
  MenuCommand(menuContext, "Copy" + #TAB$ + "Ctrl+C", "copy") : MenuCommand(menuContext, "Cut" + #TAB$ + "Ctrl+X", "cut") : MenuCommand(menuContext, "Paste" + #TAB$ + "Ctrl+V", "paste") : MenuCommand(menuContext, "Duplicate" + #TAB$ + "Ctrl+D", "duplicate") : MenuCommand(menuContext, "Delete" + #TAB$ + "Del", "delete")
  MenuCommand(menuContext, "Make it the background", "background")
  sub = AUI::MenuAddSub(menuContext, "Align") : For k = 1 To 15 Step 2 : MenuCommand(sub, StringField(names$, k, ","), StringField(names$, k + 1, ",")) : MenuCommand(menuArrange, StringField(names$, k, ","), StringField(names$, k + 1, ",")) : Next
  sub = AUI::MenuAddSub(menuContext, "Order")
  MenuCommand(sub, "To the front", "front") : MenuCommand(sub, "Forward" + #TAB$ + "Page up", "forward") : MenuCommand(sub, "Backward" + #TAB$ + "Page down", "backward") : MenuCommand(sub, "To the back", "back")
  MenuCommand(menuArrange, "To the front", "front") : MenuCommand(menuArrange, "To the back", "back")
  AddKeyboardShortcut(0, #PB_Shortcut_Control | #PB_Shortcut_S, #S_Save) : AddKeyboardShortcut(0, #PB_Shortcut_Control | #PB_Shortcut_O, #S_Open) : AddKeyboardShortcut(0, #PB_Shortcut_Control | #PB_Shortcut_N, #S_New) : AddKeyboardShortcut(0, #PB_Shortcut_Control | #PB_Shortcut_Shift | #PB_Shortcut_S, #S_SaveAs)
  Resize_()
EndProcedure

Procedure OpenMenu()
  Protected dir = ExamineDirectory(#PB_Any, folder$, "*.json"), NewList names$()
  If menuOpen : AUI::ObjectFree(menuOpen) : EndIf
  ClearMap(openItem$()) : menuOpen = AUI::MenuCreate(view)
  If dir : While NextDirectoryEntry(dir) : AddElement(names$()) : names$() = DirectoryEntryName(dir) : Wend : FinishDirectory(dir) : EndIf
  SortList(names$(), #PB_Sort_Ascending | #PB_Sort_NoCase)
  ForEach names$() : openItem$(Str(AUI::MenuAdd(menuOpen, GetFilePart(names$(), #PB_FileSystem_NoExtension)))) = folder$ + names$() : Next
  openItem$(Str(AUI::MenuAdd(menuOpen, "Another file …"))) = "?"
  AUI::MenuShow(menuOpen, bOpen)
EndProcedure

Procedure NewDesign() : Clear(@doc) : Begin() : Say("Click an item on the left. Pictures can be dropped onto the canvas") : EndProcedure

Procedure JsonChanged()
  Protected new.DOC
  If Parse(@new, AUI::ControlGetText(editor)) : CopyList(new\item(), doc\item()) : SelectNone() : Remember("json") : PostEvent(#Ev_Selected) : Say("Valid, " + Str(Items() - 1) + " items") : Else : Say(error$, #True) : EndIf
EndProcedure

Procedure Handle(event)
  Protected data_ = EventData(), key$ = Str(EventData()), file$, i
  Select event
    Case #Ev_Selected : BuildInspector() : UpdateLayers()
    Case #Ev_Changed : UpdateLayers() : UpdateTitle()
    Case #Ev_Place : RefreshFields(0, #True) : AUI::ControlSetText(zoomLabel, "Zoom " + StrF(scale * 100, 0) + " %")
    Case #Ev_Text : ForEach ctl() : If ctl()\key = #K_Text And ctl()\part = 0 : i = Val(MapKey(ctl())) : AUI::ControlFocus(i) : AUI::TextFieldSelect(i, 0, 32767) : Break : EndIf : Next
    Case #PB_Event_SizeWindow : Resize_() : PostEvent(#Ev_Place)
    Case #PB_Event_Timer
      CheckShown()
      If live = 0 : demoSecond + 1 : HW::Lock() : Demo(demoSecond) : HW::Unlock() : EndIf
      If doing = 0 : AUI::CustomRedraw(canvas) : AUI::CustomRedraw(palette) : EndIf
    Case #PB_Event_Menu
      Select EventMenu()
        Case #S_Save : SaveDesign(#False)
        Case #S_SaveAs : SaveDesign(#True)
        Case #S_Open : OpenMenu()
        Case #S_New : If MaySwitch() : NewDesign() : EndIf
      EndSelect
    Case AUI::#Event
      Select EventType()
        Case AUI::#Event_Drop
          If data_ = canvas
            For i = 1 To CountString(AUI::DropText(), #LF$) + 1
              file$ = StringField(AUI::DropText(), i, #LF$)
              If LCase(GetExtensionPart(file$)) = "json" : If MaySwitch() : OpenDesign(file$) : EndIf : Break : EndIf
              AddPicture(file$, (AUI::DropX() - panX) / scale + i * 10 - 10, (AUI::DropY() - panY) / scale + i * 10 - 10)
            Next
            Remember() : AUI::CustomRedraw(canvas) : PostEvent(#Ev_Selected)
          EndIf
        Case AUI::#Event_Click, AUI::#Event_Change
          If FindMapElement(command$(), key$) : Command(command$())
          ElseIf FindMapElement(openItem$(), key$)
            If MaySwitch() : file$ = openItem$(key$) : If file$ = "?" : file$ = OpenFileRequester("Open a design", folder$, "Designs|*.json", 0) : EndIf : If file$ : OpenDesign(file$) : EndIf : EndIf
          ElseIf FindMapElement(ctl(), key$) : FieldChanged(data_)
          Else
            Select data_
              Case bNew : If MaySwitch() : NewDesign() : EndIf
              Case bOpen : OpenMenu()
              Case bSave : SaveDesign(#False)
              Case bSaveAs : SaveDesign(#True)
              Case bShow : ShowOnDesktop()
              Case bArrange : AUI::MenuShow(menuArrange, bArrange)
              Case bJson : SetJson(1 - json)
              Case editor : JsonChanged()
              Case sGrid : grid = AUI::ControlGetValue(sGrid) : AUI::CustomRedraw(canvas)
              Case sLive : SetLive(AUI::ControlGetValue(sLive))
              Case layers
                If EventType() = AUI::#Event_Change And AUI::ControlGetValue(layers) >= 0 : SelectOnly(Items() - 1 - AUI::ControlGetValue(layers)) : AUI::CustomRedraw(canvas) : PostEvent(#Ev_Selected) : EndIf
            EndSelect
          EndIf
      EndSelect
  EndSelect
EndProcedure

Procedure Wait_(milliseconds)
  Protected limit.q = ElapsedMilliseconds() + milliseconds
  While ElapsedMilliseconds() < limit : Handle(WaitWindowEvent(20)) : Wend
EndProcedure

Procedure Shot(file$)
  Protected area.RECT, image, dc, window = AUI::ViewWindow(view)
  GetClientRect_(window, @area) : image = CreateImage(#PB_Any, area\right, area\bottom, 24)
  dc = StartDrawing(ImageOutput(image)) : SendMessage_(window, #WM_PRINTCLIENT, dc, 4) : StopDrawing() : SaveImage(image, file$, #PB_ImagePlugin_PNG)
EndProcedure

; --- Self-test: works like the user, with the procedures behind mouse, keys and fields ---

Procedure Expect(name$, got$, wanted$)
  tests + 1 : If got$ <> wanted$ : failed + 1 : report$ + "FAIL " + name$ + ": got [" + got$ + "], wanted [" + wanted$ + "]" + #CRLF$ : EndIf
EndProcedure
Procedure.s PlaceOf(index) : Protected *i.ITEM = ItemAt(index) : ProcedureReturn *i\s$[#K_X] + "," + *i\s$[#K_Y] + "," + *i\s$[#K_W] + "," + *i\s$[#K_H] : EndProcedure
Procedure Drag_(x1.f, y1.f, x2.f, y2.f) ; in units of the design
  CanvasProc(canvas, 0, AUI::#Custom_MouseDown, 1, panX + x1 * scale, panY + y1 * scale) : CanvasProc(canvas, 0, AUI::#Custom_MouseMove, 1, panX + (x1 + x2) / 2 * scale, panY + (y1 + y2) / 2 * scale)
  CanvasProc(canvas, 0, AUI::#Custom_MouseMove, 1, panX + x2 * scale, panY + y2 * scale) : CanvasProc(canvas, 0, AUI::#Custom_MouseUp, 1, panX + x2 * scale, panY + y2 * scale) : Wait_(60)
EndProcedure
Procedure FieldOf(key, part = 0) : ForEach ctl() : If ctl()\key = key And ctl()\part = part : ProcedureReturn Val(MapKey(ctl())) : EndIf : Next : EndProcedure

Procedure Test(file$)
  Protected t, *i.ITEM, before$, i, path$ = GetTemporaryDirectory() + "DeskMeter test.json", control, image, png$ = GetTemporaryDirectory() + "DeskMeter test.png"
  NewDesign() : Wait_(100) : fit = #False : scale = 1 : panX = 10 : panY = 10
  For t = 1 To #Types - 1 : AddAt(t, 210, 130) : Remember() : Wait_(40) : Expect(type(t)\label$ + " has properties", Str(Bool(MapSize(ctl()) > 5)), "1") : Next
  Expect("all added", Str(Items()), Str(#Types)) : Expect("layers", Str(AUI::ListCount(layers)), Str(#Types)) : before$ = Text(@doc)
  For t = 1 To #Types - 1 : Step_(-1) : Next : Wait_(50) : Expect("undo everything", Str(Items()), "1") : For t = 1 To #Types - 1 : Step_(1) : Next : Expect("redo everything", Text(@doc), before$)
  *i = ItemAt(0) : ZoomAt(900, 700, 0.001) : Expect("zoomed out, in the centre", Str(Bool(Abs(panX * 2 + *i\n[#K_W] * scale - AUI::ControlGetWidth(canvas)) <= 1 And Abs(panY * 2 + *i\n[#K_H] * scale - AUI::ControlGetHeight(canvas)) <= 1)), "1")
  panX = -300 : panY = 900 : Command("fit") : Fit_(AUI::ControlGetWidth(canvas), AUI::ControlGetHeight(canvas)) : Expect("button Centre", Str(Bool(Abs(panX * 2 + *i\n[#K_W] * scale - AUI::ControlGetWidth(canvas)) <= 1 And Abs(panY * 2 + *i\n[#K_H] * scale - AUI::ControlGetHeight(canvas)) <= 1 And scale > 0.5)), "1")
  fit = #False : scale = 1 : panX = 10 : panY = 10
  NewDesign() : *i = AddAt(#T_Box, 100, 100) : SetPlace(1, 50, 50, 100, 60) : Remember() : Wait_(50) : fit = #False : scale = 1 : panX = 10 : panY = 10
  Drag_(100, 80, 131, 97) : Expect("move, snaps to the centre line", PlaceOf(1), "81,70,100,60")
  Drag_(181, 127, 211, 157) : Expect("resize at the corner", PlaceOf(1), "81,70,129,90") : Drag_(81, 67, 101, 77) : Expect("resize at the other corner", PlaceOf(1), "101,80,109,80")
  Drag_(150, 100, 52, 100) : Expect("snaps to the edge", PlaceOf(1), "0,80,109,80") : Drag_(50, 100, 207, 100) : Expect("snaps to the centre", PlaceOf(1), "155.5,80,109,80")
  Drag_(265, 157, -100, -100) : *i = ItemAt(1) : Expect("cannot turn inside out", *i\s$[#K_W] + "x" + *i\s$[#K_H], "2x2") : Step_(-1) : Wait_(30) : Expect("undo of a drag", PlaceOf(1), "155.5,80,109,80")
  SelectOnly(1) : *i = ItemAt(1) : start(1)\x = *i\n[#K_X] : start(1)\y = *i\n[#K_Y] : start(1)\w = *i\n[#K_W] : start(1)\h = *i\n[#K_H] : Around(@bounds) : MoveSelection(3, 2, #True) : Expect("free move", PlaceOf(1), "158.5,82,109,80") : MoveSelection(0, 0, #True)
  AddAt(#T_Ring, 60, 200) : Remember() : Wait_(30) : Expect("only the new one is selected", Str(SelCount()) + Str(SelFirst()), "12")
  SelectNone() : Drag_(2, 2, 415, 255) : Expect("frame", Str(SelCount()), "1") : Command("all") : Wait_(30) : Expect("all", Str(SelCount()), "2") ; the ring reaches out of the canvas
  Command("left") : Expect("align", StringField(PlaceOf(1), 1, ",") + "|" + StringField(PlaceOf(2), 1, ","), "0|0")
  SelectOnly(1) : Command("front") : *i = ItemAt(2) : Expect("to the front", type(*i\type)\key$ + Str(SelFirst()), "box2") : Command("back") : *i = ItemAt(1) : Expect("to the back", type(*i\type)\key$ + Str(SelFirst()), "box1")
  before$ = SelectionText() : InsertItems(before$, 12) : Remember() : Wait_(30) : Expect("paste", Str(Items()) + Str(SelFirst()), "43") : Command("delete") : Expect("delete", Str(Items()), "3")
  SelectOnly(1) : Command("duplicate") : Expect("duplicate", Str(Items()), "4") : Command("undo") : Wait_(30)
  KeyPressed(#VK_RIGHT) : SelectOnly(1) : Wait_(20) : before$ = PlaceOf(1) : KeyPressed(#VK_RIGHT) : KeyPressed(#VK_DOWN) : Expect("arrows", PlaceOf(1), StrD(ValD(before$) + 1, 0) + "," + StrD(ValD(StringField(before$, 2, ",")) + 1, 0) + "," + StringField(before$, 3, ",") + "," + StringField(before$, 4, ","))
  SelectOnly(1) : BuildInspector() : *i = ItemAt(1)
  control = FieldOf(#K_Color, 1) : AUI::ControlSetText(control, "#00FF0080") : FieldChanged(control) : *i = ItemAt(1) : Expect("colour field", *i\s$[#K_Color], "#00FF0080") : Expect("the slider follows", Str(AUI::ControlGetValue(FieldOf(#K_Color, 2))), "50")
  AUI::ControlSetText(control, "#00F") : FieldChanged(control) : Expect("half typed colour", *i\s$[#K_Color], "#00FF0080")
  control = FieldOf(#K_Color, 2) : AUI::ControlSetValue(control, 100) : FieldChanged(control) : Expect("opacity", *i\s$[#K_Color], "#00FF00")
  control = FieldOf(#K_Radius) : AUI::ControlSetValue(control, 125) : FieldChanged(control) : Expect("number field", *i\s$[#K_Radius], "12.5")
  Command("all") : BuildInspector() : Expect("common properties only", Str(Bool(FieldOf(#K_Radius) = 0 And FieldOf(#K_Color, 1) <> 0)), "1") : control = FieldOf(#K_Color, 1) : AUI::ControlSetText(control, "#112233") : FieldChanged(control)
  *i = ItemAt(1) : before$ = *i\s$[#K_Color] : *i = ItemAt(2) : Expect("both get the colour", before$ + *i\s$[#K_Color], "#112233#112233")
  SelectNone() : AddAt(#T_Text, 100, 100) : BuildInspector() : control = FieldOf(#K_Text, 4) : AUI::ControlSetValue(control, 2) : FieldChanged(control) : *i = ItemAt(SelFirst()) : Expect("insert a value", Str(Bool(FindString(*i\s$[#K_Text], "{cpu.temp}") > 0)), "1")
  control = FieldOf(#K_Font) : For i = 0 To AUI::ListCount(control) - 1 : If AUI::ListGetText(control, i) = "Arial" : AUI::ControlSetValue(control, i) : EndIf : Next : FieldChanged(control) : Expect("font", *i\s$[#K_Font], "Arial")
  Save(@doc, path$) : before$ = Text(@doc) : NewDesign() : Expect("save and open", Str(OpenDesign(path$)) + Str(Bool(Text(@doc) = before$)), "11") : Expect("no change yet", Str(Bool(history$(histPos) = saved$)), "1") : DeleteFile(path$)
  SetJson(#True) : AUI::ControlSetText(editor, "{ broken") : JsonChanged() : Expect("broken JSON changes nothing", Text(@doc), before$) : AUI::ControlSetText(editor, ReplaceString(before$, "#112233", "#445566")) : JsonChanged() : *i = ItemAt(1) : Expect("JSON is taken over", *i\s$[#K_Color], "#445566") : SetJson(#False)
  image = CreateImage(#PB_Any, 800, 400, 32, RGBA(9, 8, 7, 255)) : SaveImage(image, png$, #PB_ImagePlugin_PNG) : i = Items() : AddPicture(png$, 210, 130) : Expect("a picture keeps its proportions", Str(Items() - i) + "," + PlaceOf(Items() - 1), "1,0,25,420,210")
  Command("background") : *i = ItemAt(0) : Expect("background", Str(Items() - i) + *i\s$[#K_Image], "0images/DeskMeter test.png") : AddPicture(png$, 100, 100) : *i = ItemAt(Items() - 1) : Expect("the same picture is copied only once", *i\s$[#K_Image], "images/DeskMeter test.png")
  DeleteFile(folder$ + "images\DeskMeter test.png") : DeleteFile(png$)
  SetLive(1) : Wait_(3500) : before$ = HW::v\cpuName$ + HW::v\gpuName$ + Str(HW::v\cores) + Str(HW::v\ramTotal) : Expect("live values", Str(Bool(HW::v\ready And HW::v\cores = HW::CoreCount() And HW::v\ramTotal > 0 And HW::topCount(HW::#TopRam) > 0)), "1")
  For i = 1 To 5 : SetLive(0) : Wait_(150) : SetLive(1) : Wait_(150) : Next : SetLive(0) : Wait_(1500) : Expect("invented values again", Str(HW::v\cores) + HW::top(0, 0)\name$, "32blender")
  SetLive(1) : Wait_(2500) : Expect("the real names are back", HW::v\cpuName$ + HW::v\gpuName$ + Str(HW::v\cores) + Str(HW::v\ramTotal), before$) : SetLive(0)
  Expect("no property without a type", Str(Bool(SKIN::Set(ItemAt(0), #K_Value, "cpu") = 0)), "1")
  i = CreateFile(#PB_Any, file$) : WriteString(i, report$ + Str(tests - failed) + " of " + Str(tests) + " passed" + #CRLF$, #PB_UTF8) : CloseFile(i)
EndProcedure

; --- Main program ---

Define event, mode$ = ProgramParameter(0), edit$ = GetPathPart(ProgramFilename()) + "Edit.txt", first$, fileNumber
If AUI::Init() = 0 : MessageRequester(#App, "AsmUI does not start, error " + Str(AUI::LastError())) : End 1 : EndIf
AUI::ThemeSet(AUI::#Theme_Dark)
Setup(folder$) : CollectFonts() : Demo(demoSecond) : Samples() : Clear(@doc) : BuildWindow()
If mode$ = "/test" : testing = #True : Test(ProgramParameter(1)) : End Bool(failed > 0) : EndIf
If mode$ = "/shot"
  If ProgramParameter(2) : OpenDesign(folder$ + ProgramParameter(2) + ".json") : Else : NewDesign() : EndIf
  If ProgramParameter(3) : Wait_(100) : SelectOnly(Val(ProgramParameter(3))) : PostEvent(#Ev_Selected) : EndIf
  Wait_(600) : PostEvent(#Ev_Place) : Wait_(200) : Shot(ProgramParameter(1)) : End
EndIf
If FileSize(edit$) > 0 ; DeskMeter tells which design is on the desktop
  fileNumber = ReadFile(#PB_Any, edit$) : ReadStringFormat(fileNumber) : first$ = folder$ + GetFilePart(ReadString(fileNumber, #PB_UTF8)) : CloseFile(fileNumber) : DeleteFile(edit$)
EndIf
If mode$ And FileSize(mode$) > 0 : first$ = mode$ : EndIf
If FileSize(first$) <= 0 : first$ = folder$ + "Orbit.json" : EndIf
If OpenDesign(first$) = 0 : NewDesign() : EndIf
AddWindowTimer(0, 1, 1000) : HideWindow(0, #False) : AUI::ControlFocus(canvas) : PostEvent(#Ev_Place)
Repeat
  event = WaitWindowEvent()
  If event = #PB_Event_CloseWindow : If MaySwitch() : Break : EndIf : Else : Handle(event) : EndIf
ForEver
HideWindow(0, #True)
If started : HW::Stop() : EndIf
AUI::Shutdown()
