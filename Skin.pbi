; Skin.pbi - designs for DeskMeter: loads, saves and paints them. Author: ZebnClaude
;
; A design is a JSON file in the folder "Skins". Its first item is the canvas, the others lie on it in the order of the file.
; DeskMeter and the designer use the same procedures, so a design looks the same in both.
;
;   SKIN::Load(@doc, file$)                      ; False: SKIN::error$ tells why
;   HW::Lock() : SKIN::Paint(@doc, 0, 0, 1) : HW::Unlock()     ; in the paint event of a custom control
;
; To add a property: a constant #K_..., a line in Setup() and its name in the types that use it. The file format and the
; designer follow by themselves.
UsePNGImageDecoder() : UseJPEGImageDecoder()

DeclareModule TXT
  Declare.s Bytes(value.d, digits = 4) ; four digits, like 23.37 GB or 0.000 kB
  Declare.s Short(value.d) ; 480.2 kB
  Declare.s Bits(value.d) ; bytes per second as bits, which count in steps of 1000
EndDeclareModule
Module TXT
  EnableExplicit
  Procedure.s Bytes(value.d, digits = 4)
    Protected unit = 1, decimals
    value / 1024
    While value >= 1000 And unit < 4 : value / 1024 : unit + 1 : Wend
    decimals = digits - 1
    If value >= 100 : decimals = digits - 3 : ElseIf value >= 10 : decimals = digits - 2 : EndIf
    If decimals < 0 : decimals = 0 : EndIf
    ProcedureReturn StrD(value, decimals) + " " + StringField("kB,MB,GB,TB", unit, ",")
  EndProcedure
  Procedure.s Short(value.d)
    Protected unit = 1
    value / 1024
    While value >= 1000 And unit < 4 : value / 1024 : unit + 1 : Wend
    ProcedureReturn StrD(value, 1) + " " + StringField("kB,MB,GB,TB", unit, ",")
  EndProcedure
  Procedure.s Bits(value.d)
    Protected unit = 1
    value * 8 / 1000
    While value >= 1000 And unit < 3 : value / 1000 : unit + 1 : Wend
    ProcedureReturn StrD(value, 1) + " " + StringField("kbit/s,Mbit/s,Gbit/s", unit, ",")
  EndProcedure
EndModule

DeclareModule SKIN
  Enumeration ; types of items
    #T_Canvas
    #T_Text
    #T_Digits
    #T_Box
    #T_Image
    #T_Bar
    #T_Ring
    #T_Dial
    #T_Graph
    #T_Cores
    #T_List
    #T_Drives
    #Types
  EndEnumeration
  Enumeration ; properties
    #K_Name
    #K_Author
    #K_X
    #K_Y
    #K_W
    #K_H
    #K_Text
    #K_Value
    #K_Value2
    #K_List
    #K_Style
    #K_Shape
    #K_Show
    #K_Min
    #K_Max
    #K_Dir
    #K_Start
    #K_Sweep
    #K_Thick
    #K_Segments
    #K_Gap
    #K_Columns
    #K_Rows
    #K_Major
    #K_Minor
    #K_Scale
    #K_Font
    #K_Size
    #K_Weight
    #K_Spacing
    #K_Italic
    #K_Align
    #K_VAlign
    #K_Slant
    #K_Color
    #K_Color2
    #K_Angle
    #K_Ink
    #K_Track
    #K_Radius
    #K_Border
    #K_BorderWidth
    #K_Glow
    #K_Warn
    #K_WarnColor
    #K_Hot
    #K_HotColor
    #K_Image
    #K_Fit
    #K_Alpha
    #K_Rainbow
    #K_Details
    #Props
  EndEnumeration
  Enumeration ; kinds of properties
    #Kind_Number
    #Kind_Text
    #Kind_Color
    #Kind_Choice
    #Kind_Value
    #Kind_Font
    #Kind_File
    #Kind_Switch
  EndEnumeration

  Structure PROP
    key$ ; in the file
    label$ ; in the designer
    kind.l
    min.d
    max.d
    choices$
  EndStructure
  Structure TYPE
    key$
    label$
    help$
    order$ ; the properties, separated by ;
    has.a[#Props]
    d$[#Props] ; defaults
  EndStructure
  Structure ITEM
    type.l
    s$[#Props]
    n.d[#Props] ; the same as a number: value, colour (0 = none), index of the choice
  EndStructure
  Structure DOC
    file$
    stamp.q ; date of the file
    List item.ITEM()
  EndStructure

  Global Dim prop.PROP(#Props - 1)
  Global Dim type.TYPE(#Types - 1)
  Global error$, folder$ ; where the pictures are looked for
  Global hideIp = #True
  Global now ; the time that is shown, 0 = the present one
  #MaxItems = 500

  Declare Setup(folder$)
  Declare Clear(*doc.DOC) ; an empty canvas
  Declare Add(*doc.DOC, type) ; -> *ITEM with the defaults
  Declare Set(*item.ITEM, key, value$) ; checks the value and corrects it if necessary
  Declare Load(*doc.DOC, file$)
  Declare Parse(*doc.DOC, json$)
  Declare.s Text(*doc.DOC) ; the file as text
  Declare Save(*doc.DOC, file$)
  Declare Paint(*doc.DOC, left.f, top.f, scale.f, mark = #False) ; HW has to be locked. mark = show where a picture is missing
  Declare.d Number(name$) ; -1 = unknown
  Declare.s Show(name$, format$ = "")
  Declare.s Fill(text$) ; "CPU {cpu} %" -> "CPU 37 %"
  Declare.s Names() ; all values: name|description, separated by #LF$
  Declare.s FilePath(name$) ; full path of a picture, "" if it is not allowed or missing
  Declare Demo(second) ; invented values, while HW is not running
  Declare ColorOf(text$) ; "#RRGGBB" or "#RRGGBBAA" -> colour for AsmUI, 0 = none
  Declare.s ColorText(color.l)
  Declare Mix(from.l, till.l, part.f)
EndDeclareModule

Module SKIN
  EnableExplicit
  Import "kernel32.lib"
    GetTickCount64.q()
  EndImport

  Global S.f, OX.f, OY.f ; scale and origin of the design that is painted
  Global clipX.f, clipY.f, clipW.f, clipH.f
  Global NewMap fonts.i()
  Structure PICTURE
    handle.i
    used.q
  EndStructure
  Global NewMap pictures.PICTURE()

  ; --- Properties and types ---

  Procedure P(id, key$, label$, kind, min.d = 0, max.d = 0, choices$ = "")
    prop(id)\key$ = key$ : prop(id)\label$ = label$ : prop(id)\kind = kind : prop(id)\min = min : prop(id)\max = max : prop(id)\choices$ = choices$
  EndProcedure

  Procedure KeyOf(key$)
    Protected i
    For i = 0 To #Props - 1 : If prop(i)\key$ = key$ : ProcedureReturn i : EndIf : Next
    ProcedureReturn -1
  EndProcedure

  Procedure T(id, key$, label$, help$, list$)
    Protected i, part$, k
    type(id)\key$ = key$ : type(id)\label$ = label$ : type(id)\help$ = help$ : type(id)\order$ = ""
    If id <> #T_Canvas : list$ = "x=20;y=20;" + list$ : EndIf
    For i = 1 To CountString(list$, ";") + 1
      part$ = StringField(list$, i, ";") : k = KeyOf(StringField(part$, 1, "="))
      CompilerIf #PB_Compiler_Debugger : If k < 0 : Debug "unknown property " + part$ : EndIf : CompilerEndIf
      If k < 0 : Continue : EndIf
      type(id)\has[k] = #True : type(id)\d$[k] = Mid(part$, FindString(part$, "=") + 1) : type(id)\order$ + StringField(part$, 1, "=") + ";"
    Next
  EndProcedure

  Procedure Setup(newFolder$)
    folder$ = newFolder$
    P(#K_Name, "name", "Name", #Kind_Text) : P(#K_Author, "author", "Author", #Kind_Text)
    P(#K_X, "x", "Left", #Kind_Number, -4000, 4000) : P(#K_Y, "y", "Top", #Kind_Number, -4000, 4000)
    P(#K_W, "w", "Width", #Kind_Number, 1, 4000) : P(#K_H, "h", "Height", #Kind_Number, 1, 4000)
    P(#K_Text, "text", "Text", #Kind_Text) : P(#K_Value, "value", "Value", #Kind_Value) : P(#K_Value2, "value2", "Second value", #Kind_Value)
    P(#K_List, "list", "Programs by", #Kind_Choice, 0, 0, "cpu,gpu,io,ram,vram") : P(#K_Style, "style", "Style", #Kind_Choice, 0, 0, "line,area,bars,mirror")
    P(#K_Shape, "shape", "Shape", #Kind_Choice, 0, 0, "bars,tiles,hex,radial,list") : P(#K_Show, "show", "Show", #Kind_Choice, 0, 0, "both,percent,size")
    P(#K_Min, "min", "Lowest", #Kind_Number, -1e12, 1e12) : P(#K_Max, "max", "Highest (0 = by itself)", #Kind_Number, -1e12, 1e12)
    P(#K_Dir, "dir", "Direction", #Kind_Choice, 0, 0, "right,left,up,down")
    P(#K_Start, "start", "Start angle", #Kind_Number, -360, 360) : P(#K_Sweep, "sweep", "Sweep", #Kind_Number, -360, 360)
    P(#K_Thick, "thick", "Thickness", #Kind_Number, 0.2, 500) : P(#K_Segments, "segments", "Segments (0 = solid)", #Kind_Number, 0, 200) : P(#K_Gap, "gap", "Gap", #Kind_Number, 0, 100)
    P(#K_Columns, "columns", "Columns (0 = by itself)", #Kind_Number, 0, 100) : P(#K_Rows, "rows", "Rows", #Kind_Number, 1, 40)
    P(#K_Major, "major", "Large ticks", #Kind_Number, 0, 60) : P(#K_Minor, "minor", "Small ticks between", #Kind_Number, 0, 20) : P(#K_Scale, "scale", "Numbers divided by (0 = none)", #Kind_Number, 0, 1e9)
    P(#K_Font, "font", "Font", #Kind_Font) : P(#K_Size, "size", "Font size", #Kind_Number, 4, 500) : P(#K_Weight, "weight", "Weight", #Kind_Number, 100, 900) : P(#K_Spacing, "spacing", "Letter spacing", #Kind_Number, -20, 60)
    P(#K_Italic, "italic", "Italic", #Kind_Switch) : P(#K_Align, "align", "Align", #Kind_Choice, 0, 0, "left,center,right") : P(#K_VAlign, "valign", "Vertical", #Kind_Choice, 0, 0, "top,middle,bottom")
    P(#K_Slant, "slant", "Slant", #Kind_Number, -30, 30)
    P(#K_Color, "color", "Color", #Kind_Color) : P(#K_Color2, "color2", "Second color", #Kind_Color) : P(#K_Angle, "angle", "Gradient angle", #Kind_Number, -360, 360)
    P(#K_Ink, "ink", "Text color", #Kind_Color) : P(#K_Track, "track", "Empty part", #Kind_Color)
    P(#K_Radius, "radius", "Corner radius", #Kind_Number, 0, 2000) : P(#K_Border, "border", "Border color", #Kind_Color) : P(#K_BorderWidth, "borderwidth", "Border width", #Kind_Number, 0, 100) : P(#K_Glow, "glow", "Glow", #Kind_Number, 0, 60)
    P(#K_Warn, "warn", "Warning from (0 = off)", #Kind_Number, 0, 1e12) : P(#K_WarnColor, "warncolor", "Warning color", #Kind_Color) : P(#K_Hot, "hot", "Alarm from (0 = off)", #Kind_Number, 0, 1e12) : P(#K_HotColor, "hotcolor", "Alarm color", #Kind_Color)
    P(#K_Image, "image", "Picture", #Kind_File) : P(#K_Fit, "fit", "Fit", #Kind_Choice, 0, 0, "cover,contain,stretch,tile") : P(#K_Alpha, "alpha", "Picture opacity %", #Kind_Number, 0, 100)
    P(#K_Rainbow, "rainbow", "Rainbow rows", #Kind_Switch) : P(#K_Details, "details", "All details", #Kind_Switch)

    Protected levels$ = ";warn=0;warncolor=#FFB020;hot=0;hotcolor=#FF4040"
    T(#T_Canvas, "canvas", "Canvas", "The background of the design", "name=My design;author=;w=420;h=260;color=#10141C;color2=none;angle=180;image=;fit=cover;alpha=100;radius=12;border=none;borderwidth=1")
    T(#T_Text, "text", "Text", "Text with values, such as CPU {cpu} %", "w=160;h=28;text=CPU {cpu} %;font=Segoe UI;size=16;weight=400;spacing=0;italic=0;align=left;valign=middle;color=#FFFFFF;glow=0;value=" + levels$)
    T(#T_Digits, "digits", "LED digits", "A seven-segment display", "w=140;h=48;text={cpu};align=right;color=#FF5030;track=#FFFFFF12;thick=5;slant=6;glow=0;value=" + levels$)
    T(#T_Box, "box", "Box", "Area, circle, line or frame", "w=140;h=80;color=#FFFFFF18;color2=none;angle=180;radius=8;border=none;borderwidth=1;glow=0")
    T(#T_Image, "image", "Picture", "PNG, JPEG or BMP, also transparent", "w=140;h=100;image=;fit=contain;alpha=100;radius=0")
    T(#T_Bar, "bar", "Bar", "Solid or in segments, in four directions", "w=180;h=14;value=cpu;min=0;max=100;dir=right;segments=0;gap=2;radius=4;color=#40C8FF;color2=none;track=#FFFFFF1C;glow=0" + levels$)
    T(#T_Ring, "ring", "Ring", "A round gauge", "w=120;h=120;value=cpu;min=0;max=100;start=-130;sweep=260;thick=10;segments=0;gap=3;color=#40C8FF;color2=none;track=#FFFFFF1C;glow=0" + levels$)
    T(#T_Dial, "dial", "Dial", "Needle and scale, like a speedometer", "w=180;h=180;value=cpu;min=0;max=100;start=-130;sweep=260;major=10;minor=4;scale=1;thick=5;font=Bahnschrift;size=13;weight=400;color=#FF3A30;color2=#E8ECF0;ink=#E8ECF0;track=#202428;glow=0;hot=0;hotcolor=#FF3A30")
    T(#T_Graph, "graph", "Graph", "The last 100 values as a curve", "w=200;h=70;value=cpu;value2=;max=100;style=area;thick=1.5;segments=32;gap=2;color=#40C8FF;color2=#FFB020;track=none;glow=0")
    T(#T_Cores, "cores", "All cores", "Every thread of the processor", "w=220;h=80;shape=bars;columns=0;segments=0;gap=2;radius=2;thick=30;color=#40C8FF;color2=#FF4040;track=#FFFFFF14;rainbow=0")
    T(#T_List, "list", "Programs", "The busiest programs", "w=240;h=140;list=cpu;rows=6;show=percent;font=Segoe UI;size=12;weight=400;ink=#E8ECF0;color=#40C8FF;color2=none;track=none;rainbow=0")
    T(#T_Drives, "drives", "Drives", "All drives with their free space", "w=260;h=180;rows=5;columns=1;gap=14;font=Segoe UI;size=12;weight=400;ink=#E8ECF0;color=#40C8FF;color2=none;track=#FFFFFF1C;thick=6;radius=3;warn=85;warncolor=#FFB020;hot=95;hotcolor=#FF4040;details=0;rainbow=0")
  EndProcedure

  Procedure ColorOf(text$)
    Protected value.q, i
    text$ = UCase(RemoveString(Trim(text$), "#"))
    If Len(text$) = 6 : text$ + "FF" : EndIf
    If Len(text$) <> 8 : ProcedureReturn 0 : EndIf
    For i = 1 To 8 : If FindString("0123456789ABCDEF", Mid(text$, i, 1)) = 0 : ProcedureReturn 0 : EndIf : Next
    value = Val("$" + text$)
    If value & $FF = 0 : ProcedureReturn 0 : EndIf
    ProcedureReturn RGBA((value >> 24) & $FF, (value >> 16) & $FF, (value >> 8) & $FF, value & $FF)
  EndProcedure

  Procedure.s ColorText(color.l)
    Protected result$
    If Alpha(color) = 0 : ProcedureReturn "none" : EndIf
    result$ = "#" + RSet(Hex(Red(color)), 2, "0") + RSet(Hex(Green(color)), 2, "0") + RSet(Hex(Blue(color)), 2, "0")
    If Alpha(color) < 255 : result$ + RSet(Hex(Alpha(color)), 2, "0") : EndIf
    ProcedureReturn result$
  EndProcedure

  Procedure.s Plain(value.d) ; 12.50 -> 12.5
    Protected text$ = StrD(value, 3)
    While Right(text$, 1) = "0" : text$ = Left(text$, Len(text$) - 1) : Wend
    If Right(text$, 1) = "." : text$ = Left(text$, Len(text$) - 1) : EndIf
    If text$ = "-0" : text$ = "0" : EndIf
    ProcedureReturn text$
  EndProcedure

  Procedure Set(*item.ITEM, key, value$)
    Protected number.d, i, choices$, color.l ; .l, so it compares equal to the colours in the paint procedures
    If *item = 0 Or key < 0 Or key >= #Props Or type(*item\type)\has[key] = 0 : ProcedureReturn #False : EndIf
    Select prop(key)\kind
      Case #Kind_Number
        number = ValD(value$)
        If IsNAN(number) Or IsInfinity(number) : number = 0 : EndIf
        If number < prop(key)\min : number = prop(key)\min : ElseIf number > prop(key)\max : number = prop(key)\max : EndIf
        If *item\type = #T_Canvas And (key = #K_W Or key = #K_H) And number < 40 : number = 40 : EndIf
        *item\n[key] = number : *item\s$[key] = Plain(number)
      Case #Kind_Color
        color = ColorOf(value$) : *item\n[key] = color : *item\s$[key] = ColorText(color)
      Case #Kind_Choice
        choices$ = prop(key)\choices$ : *item\n[key] = -1
        For i = 1 To CountString(choices$, ",") + 1 : If StringField(choices$, i, ",") = LCase(Trim(value$)) : *item\n[key] = i - 1 : *item\s$[key] = StringField(choices$, i, ",") : EndIf : Next
        If *item\n[key] < 0
          If value$ = type(*item\type)\d$[key] : *item\n[key] = 0 : *item\s$[key] = StringField(choices$, 1, ",") : Else : ProcedureReturn Set(*item, key, type(*item\type)\d$[key]) : EndIf
        EndIf
      Case #Kind_Switch
        *item\n[key] = Bool(ValD(value$) = 1 Or LCase(value$) = "true") : *item\s$[key] = Str(*item\n[key])
      Case #Kind_Value : *item\s$[key] = LCase(Trim(value$))
      Default : *item\s$[key] = value$
    EndSelect
    ProcedureReturn #True
  EndProcedure

  Procedure Add(*doc.DOC, type)
    Protected *item.ITEM, i
    LastElement(*doc\item()) : *item = AddElement(*doc\item()) : *item\type = type
    For i = 0 To #Props - 1 : If type(type)\has[i] : Set(*item, i, type(type)\d$[i]) : EndIf : Next
    ProcedureReturn *item
  EndProcedure

  Procedure Clear(*doc.DOC)
    ClearList(*doc\item()) : *doc\file$ = "" : *doc\stamp = 0
    ProcedureReturn Add(*doc, #T_Canvas)
  EndProcedure

  ; --- File ---

  Procedure.s Quote(text$)
    text$ = ReplaceString(ReplaceString(text$, "\", "\\"), #DQUOTE$, "\" + #DQUOTE$)
    text$ = ReplaceString(ReplaceString(ReplaceString(text$, #CR$, ""), #LF$, "\n"), #TAB$, "\t")
    ProcedureReturn #DQUOTE$ + text$ + #DQUOTE$
  EndProcedure

  Procedure.s Members(*item.ITEM) ; only what differs from the defaults, and always the place and size
    Protected i, key, result$, order$ = type(*item\type)\order$, key$
    For i = 1 To CountString(order$, ";")
      key$ = StringField(order$, i, ";") : key = KeyOf(key$)
      If *item\s$[key] = type(*item\type)\d$[key] And key > #K_H : Continue : EndIf
      If result$ : result$ + ", " : EndIf
      Select prop(key)\kind
        Case #Kind_Number : result$ + Quote(key$) + ": " + *item\s$[key]
        Case #Kind_Switch : result$ + Quote(key$) + ": " + StringField("false,true", *item\n[key] + 1, ",")
        Default : result$ + Quote(key$) + ": " + Quote(*item\s$[key])
      EndSelect
    Next
    ProcedureReturn result$
  EndProcedure

  Procedure.s Text(*doc.DOC)
    Protected result$, first = #True
    PushListPosition(*doc\item())
    ForEach *doc\item()
      If ListIndex(*doc\item()) = 0
        result$ = "{" + #CRLF$ + "  " + Quote("format") + ": " + Quote("DeskMeter design 1") + "," + #CRLF$ + "  " + Quote("canvas") + ": { " + Members(*doc\item()) + " }," + #CRLF$ + "  " + Quote("items") + ": ["
      Else
        If first = 0 : result$ + "," : EndIf
        result$ + #CRLF$ + "    { " + Quote("type") + ": " + Quote(type(*doc\item()\type)\key$) + ", " + Members(*doc\item()) + " }" : first = #False
      EndIf
    Next
    PopListPosition(*doc\item())
    ProcedureReturn result$ + #CRLF$ + "  ]" + #CRLF$ + "}" + #CRLF$
  EndProcedure

  Procedure Take(*item.ITEM, object)
    Protected key, value$, member
    If ExamineJSONMembers(object)
      While NextJSONMember(object)
        key = KeyOf(LCase(JSONMemberKey(object))) : member = JSONMemberValue(object)
        If key < 0 : Continue : EndIf ; from a newer version
        Select JSONType(member)
          Case #PB_JSON_Number : value$ = StrD(GetJSONDouble(member), 4)
          Case #PB_JSON_String : value$ = GetJSONString(member)
          Case #PB_JSON_Boolean : value$ = Str(GetJSONBoolean(member))
          Default : Continue
        EndSelect
        Set(*item, key, value$)
      Wend
    EndIf
  EndProcedure

  Procedure Parse(*doc.DOC, json$)
    Protected json = ParseJSON(#PB_Any, json$), root, canvas, items, i, k, one, type$, new.DOC, *item
    If json = 0 : error$ = "Line " + Str(JSONErrorLine()) + ": " + JSONErrorMessage() : ProcedureReturn #False : EndIf
    root = JSONValue(json) : error$ = ""
    If JSONType(root) = #PB_JSON_Object : canvas = GetJSONMember(root, "canvas") : items = GetJSONMember(root, "items") : EndIf
    If canvas = 0 Or JSONType(canvas) <> #PB_JSON_Object : error$ = "This is no design: the part " + #DQUOTE$ + "canvas" + #DQUOTE$ + " is missing"
    Else
      *item = Clear(@new) : Take(*item, canvas)
      If items And JSONType(items) = #PB_JSON_Array
        For i = 0 To JSONArraySize(items) - 1
          one = GetJSONElement(items, i) : If JSONType(one) <> #PB_JSON_Object Or i >= #MaxItems : Continue : EndIf
          k = GetJSONMember(one, "type") : type$ = "" : If k And JSONType(k) = #PB_JSON_String : type$ = LCase(GetJSONString(k)) : EndIf
          For k = 1 To #Types - 1
            If type(k)\key$ = type$ : *item = Add(@new, k) : Take(*item, one) : Break : EndIf
          Next
        Next
      EndIf
      CopyList(new\item(), *doc\item())
    EndIf
    FreeJSON(json)
    ProcedureReturn Bool(error$ = "")
  EndProcedure

  Procedure Load(*doc.DOC, file$)
    Protected file, text$
    If FileSize(file$) > 2000000 : error$ = "The file is too big" : ProcedureReturn #False : EndIf
    file = ReadFile(#PB_Any, file$, #PB_File_SharedRead | #PB_File_SharedWrite)
    If file = 0 : error$ = "The file cannot be opened" : ProcedureReturn #False : EndIf
    ReadStringFormat(file) : text$ = ReadString(file, #PB_UTF8 | #PB_File_IgnoreEOL) : CloseFile(file)
    If Parse(*doc, text$) = 0 : ProcedureReturn #False : EndIf
    *doc\file$ = file$ : *doc\stamp = GetFileDate(file$, #PB_Date_Modified)
    ProcedureReturn #True
  EndProcedure

  Procedure Save(*doc.DOC, file$) ; first beside it, so a full disk does not destroy the old file
    Protected file = CreateFile(#PB_Any, file$ + ".new"), text$ = Text(*doc), good
    If file : good = WriteString(file, text$, #PB_UTF8) : CloseFile(file) : EndIf
    If good : good = MoveFileEx_(file$ + ".new", file$, 1) : EndIf ; 1 = replace
    If good = 0 : error$ = "The file cannot be written" : DeleteFile(file$ + ".new") : ProcedureReturn #False : EndIf
    *doc\file$ = file$ : *doc\stamp = GetFileDate(file$, #PB_Date_Modified)
    ProcedureReturn #True
  EndProcedure

  Procedure.s FilePath(name$)
    name$ = ReplaceString(Trim(name$), "/", "\")
    If name$ = "" Or Left(name$, 2) = "\\" Or FindString(name$, "\\") Or FindString(name$, "..") : ProcedureReturn "" : EndIf ; a design from someone else must not reach into the network
    If Mid(name$, 2, 1) <> ":" : name$ = folder$ + LTrim(name$, "\") : EndIf
    If FileSize(name$) <= 0 : ProcedureReturn "" : EndIf
    ProcedureReturn name$
  EndProcedure

  ; --- Values ---

  Procedure.s Names()
    Protected n$ = "cpu|CPU load %,cpu.temp|CPU temperature °C,cpu.clock|CPU clock MHz,cpu.name|CPU name,cpu.cores|Number of threads,core.1|Load of thread 1 %,cores|All threads (graph only),"
    n$ + "gpu|GPU load %,gpu.temp|GPU temperature °C,gpu.clock|GPU clock MHz,gpu.memclock|GPU memory clock MHz,gpu.fan|GPU fan,gpu.name|GPU name,"
    n$ + "ram|Memory used %,ram.used|Memory used,ram.free|Memory free,ram.total|Memory total,page|Page file used %,page.used|Page file used,page.free|Page file free,page.total|Page file total,"
    n$ + "vram|Graphics memory used %,vram.used|Graphics memory used,vram.free|Graphics memory free,vram.total|Graphics memory total,"
    n$ + "net.down|Download,net.up|Upload,net.down.bits|Download in bits,net.up.bits|Upload in bits,net.peak|Highest speed in bits,net.down.now|Received since start,net.up.now|Sent since start,net.down.total|Received in total,net.up.total|Sent in total,"
    n$ + "ping|Ping ms,net.name|Network adapter,net.kind|Kind of connection,net.ip|Own IP address,net.external|External IP address,"
    n$ + "io|Disk traffic of programs,disk.read|Disks read,disk.write|Disks write,disk.busy|Busiest disk %,drive.C|Drive C used %,drive.C.free|Drive C free,drive.C.used|Drive C used,drive.C.total|Drive C size,drive.C.busy|Drive C busy %,drive.C.read|Drive C reads,drive.C.write|Drive C writes,"
    n$ + "top.cpu.1.name|Busiest program,top.cpu.1.percent|Its CPU load %,top.ram.1.name|Program with most memory,top.ram.1.size|Its memory,"
    n$ + "time|Time,date|Date,weekday|Day of the week,hour|Hour with minutes 0-12,minute|Minute 0-60,second|Second,uptime|Time since start of Windows"
    ProcedureReturn ReplaceString(n$, ",", #LF$)
  EndProcedure

  Procedure FindDrive(name$)
    Protected index = Val(name$)
    ForEach HW::drive()
      If (index And ListIndex(HW::drive()) = index - 1) Or UCase(Left(HW::drive()\letter$, 1)) = UCase(name$) : ProcedureReturn #True : EndIf
    Next
  EndProcedure

  Procedure.d Part(used.d, total.d)
    If total <= 0 : ProcedureReturn -1 : EndIf
    ProcedureReturn 100 * used / total
  EndProcedure

  Procedure Clock() : If now : ProcedureReturn now : EndIf : ProcedureReturn Date() : EndProcedure

  Procedure.d Number(name$)
    Protected value.d = -1, i, a$ = StringField(name$, 1, "."), b$ = StringField(name$, 2, "."), c$ = StringField(name$, 3, "."), time
    Select name$
      Case "cpu" : value = HW::v\cpu
      Case "cpu.temp" : value = HW::v\cpuTemp
      Case "cpu.clock" : value = HW::v\cpuClock
      Case "cpu.cores" : value = HW::v\cores
      Case "gpu" : value = HW::v\gpu
      Case "gpu.temp" : value = HW::v\gpuTemp
      Case "gpu.clock" : value = HW::v\gpuClock
      Case "gpu.memclock" : value = HW::v\gpuMemoryClock
      Case "gpu.fan" : value = HW::v\gpuFan
      Case "ram" : value = Part(HW::v\ramUsed, HW::v\ramTotal)
      Case "ram.used" : value = HW::v\ramUsed
      Case "ram.free" : value = HW::v\ramTotal - HW::v\ramUsed
      Case "ram.total" : value = HW::v\ramTotal
      Case "page" : value = Part(HW::v\pageUsed, HW::v\pageTotal)
      Case "page.used" : value = HW::v\pageUsed
      Case "page.free" : value = HW::v\pageTotal - HW::v\pageUsed
      Case "page.total" : value = HW::v\pageTotal
      Case "vram" : value = Part(HW::v\vramUsed, HW::v\vramTotal)
      Case "vram.used" : value = HW::v\vramUsed
      Case "vram.free" : value = HW::v\vramTotal - HW::v\vramUsed
      Case "vram.total" : value = HW::v\vramTotal
      Case "net.down", "net.down.bits" : value = HW::v\netDown
      Case "net.up", "net.up.bits" : value = HW::v\netUp
      Case "net.peak" : value = HW::v\netPeak
      Case "net.down.now" : value = HW::v\netSessionDown
      Case "net.up.now" : value = HW::v\netSessionUp
      Case "net.down.total" : value = HW::v\netTotalDown
      Case "net.up.total" : value = HW::v\netTotalUp
      Case "ping" : value = HW::v\ping
      Case "io" : value = HW::history(HW::#H_Io, (HW::place + HW::#Points - 1) % HW::#Points)
      Case "disk.read" : value = 0 : ForEach HW::drive() : value + HW::drive()\read : Next
      Case "disk.write" : value = 0 : ForEach HW::drive() : value + HW::drive()\write : Next
      Case "disk.busy" : value = 0 : ForEach HW::drive() : If HW::drive()\busy > value : value = HW::drive()\busy : EndIf : Next
      Case "hour" : time = Clock() : i = Hour(time) % 12 : value = i + Minute(time) / 60.0
      Case "minute" : time = Clock() : value = Minute(time) + Second(time) / 60.0
      Case "second" : value = Second(Clock())
      Case "uptime" : value = GetTickCount64() / 1000
      Default
        Select a$
          Case "core" : i = Val(b$) - 1 : If i >= 0 And i < HW::v\cores : value = HW::core(i) : EndIf
          Case "drive"
            If FindDrive(b$)
              Select c$
                Case "" : value = Part(HW::drive()\total - HW::drive()\free, HW::drive()\total)
                Case "free" : value = HW::drive()\free
                Case "used" : value = HW::drive()\total - HW::drive()\free
                Case "total" : value = HW::drive()\total
                Case "busy" : value = HW::drive()\busy
                Case "read" : value = HW::drive()\read
                Case "write" : value = HW::drive()\write
              EndSelect
            EndIf
          Case "top"
            time = FindString("cpu ,gpu ,io  ,ram ,vram", LSet(b$, 4)) : i = Val(c$) - 1
            If time And b$ : time = (time - 1) / 5 : If i >= 0 And i < HW::topCount(time)
              If StringField(name$, 4, ".") = "percent" : value = HW::top(time, i)\percent : ElseIf StringField(name$, 4, ".") = "size" : value = HW::top(time, i)\size : EndIf
            EndIf : EndIf
        EndSelect
    EndSelect
    ProcedureReturn value
  EndProcedure

  Procedure.s Show(name$, format$ = "")
    Protected value.d, factor.d = ValD(StringField(name$, 2, "/")), last$, result$, i, time = Clock()
    name$ = LCase(Trim(StringField(name$, 1, "/"))) : last$ = StringField(name$, CountString(name$, ".") + 1, ".")
    Select name$
      Case "time" : If format$ = "" : format$ = "%hh:%ii" : EndIf : ProcedureReturn FormatDate(format$, time)
      Case "date" : If format$ = "" : format$ = "%dd.%mm.%yyyy" : EndIf : ProcedureReturn FormatDate(format$, time)
      Case "weekday" : ProcedureReturn StringField("Sunday,Monday,Tuesday,Wednesday,Thursday,Friday,Saturday", DayOfWeek(time) + 1, ",")
      Case "uptime" : i = GetTickCount64() / 60000
        If i >= 1440 : result$ = Str(i / 1440) + " d " : EndIf
        ProcedureReturn result$ + Str((i / 60) % 24) + ":" + RSet(Str(i % 60), 2, "0")
      Case "cpu.name" : ProcedureReturn HW::ShortName(HW::v\cpuName$)
      Case "gpu.name" : ProcedureReturn HW::ShortName(HW::v\gpuName$)
      Case "net.name" : ProcedureReturn HW::v\netName$
      Case "net.kind" : ProcedureReturn HW::v\netKind$
      Case "net.ip" : If hideIp : ProcedureReturn "hidden" : EndIf : ProcedureReturn HW::v\netIp$
      Case "net.external" : If HW::v\externalIp$ = "" : ProcedureReturn "not looked up" : ElseIf hideIp : ProcedureReturn "hidden" : EndIf : ProcedureReturn HW::v\externalIp$
    EndSelect
    If Left(name$, 4) = "top." And last$ = "name"
      i = FindString("cpu ,gpu ,io  ,ram ,vram", LSet(StringField(name$, 2, "."), 4))
      If i And Val(StringField(name$, 3, ".")) > 0 And Val(StringField(name$, 3, ".")) <= HW::topCount((i - 1) / 5) : ProcedureReturn HW::top((i - 1) / 5, Val(StringField(name$, 3, ".")) - 1)\name$ : EndIf
      ProcedureReturn ""
    EndIf
    value = Number(name$)
    If value < 0 : ProcedureReturn "n/a" : EndIf
    If factor > 0 : ProcedureReturn StrD(value / factor, Val(format$)) : EndIf
    Select name$
      Case "net.down.bits", "net.up.bits", "net.peak" : ProcedureReturn TXT::Bits(value)
      Case "net.down", "net.up", "io", "disk.read", "disk.write" : ProcedureReturn TXT::Short(value) + "/s"
      Case "gpu.fan" : If format$ = "" : ProcedureReturn StrD(value, 0) + HW::v\gpuFanUnit$ : EndIf
      Case "ram.used", "ram.free", "ram.total", "page.used", "page.free", "page.total", "vram.used", "vram.free", "vram.total", "net.down.now", "net.up.now", "net.down.total", "net.up.total" : ProcedureReturn TXT::Short(value)
    EndSelect
    If Left(name$, 6) = "drive." And (last$ = "read" Or last$ = "write") : ProcedureReturn TXT::Short(value) + "/s" : EndIf
    If (Left(name$, 6) = "drive." And (last$ = "free" Or last$ = "used" Or last$ = "total")) Or (Left(name$, 4) = "top." And last$ = "size") : ProcedureReturn TXT::Short(value) : EndIf
    If name$ = "ping" And format$ = "" : format$ = "1" : EndIf
    ProcedureReturn StrD(value, Val(format$))
  EndProcedure

  Procedure.s Fill(text$)
    Protected at, till, inner$, result$, colon
    Repeat
      at = FindString(text$, "{") : If at = 0 : Break : EndIf
      till = FindString(text$, "}", at) : If till = 0 : Break : EndIf
      inner$ = Mid(text$, at + 1, till - at - 1) : colon = FindString(inner$, ":")
      result$ + Left(text$, at - 1)
      If colon : result$ + Show(Left(inner$, colon - 1), Mid(inner$, colon + 1)) : Else : result$ + Show(inner$) : EndIf
      text$ = Mid(text$, till + 1)
    ForEver
    ProcedureReturn ReplaceString(result$ + text$, "n/a°", "n/a") ; a missing temperature has no degrees
  EndProcedure

  Procedure Series(name$) ; the curve that belongs to a value
    Select name$
      Case "cpu" : ProcedureReturn HW::#H_Cpu
      Case "gpu" : ProcedureReturn HW::#H_Gpu
      Case "io" : ProcedureReturn HW::#H_Io
      Case "ram" : ProcedureReturn HW::#H_Ram
      Case "vram" : ProcedureReturn HW::#H_Vram
      Case "net.down", "net.down.bits" : ProcedureReturn HW::#H_Down
      Case "net.up", "net.up.bits" : ProcedureReturn HW::#H_Up
      Case "disk.read" : ProcedureReturn HW::#H_Read
      Case "disk.write" : ProcedureReturn HW::#H_Write
    EndSelect
    If Left(name$, 5) = "core." And Val(Mid(name$, 6)) >= 1 And Val(Mid(name$, 6)) <= HW::#MaxCores : ProcedureReturn HW::#H_Core + Val(Mid(name$, 6)) - 1 : EndIf
    ProcedureReturn -1
  EndProcedure

  Procedure.f Wave(second.f, speed.f, low.f, high.f) : ProcedureReturn low + (high - low) * (0.5 + 0.3 * Sin(second * speed) + 0.2 * Sin(second * speed * 2.7 + 1)) : EndProcedure

  Procedure Demo(second)
    Protected i, k, t.f, names$ = "blender,firefox,PureBasic,game,vlc,explorer,obs64,dwm,steam,Code"
    HW::v\cores = 32 : HW::v\cpuName$ = "AMD Ryzen 9 5950X 16-Core Processor" : HW::v\gpuName$ = "NVIDIA GeForce GTX 1080 Ti" : HW::v\netName$ = "Realtek Gaming 2.5GbE" : HW::v\netKind$ = "Ethernet"
    HW::v\ramTotal = 63.9 * 1073741824 : HW::v\vramTotal = 11 * 1073741824 : HW::v\pageTotal = 9.5 * 1073741824 : HW::v\netPeak = 39000000 : HW::v\gpuFanUnit$ = " %"
    For k = 0 To HW::#Points - 1
      t = second - HW::#Points + 1 + k
      HW::history(HW::#H_Cpu, k) = Wave(t, 0.11, 18, 88) : HW::history(HW::#H_Gpu, k) = Wave(t, 0.07, 30, 99) : HW::history(HW::#H_Ram, k) = Wave(t, 0.02, 38, 52) : HW::history(HW::#H_Vram, k) = Wave(t, 0.03, 40, 78)
      HW::history(HW::#H_Down, k) = Pow(Wave(t, 0.23, 0, 1), 3) * 30000000 : HW::history(HW::#H_Up, k) = Pow(Wave(t, 0.31, 0, 1), 3) * 4000000
      HW::history(HW::#H_Read, k) = Pow(Wave(t, 0.37, 0, 1), 4) * 900000000 : HW::history(HW::#H_Write, k) = Pow(Wave(t, 0.29, 0, 1), 4) * 500000000 : HW::history(HW::#H_Io, k) = HW::history(HW::#H_Read, k) * 0.8
      For i = 0 To HW::v\cores - 1 : HW::history(HW::#H_Core + i, k) = Wave(t + i * 5, 0.13 + i * 0.004, 2, 100) : Next
    Next
    HW::place = 0 : k = HW::#Points - 1
    HW::v\cpu = HW::history(HW::#H_Cpu, k) : HW::v\gpu = HW::history(HW::#H_Gpu, k) : HW::v\ramUsed = HW::v\ramTotal * HW::history(HW::#H_Ram, k) / 100 : HW::v\vramUsed = HW::v\vramTotal * HW::history(HW::#H_Vram, k) / 100
    HW::v\pageUsed = HW::v\pageTotal * 0.12 : HW::v\netDown = HW::history(HW::#H_Down, k) : HW::v\netUp = HW::history(HW::#H_Up, k)
    For i = 0 To HW::v\cores - 1 : HW::core(i) = HW::history(HW::#H_Core + i, k) : Next
    HW::v\cpuTemp = 34 + HW::v\cpu * 0.4 : HW::v\cpuClock = 3600 + HW::v\cpu * 11 : HW::v\gpuTemp = 32 + HW::v\gpu * 0.45 : HW::v\gpuClock = 900 + HW::v\gpu * 10 : HW::v\gpuMemoryClock = 5508 : HW::v\gpuFan = 20 + HW::v\gpu * 0.4
    HW::v\ping = Wave(second, 0.4, 7, 14) : HW::v\pingFrom$ = "" : HW::v\netSessionDown = 1230000000 : HW::v\netSessionUp = 88000000 : HW::v\netTotalDown = 98400000000 : HW::v\netTotalUp = 9100000000 : HW::v\netIp$ = "192.168.1.20" : HW::v\externalIp$ = ""
    For k = 0 To HW::#TopVram
      HW::topCount(k) = 10
      For i = 0 To 9 : HW::top(k, i)\name$ = StringField(names$, (i + k * 3) % 10 + 1, ",") : HW::top(k, i)\percent = HW::v\cpu * 0.5 / Pow(1.7, i) : HW::top(k, i)\size = 4200000000 / Pow(1.6, i) : Next
    Next
    ClearList(HW::drive())
    For i = 1 To 5
      AddElement(HW::drive()) : HW::drive()\letter$ = Mid("CDEFG", i, 1) + ":" : HW::drive()\label$ = StringField("System,Games,Projects,Backup,Archive", i, ",")
      HW::drive()\total = Val(StringField("931,931,466,2794,3726", i, ",")) * 1073741824 : HW::drive()\free = HW::drive()\total * Val(StringField("35,19,46,12,4", i, ",")) / 100
      HW::drive()\busy = HW::core(i) / 3 : HW::drive()\read = HW::history(HW::#H_Read, 90 + i) / 5 : HW::drive()\write = HW::history(HW::#H_Write, 90 + i) / 5
    Next
    HW::v\ready = 1
  EndProcedure

  ; --- Drawing ---

  Procedure Mix(from.l, till.l, part.f)
    If part < 0 : part = 0 : ElseIf part > 1 : part = 1 : EndIf
    ProcedureReturn RGBA(Red(from) + (Red(till) - Red(from)) * part, Green(from) + (Green(till) - Green(from)) * part, Blue(from) + (Blue(till) - Blue(from)) * part, Alpha(from) + (Alpha(till) - Alpha(from)) * part)
  EndProcedure

  Procedure Fade(color.l, part.f) ; the same colour, more transparent
    Protected a = Alpha(color) * part
    If a < 1 : a = 1 : EndIf ; 0 would count as opaque
    ProcedureReturn RGBA(Red(color), Green(color), Blue(color), a)
  EndProcedure

  Procedure Level(*i.ITEM, value.d, key = #K_Color) ; the colour, or the one for warning or alarm
    If *i\n[#K_Hot] > 0 And value >= *i\n[#K_Hot] : ProcedureReturn *i\n[#K_HotColor] : EndIf
    If *i\n[#K_Warn] > 0 And value >= *i\n[#K_Warn] : ProcedureReturn *i\n[#K_WarnColor] : EndIf
    ProcedureReturn *i\n[key]
  EndProcedure

  Procedure Rainbow(index) ; the ten colours of the classic panels
    Protected c = Val("$" + StringField("70E070,FFFF48,FFA020,F03050,D848E0,A068F8,5088FF,38D8D8,70C048,C8FF30", index % 10 + 1, ","))
    ProcedureReturn RGBA((c >> 16) & $FF, (c >> 8) & $FF, c & $FF, 255)
  EndProcedure

  Procedure Rounded(x.f, y.f, w.f, h.f, r.f)
    If r > w / 2 : r = w / 2 : EndIf
    If r > h / 2 : r = h / 2 : EndIf
    If r < 0.3
      AUI::PathMove(x, y) : AUI::PathLine(x + w, y) : AUI::PathLine(x + w, y + h) : AUI::PathLine(x, y + h)
    Else
      AUI::PathArc(x + r, y + r, r, -90, 90) : AUI::PathArc(x + w - r, y + r, r, 0, 90) : AUI::PathArc(x + w - r, y + h - r, r, 90, 90) : AUI::PathArc(x + r, y + h - r, r, 180, 90)
    EndIf
    AUI::PathClose()
  EndProcedure

  Procedure Gradient(x.f, y.f, w.f, h.f, angle.f, color2.l) ; 180 = from top to bottom
    Protected dx.f = Sin(Radian(angle)), dy.f = -Cos(Radian(angle)), half.f = (Abs(dx) * w + Abs(dy) * h) / 2
    AUI::PathGradient(x + w / 2 - dx * half, y + h / 2 - dy * half, x + w / 2 + dx * half, y + h / 2 + dy * half, color2)
  EndProcedure

  Procedure Sector(cx.f, cy.f, outer.f, inner.f, start.f, sweep.f)
    AUI::PathArc(cx, cy, outer, start, sweep)
    If inner > 0.2 : AUI::PathArc(cx, cy, inner, start + sweep, -sweep) : Else : AUI::PathLine(cx, cy) : EndIf
    AUI::PathClose()
  EndProcedure

  Procedure SetFont(family$, weight, spacing.f, italic)
    Protected key$ = family$ + "|" + Str(weight) + "|" + StrF(spacing, 1) + "|" + Str(italic)
    If FindMapElement(fonts(), key$) = 0
      If MapSize(fonts()) > 200 : ForEach fonts() : AUI::ObjectFree(fonts()) : Next : ClearMap(fonts()) : EndIf
      fonts(key$) = AUI::FontCreate(family$, weight, spacing, AUI::#Font_Tabular | (Bool(italic) * AUI::#Font_Italic))
    EndIf
    AUI::PaintSetFont(fonts(key$))
  EndProcedure

  Procedure Letters(x.f, y.f, w.f, h.f, text$, color.l, flags, size.f, glow.f)
    Protected i, r.f
    If color = 0 Or text$ = "" : ProcedureReturn : EndIf
    If glow > 0
      For i = 0 To 47 ; a spiral, so no single copy stands out
        r = glow * Sqr((i + 1) / 48.0)
        AUI::PaintText(x + r * Cos(i * 2.4), y + r * Sin(i * 2.4), w, h, text$, Fade(color, 0.055 * (1.15 - r / glow)), flags, size)
      Next
    EndIf
    AUI::PaintText(x, y, w, h, text$, color, flags, size)
  EndProcedure

  Procedure Picture(file$, w.f, h.f, fit, radius.f) ; ready in the right size and shape
    Protected path$ = FilePath(file$), key$, image, target, k.f, tw, th, iw, ih, x, y, a.f, dx.f, dy.f, handle, color.l, r.f
    If path$ = "" Or w < 1 Or h < 1 : ProcedureReturn 0 : EndIf
    key$ = path$ + "|" + Str(GetFileDate(path$, #PB_Date_Modified)) + "|" + StrF(w, 0) + "|" + StrF(h, 0) + "|" + Str(fit) + "|" + StrF(radius, 0)
    If FindMapElement(pictures(), key$) : pictures()\used = ElapsedMilliseconds() : ProcedureReturn pictures()\handle : EndIf
    If MapSize(pictures()) > 60 : ForEach pictures() : If pictures()\used < ElapsedMilliseconds() - 3000 : AUI::ObjectFree(pictures()\handle) : DeleteMapElement(pictures()) : EndIf : Next : EndIf
    image = LoadImage(#PB_Any, path$)
    If image
      iw = ImageWidth(image) : ih = ImageHeight(image)
      k = 2 : If fit <> 3 : If iw / w > ih / h : k = iw / w : Else : k = ih / h : EndIf : EndIf ; more pixels than the file has are of no use
      If k > 2 : k = 2 : ElseIf k < 1 : k = 1 : EndIf
      If w * k > 4000 Or h * k > 4000 : k = 1 : EndIf
      tw = Round(w * k, #PB_Round_Nearest) : th = Round(h * k, #PB_Round_Nearest)
      target = CreateImage(#PB_Any, tw, th, 32, #PB_Image_Transparent)
      Select fit
        Case 0 : a = tw / iw : If th / ih > a : a = th / ih : EndIf : ResizeImage(image, Round(iw * a, #PB_Round_Up), Round(ih * a, #PB_Round_Up))
        Case 1 : a = tw / iw : If th / ih < a : a = th / ih : EndIf : dx = iw * a : dy = ih * a : If dx < 1 : dx = 1 : EndIf : If dy < 1 : dy = 1 : EndIf : ResizeImage(image, dx, dy)
        Case 2 : ResizeImage(image, tw, th)
        Case 3 : dx = iw * k : dy = ih * k : If dx < 2 : dx = 2 : EndIf : If dy < 2 : dy = 2 : EndIf : If k <> 1 : ResizeImage(image, dx, dy, #PB_Image_Raw) : EndIf
      EndSelect
      iw = ImageWidth(image) : ih = ImageHeight(image)
      If StartDrawing(ImageOutput(target))
        If ImageDepth(image) = 32 : DrawingMode(#PB_2DDrawing_AllChannels) : Else : DrawingMode(#PB_2DDrawing_AlphaChannel) : Box(0, 0, tw, th, RGBA(0, 0, 0, 255)) : DrawingMode(#PB_2DDrawing_Default) : EndIf
        If fit = 3 : y = 0 : While y < th : x = 0 : While x < tw : DrawImage(ImageID(image), x, y) : x + iw : Wend : y + ih : Wend
        Else : DrawImage(ImageID(image), (tw - iw) / 2, (th - ih) / 2) : EndIf
        If fit = 1 And ImageDepth(image) <> 32 ; what the picture does not cover stays transparent
          DrawingMode(#PB_2DDrawing_AlphaChannel) : x = (tw - iw) / 2 : y = (th - ih) / 2
          Box(0, 0, tw, y, 0) : Box(0, y + ih, tw, th, 0) : Box(0, 0, x, th, 0) : Box(x + iw, 0, tw, th, 0)
        EndIf
        r = radius * k : If r > tw / 2 : r = tw / 2 : EndIf : If r > th / 2 : r = th / 2 : EndIf
        If r >= 1
          DrawingMode(#PB_2DDrawing_AllChannels)
          For y = 0 To th - 1
            dy = 0 : If y + 0.5 < r : dy = r - y - 0.5 : ElseIf y + 0.5 > th - r : dy = y + 0.5 - th + r : EndIf
            If dy = 0 : Continue : EndIf
            For x = 0 To tw - 1
              If x + 0.5 < r : dx = r - x - 0.5 : ElseIf x + 0.5 > tw - r : dx = x + 0.5 - tw + r : Else : Continue : EndIf
              a = r - Sqr(dx * dx + dy * dy) + 0.5
              If a < 1 : If a < 0 : a = 0 : EndIf : color = Point(x, y) : Plot(x, y, RGBA(Red(color), Green(color), Blue(color), Alpha(color) * a)) : EndIf
            Next
          Next
        EndIf
        StopDrawing()
      EndIf
      handle = AUI::PictureFromImage(ImageID(target))
      FreeImage(image) : FreeImage(target)
    EndIf
    pictures(key$)\handle = handle : pictures()\used = ElapsedMilliseconds() ; also remembered if it is no picture
    ProcedureReturn handle
  EndProcedure

  Procedure PaintPicture(*i.ITEM, x.f, y.f, w.f, h.f, radius.f, mark)
    Protected handle
    If *i\s$[#K_Image] = "" And mark = 0 : ProcedureReturn : EndIf
    If *i\s$[#K_Image] : handle = Picture(*i\s$[#K_Image], *i\n[#K_W], *i\n[#K_H], *i\n[#K_Fit], *i\n[#K_Radius]) : EndIf
    If handle : AUI::PaintPicture(x, y, w, h, handle, 0, *i\n[#K_Alpha] * 2.55)
    ElseIf mark And *i\type = #T_Image
      Rounded(x, y, w, h, 4) : AUI::PathDash(5, 4, 0) : AUI::PathStroke($FF909090, 1) : AUI::PaintText(x, y, w, h, "Picture", $FF909090, AUI::#Text_Center, 11)
    EndIf
  EndProcedure

  Procedure PaintBox(*i.ITEM, x.f, y.f, w.f, h.f)
    Protected k, r.f = *i\n[#K_Radius] * S, g.f, edge.f = *i\n[#K_BorderWidth] * S, color.l
    If r > w / 2 : r = w / 2 : EndIf
    If r > h / 2 : r = h / 2 : EndIf
    If *i\n[#K_Glow] > 0
      color = *i\n[#K_Color] : If *i\n[#K_Border] : color = *i\n[#K_Border] : EndIf
      If color : For k = 1 To 12 : g = *i\n[#K_Glow] * S * k / 12 : AUI::PaintBox(x - g, y - g, w + 2 * g, h + 2 * g, Fade(color, 0.045), r + g, 0) : Next : EndIf
    EndIf
    If *i\n[#K_Color]
      Rounded(x, y, w, h, r) : If *i\n[#K_Color2] : Gradient(x, y, w, h, *i\n[#K_Angle], *i\n[#K_Color2]) : EndIf
      AUI::PathFill(*i\n[#K_Color])
    EndIf
    If *i\n[#K_Border] And edge > 0 : AUI::PaintBox(x, y, w, h, *i\n[#K_Border], r, edge) : EndIf
  EndProcedure

  Procedure.f Share(*i.ITEM, value.d) ; 0 to 1
    Protected range.d = *i\n[#K_Max] - *i\n[#K_Min], part.d
    If range = 0 : range = 100 : EndIf
    part = (value - *i\n[#K_Min]) / range
    If part < 0 : part = 0 : ElseIf part > 1 : part = 1 : EndIf
    ProcedureReturn part
  EndProcedure

  Procedure PaintBar(*i.ITEM, x.f, y.f, w.f, h.f)
    Protected value.d = Number(*i\s$[#K_Value]), part.f = Share(*i, value), color.l = Level(*i, value), color2.l, k, n = *i\n[#K_Segments], gap.f = *i\n[#K_Gap] * S, r.f = *i\n[#K_Radius] * S
    Protected dir = *i\n[#K_Dir], bx.f, by.f, bw.f, bh.f, length.f, one.f, on, c.l, g.f
    If color = *i\n[#K_Color] : color2 = *i\n[#K_Color2] : EndIf
    If dir < 2 : length = w : Else : length = h : EndIf
    If n = 0
      If *i\n[#K_Track] : AUI::PaintBox(x, y, w, h, *i\n[#K_Track], r, 0) : EndIf
      If part * length < 0.5 Or color = 0 : ProcedureReturn : EndIf
      bx = x : by = y : bw = w : bh = h
      If dir < 2 : bw = w * part : If dir = 1 : bx = x + w - bw : EndIf : Else : bh = h * part : If dir = 2 : by = y + h - bh : EndIf : EndIf
      If *i\n[#K_Glow] > 0 : For k = 1 To 10 : g = *i\n[#K_Glow] * S * k / 10 : AUI::PaintBox(bx - g, by - g, bw + 2 * g, bh + 2 * g, Fade(color, 0.05), r + g, 0) : Next : EndIf
      Rounded(bx, by, bw, bh, r)
      If color2 : Gradient(x, y, w, h, Val(StringField("90,270,0,180", dir + 1, ",")), color2) : EndIf
      AUI::PathFill(color)
      ProcedureReturn
    EndIf
    one = (length - gap * (n - 1)) / n : If one < 0.5 : one = 0.5 : EndIf
    For k = 0 To n - 1
      on = Bool(part * n > k + 0.25) : c = *i\n[#K_Track]
      If on : c = color : If color2 And n > 1 : c = Mix(color, color2, 1.0 * k / (n - 1)) : EndIf : EndIf
      If c = 0 : Continue : EndIf
      bx = x : by = y : bw = w : bh = h
      Select dir
        Case 0 : bx = x + k * (one + gap) : bw = one
        Case 1 : bx = x + w - k * (one + gap) - one : bw = one
        Case 2 : by = y + h - k * (one + gap) - one : bh = one
        Case 3 : by = y + k * (one + gap) : bh = one
      EndSelect
      If on And *i\n[#K_Glow] > 0 : g = *i\n[#K_Glow] * S / 2 : AUI::PaintBox(bx - g, by - g, bw + 2 * g, bh + 2 * g, Fade(c, 0.14), r + g, 0) : AUI::PaintBox(bx - 2 * g, by - 2 * g, bw + 4 * g, bh + 4 * g, Fade(c, 0.07), r + 2 * g, 0) : EndIf
      Rounded(bx, by, bw, bh, r) : AUI::PathFill(c)
    Next
  EndProcedure

  Procedure PaintRing(*i.ITEM, x.f, y.f, w.f, h.f)
    Protected value.d = Number(*i\s$[#K_Value]), part.f = Share(*i, value), color.l = Level(*i, value), color2.l, cx.f = x + w / 2, cy.f = y + h / 2, r.f = w / 2, thick.f = *i\n[#K_Thick] * S
    Protected start.f = *i\n[#K_Start], sweep.f = *i\n[#K_Sweep], n = *i\n[#K_Segments], k, one.f, gap.f, c.l, steps
    If h < w : r = h / 2 : EndIf
    If thick > r : thick = r : EndIf
    If color = *i\n[#K_Color] : color2 = *i\n[#K_Color2] : EndIf
    If part > 0.003 And color And *i\n[#K_Glow] > 0
      For k = 1 To 10 : AUI::PathArc(cx, cy, r - thick / 2, start, sweep * part) : AUI::PathStroke(Fade(color, 0.045), thick + *i\n[#K_Glow] * S * k / 5) : Next
    EndIf
    If n = 0
      If *i\n[#K_Track] : Sector(cx, cy, r, r - thick, start, sweep) : AUI::PathFill(*i\n[#K_Track]) : EndIf
      If part < 0.003 Or color = 0 : ProcedureReturn : EndIf
      If color2 = 0 : Sector(cx, cy, r, r - thick, start, sweep * part) : AUI::PathFill(color)
      Else ; a gradient along the ring
        steps = Abs(sweep * part) / 4 + 1 : one = sweep * part / steps
        For k = 0 To steps - 1
          Sector(cx, cy, r, r - thick, start + k * one, one * (1 + 0.12 * Bool(k < steps - 1))) : AUI::PathFill(Mix(color, color2, (k + 0.5) / steps * part))
        Next
      EndIf
    Else
      gap = Degree(*i\n[#K_Gap] * S / (r - thick / 2 + 0.01)) : If sweep < 0 : gap = -gap : EndIf
      If Abs(sweep) >= 359.9 : one = sweep / n - gap : Else : one = (sweep - gap * (n - 1)) / n : EndIf
      If one * sweep <= 0 : ProcedureReturn : EndIf ; the gaps need more than there is
      For k = 0 To n - 1
        c = *i\n[#K_Track]
        If part * n > k + 0.25 : c = color : If color2 And n > 1 : c = Mix(color, color2, 1.0 * k / (n - 1)) : EndIf : EndIf
        If c : Sector(cx, cy, r, r - thick, start + k * (one + gap), one) : AUI::PathFill(c) : EndIf
      Next
    EndIf
  EndProcedure

  Procedure PaintDial(*i.ITEM, x.f, y.f, w.f, h.f)
    Protected value.d = Number(*i\s$[#K_Value]), part.f = Share(*i, value), cx.f = x + w / 2, cy.f = y + h / 2, r.f = w / 2, a.f, k, m, n = *i\n[#K_Major], minor = *i\n[#K_Minor], start.f = *i\n[#K_Start], sweep.f = *i\n[#K_Sweep]
    Protected si.f, co.f, number.d, size.f = *i\n[#K_Size] * S, long.f, thick.f = *i\n[#K_Thick] * S, color.l, from.f, range.d = *i\n[#K_Max] - *i\n[#K_Min], reach.f
    If h < w : r = h / 2 : EndIf
    If *i\n[#K_Hot] > 0 And range > 0 And *i\n[#K_HotColor]
      from = Share(*i, *i\n[#K_Hot]) : If from < 1 : Sector(cx, cy, r, r * 0.955, start + sweep * from, sweep * (1 - from)) : AUI::PathFill(*i\n[#K_HotColor]) : EndIf
    EndIf
    If n
      For k = 0 To n * (minor + 1)
        a = Radian(start + sweep * k / (n * (minor + 1))) : si = Sin(a) : co = -Cos(a) : long = 0.94
        color = *i\n[#K_Color2] : If *i\n[#K_Hot] > 0 And range > 0 And *i\n[#K_Min] + range * k / (n * (minor + 1)) >= *i\n[#K_Hot] : color = *i\n[#K_HotColor] : EndIf
        If k % (minor + 1) = 0 : long = 0.88 : EndIf
        If color : AUI::PathMove(cx + si * r * 0.985, cy + co * r * 0.985) : AUI::PathLine(cx + si * r * long, cy + co * r * long) : AUI::PathStroke(color, r * (0.008 + 0.012 * Bool(long < 0.9))) : EndIf
      Next
      If *i\n[#K_Ink] And *i\n[#K_Scale] > 0
        SetFont(*i\s$[#K_Font], *i\n[#K_Weight], 0, 0) : reach = r * 0.86 - size * 0.85
        If Abs(sweep) >= 359 : n - 1 : EndIf ; at a clock 12 and 0 are the same place
        For k = 0 To n
          m = *i\n[#K_Major] : a = Radian(start + sweep * k / m) : number = (*i\n[#K_Min] + range * k / m) / *i\n[#K_Scale]
          If Abs(sweep) >= 359 And k = 0 : number = *i\n[#K_Max] / *i\n[#K_Scale] : EndIf
          AUI::PaintText(cx + Sin(a) * reach - size * 2, cy - Cos(a) * reach - size, size * 4, size * 2, Plain(number), *i\n[#K_Ink], AUI::#Text_Center, size)
        Next
      EndIf
    EndIf
    color = *i\n[#K_Color] : a = Radian(start + sweep * part) : si = Sin(a) : co = -Cos(a) : reach = r * 0.84
    If color
      If *i\n[#K_Glow] > 0 : For k = 1 To 10 : AUI::PathMove(cx, cy) : AUI::PathLine(cx + si * reach * 0.97, cy + co * reach * 0.97) : AUI::PathStroke(Fade(color, 0.04), thick * 0.5 + *i\n[#K_Glow] * S * k / 5) : Next : EndIf
      AUI::PathMove(cx - co * thick / 2 - si * r * 0.08, cy + si * thick / 2 - co * r * 0.08) : AUI::PathLine(cx - co * thick * 0.12 + si * reach, cy + si * thick * 0.12 + co * reach)
      AUI::PathLine(cx + co * thick * 0.12 + si * reach, cy - si * thick * 0.12 + co * reach) : AUI::PathLine(cx + co * thick / 2 - si * r * 0.08, cy - si * thick / 2 - co * r * 0.08) : AUI::PathClose() : AUI::PathFill(color)
    EndIf
    If *i\n[#K_Track] ; the cap
      AUI::PathArc(cx, cy, r * 0.09 + thick * 0.4, 0, 360) : AUI::PathGradientRadial(cx - r * 0.03, cy - r * 0.03, r * 0.12, *i\n[#K_Track]) : AUI::PathFill(Mix(*i\n[#K_Track], $FFFFFFFF, 0.35))
    EndIf
  EndProcedure

  Procedure.f Highest(series)
    Protected i, result.f
    For i = 0 To HW::#Points - 1 : If HW::history(series, i) > result : result = HW::history(series, i) : EndIf : Next
    ProcedureReturn result
  EndProcedure

  Procedure Curve(series, *i.ITEM, x.f, y.f, w.f, h.f, maximum.f, color.l, style, down)
    Protected k, value.f, count, lastX.f, firstX.f, base.f = y + h, sign.f = -1, n, m, from, best.f, one.f, pass, passes = 1, py.f
    If series < 0 Or color = 0 : ProcedureReturn : EndIf
    If down : base = y : sign = 1 : EndIf
    If style = 2 ; bars
      n = *i\n[#K_Segments] : If n < 2 : n = 2 : ElseIf n > HW::#Points : n = HW::#Points : EndIf
      one = (w - *i\n[#K_Gap] * S * (n - 1)) / n : If one < 0.5 : one = 0.5 : EndIf
      For k = 0 To n - 1
        best = 0 : from = k * HW::#Points / n
        For m = from To (k + 1) * HW::#Points / n - 1 : value = HW::history(series, (HW::place + m) % HW::#Points) : If value > best : best = value : EndIf : Next
        best / maximum : If best > 1 : best = 1 : EndIf
        If best * h > 0.4 : AUI::PaintBox(x + k * (w / n), base - best * h * Bool(sign < 0), one, best * h, color, 0, 0) : EndIf
      Next
      ProcedureReturn
    EndIf
    If style <> 0 : passes = 2 : EndIf
    For pass = 1 To passes
      count = 0
      For k = 0 To HW::#Points - 1
        value = HW::history(series, (HW::place + k) % HW::#Points) : If value < 0 : Continue : EndIf
        value / maximum : If value > 1 : value = 1 : EndIf
        lastX = x + w * k / (HW::#Points - 1) : py = base + sign * value * (h - 1)
        If count = 0 : firstX = lastX : AUI::PathMove(lastX, py) : Else : AUI::PathLine(lastX, py) : EndIf : count + 1
      Next
      If count < 2 : ProcedureReturn : EndIf
      If pass < passes
        AUI::PathLine(lastX, base) : AUI::PathLine(firstX, base) : AUI::PathClose()
        AUI::PathGradient(0, base + sign * h, 0, base, Fade(color, 0.05)) : AUI::PathFill(Fade(color, 0.5))
      Else
        AUI::PathStroke(color, *i\n[#K_Thick] * S)
      EndIf
    Next
    If *i\n[#K_Glow] > 0
      For pass = 1 To 6
        count = 0
        For k = 0 To HW::#Points - 1
          value = HW::history(series, (HW::place + k) % HW::#Points) : If value < 0 : Continue : EndIf
          value / maximum : If value > 1 : value = 1 : EndIf
          If count = 0 : AUI::PathMove(x + w * k / (HW::#Points - 1), base + sign * value * (h - 1)) : Else : AUI::PathLine(x + w * k / (HW::#Points - 1), base + sign * value * (h - 1)) : EndIf : count + 1
        Next
        AUI::PathStroke(Fade(color, 0.07), (*i\n[#K_Thick] + *i\n[#K_Glow] * pass / 4) * S)
      Next
    EndIf
  EndProcedure

  Procedure PaintGraph(*i.ITEM, x.f, y.f, w.f, h.f)
    Protected a = Series(*i\s$[#K_Value]), b = Series(*i\s$[#K_Value2]), maximum.f = *i\n[#K_Max], k, style = *i\n[#K_Style], c.l = *i\n[#K_Track]
    If maximum <= 0
      If a >= 0 : maximum = Highest(a) : EndIf
      If b >= 0 And Highest(b) > maximum : maximum = Highest(b) : EndIf
      If maximum < 12800 : maximum = 12800 : EndIf ; otherwise every tiny packet would look like a mountain
      maximum * 1.05
    EndIf
    If c
      For k = 0 To 4 : AUI::PaintLine(x, y + h * k / 4, x + w, y + h * k / 4, c, S) : Next
      For k = 0 To 10 : AUI::PaintLine(x + w * k / 10, y, x + w * k / 10, y + h, c, S) : Next
    EndIf
    AUI::PaintClip(x - 20, y, w + 40, h)
    If style = 3 ; one up, the other down
      Curve(a, *i, x, y, w, h / 2, maximum, *i\n[#K_Color], 1, #False) : Curve(b, *i, x, y + h / 2, w, h / 2, maximum, *i\n[#K_Color2], 1, #True)
    Else
      If *i\s$[#K_Value] = "cores" : For k = 0 To HW::v\cores - 1 : Curve(HW::#H_Core + k, *i, x, y, w, h, maximum, Rainbow(k), style, #False) : Next : EndIf
      Curve(b, *i, x, y, w, h, maximum, *i\n[#K_Color2], style, #False) : Curve(a, *i, x, y, w, h, maximum, *i\n[#K_Color], style, #False)
    EndIf
    AUI::PaintClip(clipX, clipY, clipW, clipH)
  EndProcedure

  Procedure Hexagon(cx.f, cy.f, r.f, color.l)
    Protected k
    For k = 0 To 5 : If k = 0 : AUI::PathMove(cx, cy - r) : Else : AUI::PathLine(cx + r * Sin(k * 1.0472), cy - r * Cos(k * 1.0472)) : EndIf : Next
    AUI::PathClose() : AUI::PathFill(color)
  EndProcedure

  Procedure PaintCores(*i.ITEM, x.f, y.f, w.f, h.f)
    Protected k, n = HW::v\cores, gap.f = *i\n[#K_Gap] * S, one.f, value.f, color.l, columns = *i\n[#K_Columns], rows, cw.f, ch.f, r.f = *i\n[#K_Radius] * S, m, seg = *i\n[#K_Segments], sh.f, cx.f, cy.f, outer.f, inner.f, a.f, track.l = *i\n[#K_Track], size.f, best.f, c, rr, odd
    If n < 1 : ProcedureReturn : EndIf
    Select *i\n[#K_Shape]
      Case 0 ; bars side by side
        one = (w - gap * (n - 1)) / n : If one < 0.5 : one = 0.5 : EndIf
        For k = 0 To n - 1
          value = HW::core(k) / 100 : cx = x + k * (one + gap)
          If seg
            sh = (h - gap * (seg - 1)) / seg : If sh < 0.5 : sh = 0.5 : EndIf
            For m = 0 To seg - 1
              color = track : If value * seg > m + 0.25 : color = *i\n[#K_Color] : If *i\n[#K_Color2] And seg > 1 : color = Mix(color, *i\n[#K_Color2], 1.0 * m / (seg - 1)) : EndIf : EndIf
              If color : AUI::PaintBox(cx, y + h - m * (sh + gap) - sh, one, sh, color, r, 0) : EndIf
            Next
          Else
            If track : AUI::PaintBox(cx, y, one, h, track, r, 0) : EndIf
            If value * h > 0.5 And *i\n[#K_Color]
              Rounded(cx, y + h - value * h, one, value * h, r) : If *i\n[#K_Color2] : AUI::PathGradient(0, y + h, 0, y, *i\n[#K_Color2]) : EndIf
              AUI::PathFill(*i\n[#K_Color])
            EndIf
          EndIf
        Next
      Case 1, 2 ; tiles or honeycombs, the colour shows the load
        If columns = 0 ; as large as possible
          For c = 1 To n
            rr = (n + c - 1) / c : size = w / c : If *i\n[#K_Shape] = 2 : size = w / (c + 0.5) : EndIf
            If *i\n[#K_Shape] = 2 : If h / (0.866 * rr + 0.29) < size : size = h / (0.866 * rr + 0.29) : EndIf : ElseIf h / rr < size : size = h / rr : EndIf
            If size > best : best = size : columns = c : EndIf
          Next
        EndIf
        rows = (n + columns - 1) / columns
        For k = 0 To n - 1
          color = Mix(track, *i\n[#K_Color], HW::core(k) / 50) : If *i\n[#K_Color2] And HW::core(k) > 50 : color = Mix(*i\n[#K_Color], *i\n[#K_Color2], HW::core(k) / 50 - 1) : EndIf
          If color = 0 : Continue : EndIf
          c = k % columns : rr = k / columns
          If *i\n[#K_Shape] = 1
            cw = (w - gap * (columns - 1)) / columns : ch = (h - gap * (rows - 1)) / rows
            Rounded(x + c * (cw + gap), y + rr * (ch + gap), cw, ch, r) : AUI::PathFill(color)
          Else
            size = w / (columns + 0.5) : If h / (0.866 * rows + 0.29) < size : size = h / (0.866 * rows + 0.29) : EndIf
            cx = x + (w - size * (columns + 0.5)) / 2 : cy = y + (h - size * (0.866 * rows + 0.29)) / 2
            odd = rr & 1 : Hexagon(cx + size * (0.5 + c + 0.5 * odd), cy + size * (0.577 + 0.866 * rr), size * 0.577 - gap / 2, color)
          EndIf
        Next
      Case 4 ; name, bar and number, one below the other
        If columns < 1 : columns = 1 : EndIf
        rows = (n + columns - 1) / columns : cw = (w - gap * (columns - 1)) / columns : ch = h / rows
        If ch > 24 * S : ch = 24 * S : EndIf
        size = ch * 0.76 : If size > 11.5 * S : size = 11.5 * S : EndIf
        SetFont("Segoe UI", 400, 0, 0)
        For k = 0 To n - 1
          c = k / rows : rr = k % rows : cx = x + c * (cw + gap) : cy = y + rr * ch
          color = *i\n[#K_Color] : If *i\n[#K_Rainbow] : color = Rainbow(k) : EndIf
          outer = cw * 0.44 : inner = ch * 0.54
          If track : AUI::PaintBox(cx, cy + (ch - inner) / 2, outer, inner, track, r, 0) : EndIf
          value = HW::core(k) / 100 : If color And value * outer > 0.3 : Rounded(cx, cy + (ch - inner) / 2, outer * value, inner, r) : AUI::PathGradient(0, cy, 0, cy + ch, Mix(color, $FF000000, 0.35)) : AUI::PathFill(color) : EndIf
          Letters(cx + outer + 6 * S, cy, cw - outer - 40 * S, ch, "Core " + Str(k + 1), color, 0, size, 0) : Letters(cx + cw - 40 * S, cy, 40 * S, ch, StrF(HW::core(k), 0) + "%", color, AUI::#Text_Right, size, 0)
        Next
        AUI::PaintSetFont(0)
      Case 3 ; spokes
        outer = w / 2 : If h < w : outer = h / 2 : EndIf
        inner = outer - *i\n[#K_Thick] * S : If inner < 1 : inner = 1 : EndIf
        cx = x + w / 2 : cy = y + h / 2 : a = Degree(gap / (outer + inner) * 2)
        If a > 300 / n : a = 300 / n : EndIf
        For k = 0 To n - 1
          value = HW::core(k) / 100
          If track : Sector(cx, cy, outer, inner, 360.0 * k / n, 360.0 / n - a) : AUI::PathFill(track) : EndIf
          If value > 0.02 And *i\n[#K_Color]
            color = *i\n[#K_Color] : If *i\n[#K_Color2] : color = Mix(color, *i\n[#K_Color2], value) : EndIf
            Sector(cx, cy, inner + (outer - inner) * value, inner, 360.0 * k / n, 360.0 / n - a) : AUI::PathFill(color)
          EndIf
        Next
    EndSelect
  EndProcedure

  Procedure PaintList(*i.ITEM, x.f, y.f, w.f, h.f)
    Protected k, list = *i\n[#K_List], rows = *i\n[#K_Rows], line.f = h / rows, size.f = *i\n[#K_Size] * S, text$, right.f, share.f, most.d, color.l, column.f, show = *i\n[#K_Show], ink.l = *i\n[#K_Ink]
    color = *i\n[#K_Color]
    If list >= HW::#TopRam And show <> 2 : show = 2 : EndIf ; memory has no percentages
    SetFont(*i\s$[#K_Font], *i\n[#K_Weight], 0, 0)
    For k = 0 To HW::topCount(list) - 1 : If k < rows And HW::top(list, k)\size > most : most = HW::top(list, k)\size : EndIf : Next
    For k = 0 To rows - 1
      If k >= HW::topCount(list) : Break : EndIf
      If list < HW::#TopIo : share = HW::top(list, k)\percent / 100 : ElseIf most > 0 : share = HW::top(list, k)\size / most : EndIf
      If share > 1 : share = 1 : EndIf
      If *i\n[#K_Rainbow] : color = Rainbow(k) : ink = color : EndIf
      If *i\n[#K_Track] : AUI::PaintBox(x, y + k * line + 1, w, line - 2, *i\n[#K_Track], 2, 0) : EndIf
      If *i\n[#K_Color2] And share * w > 1 : AUI::PaintBox(x, y + k * line + 1, w * share, line - 2, *i\n[#K_Color2], 2, 0) : EndIf
      right = x + w - 4 * S : column = AUI::PaintTextWidth("100.0%", 0, size) + 6 * S
      If show <> 2 : Letters(right - column, y + k * line, column, line, StrF(HW::top(list, k)\percent, 1) + "%", color, AUI::#Text_Right, size, 0) : right - column : EndIf
      If show <> 1
        text$ = TXT::Short(HW::top(list, k)\size) : If list = HW::#TopIo : text$ + "/s" : EndIf
        column = AUI::PaintTextWidth("888.8 GB" + StringField(" /s", 1 + Bool(list = HW::#TopIo), " "), 0, size) + 6 * S
        Letters(right - column, y + k * line, column, line, text$, color, AUI::#Text_Right, size, 0) : right - column
      EndIf
      Letters(x + 4 * S, y + k * line, right - x - 10 * S, line, HW::top(list, k)\name$, ink, 0, size, 0)
    Next
    AUI::PaintSetFont(0)
  EndProcedure

  Procedure PaintDrives(*i.ITEM, x.f, y.f, w.f, h.f)
    Protected k, rows = *i\n[#K_Rows], columns = *i\n[#K_Columns], gap.f = *i\n[#K_Gap] * S, cw.f, ch.f, size.f = *i\n[#K_Size] * S, used.f, bx.f, by.f, thick.f = *i\n[#K_Thick] * S, r.f = *i\n[#K_Radius] * S, color.l, free$, half.f, column, row, line.f, ink.l
    If columns < 1 : columns = 1 : EndIf
    cw = (w - gap * (columns - 1)) / columns : ch = h / rows
    SetFont(*i\s$[#K_Font], *i\n[#K_Weight], 0, 0)
    ForEach HW::drive()
      k = ListIndex(HW::drive()) : If k >= rows * columns : Break : EndIf
      column = k % columns : row = k / columns : bx = x + column * (cw + gap) : by = y + row * ch
      used = 0 : If HW::drive()\total > 0 : used = 100.0 * (HW::drive()\total - HW::drive()\free) / HW::drive()\total : EndIf
      If *i\n[#K_Details] ; four lines per drive
        ink = *i\n[#K_Ink] : If *i\n[#K_Rainbow] : ink = Rainbow(k) : EndIf
        line = ch / 4.33 : half = cw / 2 : color = Level(*i, used)
        Letters(bx, by, cw - 40 * S, line, HW::drive()\letter$ + " " + HW::drive()\label$, ink, 0, size, 0) : Letters(bx + cw - 40 * S, by, 40 * S, line, StrF(HW::drive()\busy, 0) + "%", ink, AUI::#Text_Right, size, 0)
        Letters(bx, by + line, half, line, "Used: " + TXT::Bytes(HW::drive()\total - HW::drive()\free), *i\n[#K_Color], 0, size * 0.92, 0) : Letters(bx + half, by + line, half, line, "Free: " + TXT::Bytes(HW::drive()\free), *i\n[#K_Color], 0, size * 0.92, 0)
        Letters(bx, by + line * 2, half, line, "Total: " + TXT::Bytes(HW::drive()\total), *i\n[#K_Color], 0, size * 0.92, 0)
        If *i\n[#K_Track] : AUI::PaintBox(bx + half, by + line * 2.5 - thick / 2, half, thick, *i\n[#K_Track], r, 0) : EndIf
        If color And used > 0.3 : Rounded(bx + half, by + line * 2.5 - thick / 2, half * used / 100, thick, r) : AUI::PathGradient(0, by + line * 2, 0, by + line * 3, Mix(color, $FF000000, 0.35)) : AUI::PathFill(color) : EndIf
        Letters(bx, by + line * 3, half, line, "↑ " + TXT::Bytes(HW::drive()\write) + "/s", ink, 0, size, 0) : Letters(bx + half, by + line * 3, half, line, "↓ " + TXT::Bytes(HW::drive()\read) + "/s", ink, 0, size, 0)
        AUI::PaintLine(bx, by + ch - 2 * S, bx + cw, by + ch - 2 * S, $FF805030, S)
        Continue
      EndIf
      color = Level(*i, used) : free$ = TXT::Short(HW::drive()\free) + " free" : half = AUI::PaintTextWidth(free$, 0, size) + 4 * S
      Letters(bx, by, cw - half - 4 * S, ch - thick, HW::drive()\letter$ + " " + HW::drive()\label$, *i\n[#K_Ink], 0, size, 0) : Letters(bx + cw - half, by, half, ch - thick, free$, *i\n[#K_Ink], AUI::#Text_Right, size, 0)
      by + ch - thick - 2 * S
      If *i\n[#K_Track] : AUI::PaintBox(bx, by, cw, thick, *i\n[#K_Track], r, 0) : EndIf
      If color And used > 0.3
        Rounded(bx, by, cw * used / 100, thick, r) : If *i\n[#K_Color2] And color = *i\n[#K_Color] : AUI::PathGradient(bx, 0, bx + cw, 0, *i\n[#K_Color2]) : EndIf
        AUI::PathFill(color)
      EndIf
    Next
    AUI::PaintSetFont(0)
  EndProcedure

  Procedure Lamps(letter) ; which of the seven segments are lit: 1 top, 2 top right, 4 bottom right, 8 bottom, 16 bottom left, 32 top left, 64 middle
    Protected at = FindString("0123456789-_ CFEHLPUAbdnortch°=Go", Chr(letter))
    If at = 0 : ProcedureReturn 64 : EndIf
    ProcedureReturn Val(StringField("63,6,91,79,102,109,125,7,127,111,64,8,0,57,113,121,118,56,115,62,119,124,94,84,92,80,120,88,116,99,72,61,92", at, ","))
  EndProcedure

  Procedure PaintDigits(*i.ITEM, x.f, y.f, w.f, h.f)
    Protected text$ = Fill(*i\s$[#K_Text]), k, m, width.f, dw.f = h * 0.54, gap.f = h * 0.14, t.f = *i\n[#K_Thick] * S, px.f, c, lamps, color.l, lean.f = Tan(Radian(*i\n[#K_Slant])), factor.f = 1, pass, g.f, ax.f, ay.f, bx.f, by.f, u.f, cy.f, on
    color = *i\n[#K_Color] : If *i\s$[#K_Value] : color = Level(*i, Number(*i\s$[#K_Value])) : EndIf
    If text$ = "n/a" : text$ = "--" : EndIf
    For k = 1 To Len(text$) : c = Asc(Mid(text$, k, 1)) : If c = ':' : width + gap * 1.4 : ElseIf c = '.' Or c = ',' : width + gap * 0.9 : Else : width + dw + gap : EndIf : Next
    width - gap + Abs(lean) * h : If width <= 0 : ProcedureReturn : EndIf
    If width > w : factor = w / width : cy = y + h / 2 : h * factor : y = cy - h / 2 : dw * factor : gap * factor : t * factor : width = w : EndIf
    px = x : If *i\n[#K_Align] = 1 : px = x + (w - width) / 2 : ElseIf *i\n[#K_Align] = 2 : px = x + w - width : EndIf
    If lean > 0 : px + 0 : Else : px - lean * h : EndIf
    For k = 1 To Len(text$)
      c = Asc(Mid(text$, k, 1))
      If c = '.' Or c = ',' Or c = ':'
        If color
          If c = ':' : AUI::PaintCircle(px + gap * 0.2 + lean * h * 0.68, y + h * 0.32, t * 0.6, color, 0) : AUI::PaintCircle(px + gap * 0.2 + lean * h * 0.32, y + h * 0.68, t * 0.6, color, 0)
          Else : AUI::PaintCircle(px - gap * 0.1, y + h - t * 0.6, t * 0.6, color, 0) : EndIf
        EndIf
        If c = ':' : px + gap * 1.4 : Else : px + gap * 0.9 : EndIf
        Continue
      EndIf
      lamps = Lamps(c)
      For m = 0 To 6
        on = (lamps >> m) & 1
        Select m ; from a to b, along the middle of the segment
          Case 0 : ax = 0 : ay = 0 : bx = 1 : by = 0
          Case 1 : ax = 1 : ay = 0 : bx = 1 : by = 0.5
          Case 2 : ax = 1 : ay = 0.5 : bx = 1 : by = 1
          Case 3 : ax = 0 : ay = 1 : bx = 1 : by = 1
          Case 4 : ax = 0 : ay = 0.5 : bx = 0 : by = 1
          Case 5 : ax = 0 : ay = 0 : bx = 0 : by = 0.5
          Case 6 : ax = 0 : ay = 0.5 : bx = 1 : by = 0.5
        EndSelect
        ax = px + t / 2 + ax * (dw - t) : bx = px + t / 2 + bx * (dw - t) : ay = y + t / 2 + ay * (h - t) : by = y + t / 2 + by * (h - t) : u = t * 0.08
        If on = 0 And *i\n[#K_Track] = 0 : Continue : EndIf
        If on And color = 0 : Continue : EndIf
        If on And *i\n[#K_Glow] > 0
          For pass = 1 To 8
            AUI::PathMove(ax + lean * (y + h - ay), ay) : AUI::PathLine(bx + lean * (y + h - by), by) : AUI::PathStroke(Fade(color, 0.04), t * 0.8 + *i\n[#K_Glow] * S * pass / 4)
          Next
        EndIf
        If ay = by
          AUI::PathMove(ax + u + lean * (y + h - ay), ay) : AUI::PathLine(ax + u + t / 2 + lean * (y + h - ay + t / 2), ay - t / 2) : AUI::PathLine(bx - u - t / 2 + lean * (y + h - ay + t / 2), ay - t / 2)
          AUI::PathLine(bx - u + lean * (y + h - ay), ay) : AUI::PathLine(bx - u - t / 2 + lean * (y + h - ay - t / 2), ay + t / 2) : AUI::PathLine(ax + u + t / 2 + lean * (y + h - ay - t / 2), ay + t / 2)
        Else
          AUI::PathMove(ax + lean * (y + h - ay - u), ay + u) : AUI::PathLine(ax + t / 2 + lean * (y + h - ay - u - t / 2), ay + u + t / 2) : AUI::PathLine(ax + t / 2 + lean * (y + h - by + u + t / 2), by - u - t / 2)
          AUI::PathLine(ax + lean * (y + h - by + u), by - u) : AUI::PathLine(ax - t / 2 + lean * (y + h - by + u + t / 2), by - u - t / 2) : AUI::PathLine(ax - t / 2 + lean * (y + h - ay - u - t / 2), ay + u + t / 2)
        EndIf
        AUI::PathClose() : If on : AUI::PathFill(color) : Else : AUI::PathFill(*i\n[#K_Track]) : EndIf
      Next
      px + dw + gap
    Next
  EndProcedure

  Procedure PaintWords(*i.ITEM, x.f, y.f, w.f, h.f)
    Protected text$ = Fill(*i\s$[#K_Text]), flags = Val(StringField("0,2,1", *i\n[#K_Align] + 1, ",")), color.l = *i\n[#K_Color] ; left, center, right as AsmUI counts them
    If *i\n[#K_VAlign] = 0 : flags | AUI::#Text_Top : ElseIf *i\n[#K_VAlign] = 2 : flags | AUI::#Text_Bottom : EndIf
    If FindString(text$, #LF$) : flags | AUI::#Text_Wrap : EndIf
    If *i\s$[#K_Value] : color = Level(*i, Number(*i\s$[#K_Value])) : EndIf
    SetFont(*i\s$[#K_Font], *i\n[#K_Weight], *i\n[#K_Spacing] * S, *i\n[#K_Italic])
    Letters(x, y, w, h, text$, color, flags, *i\n[#K_Size] * S, *i\n[#K_Glow] * S)
    AUI::PaintSetFont(0)
  EndProcedure

  Procedure Paint(*doc.DOC, left.f, top.f, scale.f, mark = #False)
    Protected *i.ITEM, x.f, y.f, w.f, h.f
    S = scale : OX = left : OY = top
    PushListPosition(*doc\item())
    ForEach *doc\item()
      *i = @*doc\item()
      w = *i\n[#K_W] * S : h = *i\n[#K_H] * S : x = OX : y = OY
      If *i\type <> #T_Canvas : x + *i\n[#K_X] * S : y + *i\n[#K_Y] * S : EndIf
      Select *i\type
        Case #T_Canvas
          clipX = x : clipY = y : clipW = w : clipH = h : AUI::PaintClip(x, y, w, h)
          *i\n[#K_Glow] = 0
          If *i\n[#K_Color] : Rounded(x, y, w, h, *i\n[#K_Radius] * S) : If *i\n[#K_Color2] : Gradient(x, y, w, h, *i\n[#K_Angle], *i\n[#K_Color2]) : EndIf : AUI::PathFill(*i\n[#K_Color]) : EndIf
          PaintPicture(*i, x, y, w, h, *i\n[#K_Radius] * S, mark)
        Case #T_Text : PaintWords(*i, x, y, w, h)
        Case #T_Digits : PaintDigits(*i, x, y, w, h)
        Case #T_Box : PaintBox(*i, x, y, w, h)
        Case #T_Image : PaintPicture(*i, x, y, w, h, *i\n[#K_Radius] * S, mark)
        Case #T_Bar : PaintBar(*i, x, y, w, h)
        Case #T_Ring : PaintRing(*i, x, y, w, h)
        Case #T_Dial : PaintDial(*i, x, y, w, h)
        Case #T_Graph : PaintGraph(*i, x, y, w, h)
        Case #T_Cores : PaintCores(*i, x, y, w, h)
        Case #T_List : PaintList(*i, x, y, w, h)
        Case #T_Drives : PaintDrives(*i, x, y, w, h)
      EndSelect
    Next
    If FirstElement(*doc\item()) : *i = @*doc\item() ; the border lies above everything
      If *i\n[#K_Border] And *i\n[#K_BorderWidth] > 0 : AUI::PaintBox(OX, OY, *i\n[#K_W] * S, *i\n[#K_H] * S, *i\n[#K_Border], *i\n[#K_Radius] * S, *i\n[#K_BorderWidth] * S) : EndIf
    EndIf
    PopListPosition(*doc\item())
    AUI::PaintClip(-10000, -10000, 30000, 30000)
  EndProcedure
EndModule
