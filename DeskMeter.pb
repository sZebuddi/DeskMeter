; DeskMeter - meters for the desktop: programs, graphics, processor, network, drives. Author: ZebnClaude
;
; Every panel is a window without a frame that holds one AsmUI view with one custom control. Hardware.pbi reads the values
; in a thread and sends an event once a second, then every panel paints itself again.
;   The right button on a panel, or the icon beside the clock, opens the menu. "Unlock to move the panels" brings all panels to
;   the front with a yellow frame, then drag them with the left button. "Lock the panels" puts them back into their layer.
;   /check file     writes which value comes from where, and ends
;   /shot folder    saves a picture of every panel, and ends        /test file   writes the result of the self-test, and ends
EnableExplicit
CompilerIf #PB_Compiler_Thread = 0
  CompilerError "Please turn on 'Create threadsafe executable' in the compiler options."
CompilerEndIf
XIncludeFile "AsmUI/AsmUI.pbi"
XIncludeFile "Hardware.pbi"
XIncludeFile "Skin.pbi"
XIncludeFile "Autostart.pbi"
UseModule TXT
UsePNGImageEncoder()

#Name = "DeskMeter"
#Row = 15 ; height of a line
#Gap = 8 ; between the panels
#Edge = 6 ; inside a panel
#Margin = 5 ; pixels between a panel and the edge of the screen, always

Enumeration ; the panels, #TopCpu to #TopVram are the first five
  #P_Gpu = HW::#TopVram + 1
  #P_Cpu
  #P_Net
  #P_Drives
  #Panels ; the designs from the folder "Skins" follow
EndEnumeration
#MaxSkins = 40
Enumeration #PB_Event_FirstCustomValue + 100
  #Ev_Values ; new values are there
  #Ev_Drag
  #Ev_Menu
EndEnumeration
Enumeration 1 ; menu
  #M_Panel ; one per panel
  #M_Zoom = 50 ; one per size
  #M_Opacity = 60
  #M_Layer = 70
  #M_Lock = 80
  #M_Hide
  #M_AskIp
  #M_ResetSession
  #M_ResetTotal
  #M_Arrange
  #M_Check
  #M_Ping
  #M_Exit
  #M_Designer
  #M_Folder
  #M_Only = 100 ; show nothing but the classic panels, or the design behind it
  #M_Start = 160
  #M_Temp = 170 ; one per source of the processor temperature
  #M_TempRemove = 180
EndEnumeration
Enumeration ; layer
  #Layer_Desktop
  #Layer_Normal
  #Layer_Top
EndEnumeration

Structure PANEL
  name$
  width.l
  height.l
  view.i
  control.i
  visible.l
  x.l ; pixels of the screen
  y.l
  placed.l ; the position was saved or chosen by the user
  *doc.SKIN::DOC ; only designs
  file$ ; its name without folder
  stamp.q ; date of the file when it was read
  gone.l ; the file was deleted
EndStructure

Global Dim panel.PANEL(#Panels + #MaxSkins - 1)
Global last = #Panels - 1 ; the last one in use
Global skinBack.l ; the colour behind a design while it is painted
Global gripX, gripY ; where the mouse holds the panel that is moved
Global zoom = 100, opacity = 90, layer = #Layer_Desktop, locked = #True, hideIp = #True, quiet, handleSingle
Global zooms$ = "75,100,125,150,175,200,250", opacities$ = "100,90,80,70,60"
Global testing ; nothing is saved
Global setupFile$ = GetPathPart(ProgramFilename()) + "DeskMeter.ini"

; --- Texts and colours ---

Procedure Tint(index) ; the lines of a list, in the order of the original
  Select index % 10
    Case 0 : ProcedureReturn RGB(112, 224, 112)
    Case 1 : ProcedureReturn RGB(255, 255, 72)
    Case 2 : ProcedureReturn RGB(255, 160, 32)
    Case 3 : ProcedureReturn RGB(240, 48, 80)
    Case 4 : ProcedureReturn RGB(216, 72, 224)
    Case 5 : ProcedureReturn RGB(160, 104, 248)
    Case 6 : ProcedureReturn RGB(80, 136, 255)
    Case 7 : ProcedureReturn RGB(56, 216, 216)
    Case 8 : ProcedureReturn RGB(112, 192, 72)
    Default : ProcedureReturn RGB(200, 255, 48)
  EndSelect
EndProcedure
#C_White = $FFFFFF
#C_Blue = $FFC070 ; RGB(112, 192, 255)
#C_Green = $70E070
#C_Yellow = $48FFFF
#C_Orange = $20A0FF
#C_Dim = $909090

; --- Drawing ---

Procedure Write(x.f, y.f, width.f, text$, color, flags = 0, size.f = 11.5)
  AUI::PaintText(x, y, width, #Row, text$, color | $FF000000, flags, size)
EndProcedure

Procedure Bar(x.f, y.f, width.f, height.f, percent.f, color)
  If percent < 0 : percent = 0 : ElseIf percent > 100 : percent = 100 : EndIf
  AUI::PathMove(x, y) : AUI::PathLine(x + width, y) : AUI::PathLine(x + width, y + height) : AUI::PathLine(x, y + height) : AUI::PathClose()
  AUI::PathGradient(0, y, 0, y + height, $FF1C1C1C) : AUI::PathFill($FF585858)
  If percent > 0.2
    width * percent / 100
    AUI::PathMove(x, y) : AUI::PathLine(x + width, y) : AUI::PathLine(x + width, y + height) : AUI::PathLine(x, y + height) : AUI::PathClose()
    AUI::PathGradient(0, y, 0, y + height, $B0000000 | color) : AUI::PathFill($FF000000 | color)
  EndIf
EndProcedure

Procedure Grid(x.f, y.f, width.f, height.f)
  Protected i, c = $FF3C3C3C
  AUI::PaintBox(x, y, width, height, $FF0A0A0A, 0, 0)
  For i = 0 To 12 : AUI::PaintLine(x + width * i / 12, y, x + width * i / 12, y + height, c, 0.6) : Next
  For i = 0 To 4 : AUI::PaintLine(x, y + height * i / 4, x + width, y + height * i / 4, c, 0.6) : Next
EndProcedure

Procedure.f Highest(series)
  Protected i, result.f
  For i = 0 To HW::#Points - 1 : If HW::history(series, i) > result : result = HW::history(series, i) : EndIf : Next
  ProcedureReturn result
EndProcedure

Procedure Curve(series, x.f, y.f, width.f, height.f, maximum.f, color, thick.f = 1.2)
  Protected i, value.f, open, count
  If maximum <= 0 : maximum = 1 : EndIf
  For i = 0 To HW::#Points - 1
    value = HW::history(series, (HW::place + i) % HW::#Points)
    If value < 0 : Continue : EndIf
    value / maximum : If value > 1 : value = 1 : EndIf
    If open = 0 : AUI::PathMove(x + width * i / (HW::#Points - 1), y + height - 1 - value * (height - 2)) : open = 1
    Else : AUI::PathLine(x + width * i / (HW::#Points - 1), y + height - 1 - value * (height - 2)) : count + 1 : EndIf
  Next
  If count : AUI::PathStroke(color | $FF000000, thick) : EndIf
EndProcedure

Procedure Arrow(x.f, y.f, up, color) ; 8 x 9
  Protected top.f = y, tip.f = y + 9, d.f = 1
  If up : top = y + 9 : tip = y : d = -1 : EndIf
  AUI::PathMove(x + 4, tip) : AUI::PathLine(x + 8, tip - 4.5 * d) : AUI::PathLine(x + 5.7, tip - 4.5 * d) : AUI::PathLine(x + 5.7, top)
  AUI::PathLine(x + 2.3, top) : AUI::PathLine(x + 2.3, tip - 4.5 * d) : AUI::PathLine(x, tip - 4.5 * d) : AUI::PathClose() : AUI::PathFill(color | $FF000000)
EndProcedure

Procedure Turn(x.f, y.f, color) ; the round arrow for resetting, 10 x 10
  AUI::PathArc(x + 5, y + 5, 3.8, 300, 290) : AUI::PathStroke(color | $FF000000, 1.4)
  AUI::PathMove(x + 5, y - 1.2) : AUI::PathLine(x + 8.6, y + 1.8) : AUI::PathLine(x + 4.6, y + 4) : AUI::PathClose() : AUI::PathFill(color | $FF000000)
EndProcedure

Procedure Symbol(kind, x.f, y.f) ; 20 x 20
  Protected i
  Select kind
    Case #P_Cpu
      For i = 0 To 3
        AUI::PaintLine(x + 5 + i * 3.4, y, x + 5 + i * 3.4, y + 20, $FFB0B0B0, 1.2) : AUI::PaintLine(x, y + 5 + i * 3.4, x + 20, y + 5 + i * 3.4, $FFB0B0B0, 1.2)
      Next
      AUI::PaintBox(x + 2.5, y + 2.5, 15, 15, $FF3A7A3A, 1.5, 0) : AUI::PaintBox(x + 5.5, y + 5.5, 9, 9, $FFD8D8D8, 1, 0)
    Case #P_Gpu
      AUI::PaintBox(x, y + 4, 20, 11, $FF3A8A3A, 1, 0) : AUI::PaintLine(x, y + 2, x, y + 18, $FFC8C8C8, 1.5)
      AUI::PaintBox(x + 4, y + 15, 10, 2.5, $FF40C0E0, 0, 0)
      AUI::PaintCircle(x + 6.5, y + 9.5, 3.8, $FF202020, 0) : AUI::PaintCircle(x + 14.5, y + 9.5, 3.8, $FF202020, 0)
      AUI::PaintCircle(x + 6.5, y + 9.5, 1.4, $FFC0C0C0, 0) : AUI::PaintCircle(x + 14.5, y + 9.5, 1.4, $FFC0C0C0, 0)
    Case #P_Net
      For i = 0 To 1
        AUI::PaintBox(x + 7 - i * 7, y + i * 7, 13, 9, $FFD8D8D8, 1, 0) : AUI::PaintBox(x + 8 - i * 7, y + 1 + i * 7, 11, 7, $FFE08030, 0, 0)
        AUI::PaintBox(x + 11 - i * 7, y + 9 + i * 7, 5, 2.4, $FFB0B0B0, 0, 0)
      Next
    Case #P_Drives
      AUI::PaintBox(x + 2, y, 16, 20, $FFC0C0C0, 2, 0) : AUI::PaintCircle(x + 10, y + 8, 6.2, $FFF0D8A0, 0) : AUI::PaintCircle(x + 10, y + 8, 1.6, $FF606060, 0)
      AUI::PaintLine(x + 5, y + 16.5, x + 9, y + 10, $FF404040, 1.5)
    Default
      AUI::PaintBox(x, y + 1, 20, 14, $FFD0D0D0, 1.5, 0) : AUI::PaintBox(x + 1.5, y + 2.5, 17, 11, $FFFFFFFF, 0, 0)
      AUI::PathMove(x + 2.5, y + 11) : AUI::PathLine(x + 7, y + 6) : AUI::PathLine(x + 10.5, y + 9.5) : AUI::PathLine(x + 17, y + 4) : AUI::PathStroke($FFD07020, 1.8)
      AUI::PaintBox(x + 6, y + 16.5, 8, 2, $FFB0B0B0, 0, 0)
  EndSelect
EndProcedure

Procedure PaintTop(kind, X.f, Y.f)
  Protected i, line.f = 26, text$, sizeAt.f = X - #Edge - 43, maximum.f = 100
  If kind >= HW::#TopRam : sizeAt = X - #Edge : EndIf
  For i = 0 To HW::topCount(kind) - 1
    text$ = Short(HW::top(kind, i)\size) : If kind = HW::#TopIo : text$ + "/s" : EndIf
    Write(sizeAt - 70, line, 70, text$, Tint(i), AUI::#Text_Right)
    If kind < HW::#TopRam : Write(X - #Edge - 38, line, 38, StrF(HW::top(kind, i)\percent, 1) + "%", Tint(i), AUI::#Text_Right) : EndIf
    Write(#Edge, line, sizeAt - 62 - #Edge, HW::top(kind, i)\name$, Tint(i))
    line + #Row
  Next
  Grid(#Edge, Y - 52, X - 2 * #Edge, 46)
  If kind = HW::#TopIo : maximum = Highest(HW::#H_Io) : If maximum < 102400 : maximum = 102400 : EndIf : EndIf
  Curve(HW::#H_Cpu + kind, #Edge, Y - 52, X - 2 * #Edge, 46, maximum, #C_Green)
EndProcedure

Procedure Columns(y.f, X.f, used.q, total.q, color)
  Write(#Edge, y, 62, Bytes(used), color) : Write(0, y, X, Bytes(total - used), color, AUI::#Text_Center) : Write(X - #Edge - 62, y, 62, Bytes(total), color, AUI::#Text_Right)
EndProcedure

Procedure.s Mhz(value.f)
  If value < 0 : ProcedureReturn "n/a" : EndIf
  ProcedureReturn StrF(value, 0) + " MHz"
EndProcedure

Procedure.s Celsius(value.f)
  If value < 0 : ProcedureReturn "n/a" : EndIf
  ProcedureReturn StrF(value, 0) + " °C"
EndProcedure

Procedure HeatColor(value.f)
  If value >= 85 : ProcedureReturn Tint(3) : ElseIf value >= 70 : ProcedureReturn #C_Orange : EndIf
  ProcedureReturn #C_Green
EndProcedure

Procedure Meter(y.f, X.f, percent.f, name$, color, barColor)
  Bar(#Edge, y + 4, 78, 8, percent, barColor)
  Write(#Edge + 84, y, 60, name$, color) : Write(X - #Edge - 40, y, 40, StrF(percent, 0) + "%", color, AUI::#Text_Right)
EndProcedure

Procedure PaintGpu(X.f, Y.f)
  Protected used.f, fan$ = "n/a", heat = #C_Dim
  If HW::v\vramTotal : used = 100.0 * HW::v\vramUsed / HW::v\vramTotal : EndIf
  If HW::v\gpuFan >= 0 : fan$ = StrF(HW::v\gpuFan, 0) + HW::v\gpuFanUnit$ : EndIf
  If HW::v\gpuTemp >= 0 : heat = HeatColor(HW::v\gpuTemp) : EndIf
  Write(32, 21, X - 36, HW::ShortName(HW::v\gpuName$), #C_Green)
  Write(#Edge, 38, X, "Clock:", #C_Yellow) : Write(#Edge, 38, X - 2 * #Edge, Mhz(HW::v\gpuClock), #C_Yellow, AUI::#Text_Right)
  Write(#Edge, 54, 60, "Used", #C_White) : Write(0, 54, X, "Free", #C_White, AUI::#Text_Center) : Write(X - #Edge - 60, 54, 60, "Total", #C_White, AUI::#Text_Right)
  Columns(68, X, HW::v\vramUsed, HW::v\vramTotal, #C_Blue)
  Meter(84, X, used, "VRAM", #C_Blue, #C_Blue)
  Write(#Edge, 100, X, "Memory clock:", #C_Orange) : Write(#Edge, 100, X - 2 * #Edge, Mhz(HW::v\gpuMemoryClock), #C_Orange, AUI::#Text_Right)
  AUI::PaintLine(#Edge, 118, X - #Edge, 118, $FF805030, 1)
  Write(#Edge, 121, X, "Temperature:", #C_Green) : Write(#Edge, 121, X - 2 * #Edge, Celsius(HW::v\gpuTemp), heat, AUI::#Text_Right)
  Write(#Edge, 136, X, "Fan:", #C_Blue) : Write(#Edge, 136, X - 2 * #Edge, fan$, #C_Blue, AUI::#Text_Right)
  Meter(151, X, HW::v\gpu, "GPU", #C_White, #C_Green)
  Grid(#Edge, Y - 52, X - 2 * #Edge, 46)
  Curve(HW::#H_Vram, #Edge, Y - 52, X - 2 * #Edge, 46, 100, #C_Blue) : Curve(HW::#H_Gpu, #Edge, Y - 52, X - 2 * #Edge, 46, 100, #C_Green)
EndProcedure

Procedure PaintCpu(X.f, Y.f)
  Protected i, line.f = 97, ram.f, page.f, heat = #C_Dim, text$ = "n/a"
  If HW::v\ramTotal : ram = 100.0 * HW::v\ramUsed / HW::v\ramTotal : EndIf
  If HW::v\pageTotal : page = 100.0 * HW::v\pageUsed / HW::v\pageTotal : EndIf
  If HW::v\cpuTemp >= 0 : heat = HeatColor(HW::v\cpuTemp) : text$ = Celsius(HW::v\cpuTemp) : EndIf
  Write(X - #Edge - 40, 5, 40, StrF(HW::v\cpu, 0) + "%", #C_White, AUI::#Text_Right | AUI::#Text_Bold, 12)
  Write(32, 21, X - 36, HW::ShortName(HW::v\cpuName$), #C_Green)
  Write(#Edge, 38, X, "Clock: " + Mhz(HW::v\cpuClock), #C_Yellow) : Write(#Edge, 38, X - 2 * #Edge, text$, heat, AUI::#Text_Right | AUI::#Text_Bold)
  Write(#Edge, 54, 60, "Used", #C_White) : Write(0, 54, X, "Free", #C_White, AUI::#Text_Center) : Write(X - #Edge - 60, 54, 60, "Total", #C_White, AUI::#Text_Right)
  Columns(68, X, HW::v\ramUsed, HW::v\ramTotal, #C_Blue) : Columns(82, X, HW::v\pageUsed, HW::v\pageTotal, #C_Orange)
  Meter(line, X, ram, "RAM", #C_Blue, #C_Blue) : line + #Row
  Meter(line, X, page, "Page", #C_Orange, #C_Orange) : line + #Row
  For i = 0 To HW::v\cores - 1 : Meter(line, X, HW::core(i), "Core " + Str(i + 1), Tint(i), Tint(i)) : line + #Row : Next
  Grid(#Edge, Y - 56, X - 2 * #Edge, 50)
  For i = 0 To HW::v\cores - 1 : Curve(HW::#H_Core + i, #Edge, Y - 56, X - 2 * #Edge, 50, 100, Tint(i), 0.9) : Next
  Curve(HW::#H_Ram, #Edge, Y - 56, X - 2 * #Edge, 50, 100, #C_Blue)
EndProcedure

Procedure Traffic(y.f, X.f, up$, down$, left.f, right.f)
  Arrow(left, y + 3, 1, #C_Green) : Write(left + 11, y, right - left - 11, up$, #C_Green)
  Arrow(left, y + #Row + 3, 0, #C_Yellow) : Write(left + 11, y + #Row, right - left - 11, down$, #C_Yellow)
EndProcedure

Procedure PaintNet(X.f, Y.f)
  Protected half.f = X / 2, ping$ = "no answer", inner$ = HW::v\netIp$, outer$ = HW::v\externalIp$, maximum.f = Highest(HW::#H_Down)
  If HW::v\ping >= 0 : ping$ = StrF(HW::v\ping, 1) + " ms" : If HW::v\pingFrom$ : ping$ + " (" + HW::v\pingFrom$ + ")" : EndIf : EndIf
  If HW::pingHost$ = "" : ping$ = "off" : EndIf
  If outer$ = "" : outer$ = "click to look up" : ElseIf hideIp And CountString(outer$, ".") = 3 : outer$ = "hidden" : EndIf
  If inner$ = "" : inner$ = "not connected" : ElseIf hideIp : inner$ = "hidden" : EndIf
  Write(32, 21, X - 36, "Peak: " + Bits(HW::v\netPeak), #C_Green)
  Write(#Edge, 38, 50, "Int IP:", #C_Blue) : Write(56, 38, X - 60, inner$, #C_Blue)
  Write(#Edge, 53, 50, "Ext IP:", #C_Blue) : Write(56, 53, X - 60, outer$, #C_Blue)
  Write(#Edge, 68, 50, "Ping:", #C_Yellow) : Write(56, 68, X - 60, ping$, #C_Yellow)
  Write(#Edge, 83, X - 2 * #Edge, HW::v\netKind$, #C_Orange) : Write(#Edge, 98, X - 2 * #Edge, HW::v\netName$, #C_Orange)
  Traffic(114, X, Bits(HW::v\netUp), Bits(HW::v\netDown), #Edge, half) : Traffic(114, X, Bytes(HW::v\netUp) + "/s", Bytes(HW::v\netDown) + "/s", half + 4, X)
  Grid(#Edge, 148, X - 2 * #Edge, 46)
  If Highest(HW::#H_Up) > maximum : maximum = Highest(HW::#H_Up) : EndIf
  If maximum < 12800 : maximum = 12800 : EndIf ; 100 kbit/s, otherwise every tiny packet would look like a mountain
  Curve(HW::#H_Up, #Edge, 148, X - 2 * #Edge, 46, maximum, #C_Green) : Curve(HW::#H_Down, #Edge, 148, X - 2 * #Edge, 46, maximum, #C_Yellow)
  Write(#Edge + 11, 197, 60, "Current", #C_Blue) : Turn(#Edge + 60, 200, #C_Blue) : Write(half + 15, 197, 50, "Total", #C_Blue) : Turn(half + 48, 200, #C_Blue)
  Traffic(212, X, Bytes(HW::v\netSessionUp), Bytes(HW::v\netSessionDown), #Edge, half) : Traffic(212, X, Bytes(HW::v\netTotalUp), Bytes(HW::v\netTotalDown), half + 4, X)
EndProcedure

#DriveHeight = 65
Procedure PaintDrives(X.f, Y.f)
  Protected line.f = 28, i, half.f = X / 2, used.f, color, bar, highest.f, busy.f
  ForEach HW::drive()
    If line + #DriveHeight > Y - 50 : Break : EndIf ; a drive was plugged in, SizePanels() makes room
    color = Tint(i) : i + 1
    If HW::drive()\busy > busy : busy = HW::drive()\busy : EndIf
    used = 0 : If HW::drive()\total : used = 100.0 * (HW::drive()\total - HW::drive()\free) / HW::drive()\total : EndIf
    bar = #C_Blue : If used >= 90 : bar = $3030E0 : ElseIf used >= 80 : bar = $30D8E8 : EndIf
    Write(#Edge, line, X - 50, HW::drive()\letter$ + " " + HW::drive()\label$, color) : Write(X - #Edge - 40, line, 40, StrF(HW::drive()\busy, 0) + "%", color, AUI::#Text_Right)
    Write(#Edge, line + 15, half + 4, "Used: " + Bytes(HW::drive()\total - HW::drive()\free), #C_Blue, 0, 10.5) : Write(half + 4, line + 15, half, "Free: " + Bytes(HW::drive()\free), #C_Blue, 0, 10.5)
    Write(#Edge, line + 29, half + 4, "Total: " + Bytes(HW::drive()\total), #C_Blue, 0, 10.5) : Bar(half + 4, line + 33, half - #Edge - 4, 8, used, bar)
    Arrow(#Edge, line + 46, 1, color) : Write(#Edge + 11, line + 43, half - 12, Bytes(HW::drive()\write) + "/s", color)
    Arrow(half + 4, line + 46, 0, color) : Write(half + 15, line + 43, half - 15, Bytes(HW::drive()\read) + "/s", color)
    AUI::PaintLine(#Edge, line + 61, X - #Edge, line + 61, $FF805030, 1)
    line + #DriveHeight
  Next
  Write(X - #Edge - 40, 5, 40, StrF(busy, 0) + "%", #C_White, AUI::#Text_Right | AUI::#Text_Bold, 12)
  highest = Highest(HW::#H_Read) : If Highest(HW::#H_Write) > highest : highest = Highest(HW::#H_Write) : EndIf
  If highest < 102400 : highest = 102400 : EndIf
  Grid(#Edge, Y - 48, X - 2 * #Edge, 42)
  Curve(HW::#H_Read, #Edge, Y - 48, X - 2 * #Edge, 42, highest, #C_Yellow) : Curve(HW::#H_Write, #Edge, Y - 48, X - 2 * #Edge, 42, highest, #C_Green)
EndProcedure

Declare Grip(window)
Procedure.l PanelProc(Control.i, *Info, Event.l, Value.l, X.f, Y.f)
  Protected index = *Info
  Select Event
    Case AUI::#Custom_Paint
      AUI::PaintBox(0, 0, X, Y, $FF000000, 0, 0)
      Symbol(index, #Edge, 6)
      AUI::PaintText(30, 4, X - 60, 17, panel(index)\name$, $FFFFFFFF, AUI::#Text_Bold | AUI::#Text_Center, 12.5)
      HW::Lock()
      If HW::v\ready = 0 : Write(0, 60, X, "reading …", #C_Dim, AUI::#Text_Center)
      ElseIf index <= HW::#TopVram : PaintTop(index, X, Y)
      ElseIf index = #P_Gpu : PaintGpu(X, Y)
      ElseIf index = #P_Cpu : PaintCpu(X, Y)
      ElseIf index = #P_Net : PaintNet(X, Y)
      Else : PaintDrives(X, Y) : EndIf
      HW::Unlock()
      If locked = 0 : AUI::PaintBox(1, 1, X - 2, Y - 2, $FF000000 | #C_Yellow, 5, 2) : EndIf ; can be moved
    Case AUI::#Custom_MouseDown
      If index = #P_Net And Y >= 53 And Y < 68 : PostEvent(#PB_Event_Menu, 0, #M_AskIp)
      ElseIf index = #P_Net And Y >= 197 And Y < 212 And X >= #Edge + 56 And X < #Edge + 74 : PostEvent(#PB_Event_Menu, 0, #M_ResetSession)
      ElseIf index = #P_Net And Y >= 197 And Y < 212 And X >= panel(index)\width / 2 + 44 And X < panel(index)\width / 2 + 62 : PostEvent(#PB_Event_Menu, 0, #M_ResetTotal)
      Else ; the mouse goes on while the event is on its way, so the grip is noted now
        Grip(WindowID(index))
        PostEvent(#Ev_Drag, index, 0)
      EndIf
    Case AUI::#Custom_Menu : PostEvent(#Ev_Menu, index, 0)
  EndSelect
EndProcedure

; --- Windows ---

Procedure.l Pixels(units.f) : ProcedureReturn Round(DesktopScaledX(units * zoom / 100), #PB_Round_Nearest) : EndProcedure

Procedure.l SkinProc(Control.i, *Info, Event.l, Value.l, X.f, Y.f)
  Protected i = *Info
  If Event = AUI::#Custom_Paint
    AUI::PaintBox(0, 0, X, Y, skinBack, 0, 0)
    HW::Lock() : SKIN::Paint(panel(i)\doc, 0, 0, 1) : HW::Unlock()
    If locked = 0 : AUI::PaintBox(1, 1, X - 2, Y - 2, $FF000000 | #C_Yellow, 5, 2) : EndIf
  EndIf
EndProcedure

; A design may be transparent anywhere, with soft edges. AsmUI paints it once on black and once on white; how much the two
; differ tells how transparent a point is. Windows then lays the picture over the desktop.
Procedure SkinPicture(i) ; -> image with alpha
  Protected width = Pixels(panel(i)\width), height = Pixels(panel(i)\height), black, white, dc, x, y, *a.Long, *b.Long, a.l, pitch, least = Bool(locked = 0), view = AUI::ViewWindow(panel(i)\view)
  black = CreateImage(#PB_Any, width, height, 32) : white = CreateImage(#PB_Any, width, height, 32)
  If black = 0 Or white = 0 : ProcedureReturn 0 : EndIf
  HW::Lock() : SKIN::now = Date() ; both times the same values
  skinBack = $FF000000 : AUI::CustomRedraw(panel(i)\control) : dc = StartDrawing(ImageOutput(black)) : SendMessage_(view, #WM_PRINTCLIENT, dc, 4) : StopDrawing()
  skinBack = $FFFFFFFF : AUI::CustomRedraw(panel(i)\control) : dc = StartDrawing(ImageOutput(white)) : SendMessage_(view, #WM_PRINTCLIENT, dc, 4) : *b = DrawingBuffer() : pitch = DrawingBufferPitch() : StopDrawing()
  SKIN::now = 0 : HW::Unlock()
  StartDrawing(ImageOutput(black)) : *a = DrawingBuffer()
  For y = 1 To height ; both have the same layout, so the direction of the rows does not matter
    For x = 1 To width
      a = 255 - ((*b\l >> 8) & $FF) + ((*a\l >> 8) & $FF)
      If a > 255 : a = 255 : ElseIf a < least : a = least : EndIf ; unlocked, the mouse finds it everywhere
      *a\l = (*a\l & $FFFFFF) | (a << 24) : *a + 4 : *b + 4
    Next
    *a + pitch - width * 4 : *b + pitch - width * 4
  Next
  StopDrawing() : FreeImage(white)
  ProcedureReturn black
EndProcedure

Procedure ShowSkin(i)
  Protected image = SkinPicture(i), dc, old, area.SIZE, from.POINT, blend.l = ((opacity * 255 / 100) << 16) | (1 << 24)
  If image = 0 : ProcedureReturn : EndIf
  area\cx = ImageWidth(image) : area\cy = ImageHeight(image)
  dc = CreateCompatibleDC_(0) : old = SelectObject_(dc, ImageID(image))
  UpdateLayeredWindow_(WindowID(i), 0, 0, @area, dc, @from, 0, @blend, 2) ; 2 = ULW_ALPHA
  SelectObject_(dc, old) : DeleteDC_(dc) : FreeImage(image)
EndProcedure

Procedure Grip(window) ; the mouse goes on while the event is on its way, so the place where it holds the panel is noted now
  Protected mouse.POINT, place.RECT
  GetCursorPos_(@mouse) : GetWindowRect_(window, @place) : gripX = mouse\x - place\left : gripY = mouse\y - place\top
EndProcedure

Procedure WorkArea(*place.RECT, *work.RECT) ; without the taskbar, of the monitor this place is on or nearest to
  Protected info.MONITORINFO : info\cbSize = SizeOf(MONITORINFO)
  If GetMonitorInfo_(MonitorFromRect_(*place, 2), @info) : CopyStructure(@info\rcWork, *work, RECT) : Else : SystemParametersInfo_(#SPI_GETWORKAREA, 0, *work, 0) : EndIf
EndProcedure

Procedure KeepInside(*area.RECT, *work.RECT) ; a panel that is larger than the screen can be moved freely in that direction
  Protected width = *area\right - *area\left, height = *area\bottom - *area\top
  If width <= *work\right - *work\left - 2 * #Margin
    If *area\left < *work\left + #Margin : *area\left = *work\left + #Margin : ElseIf *area\right > *work\right - #Margin : *area\left = *work\right - #Margin - width : EndIf
    *area\right = *area\left + width
  EndIf
  If height <= *work\bottom - *work\top - 2 * #Margin
    If *area\top < *work\top + #Margin : *area\top = *work\top + #Margin : ElseIf *area\bottom > *work\bottom - #Margin : *area\top = *work\bottom - #Margin - height : EndIf
    *area\bottom = *area\top + height
  EndIf
EndProcedure
Procedure WindowProc(window, message, wParam, lParam)
  Protected *position.WINDOWPOS, *area.RECT, i, near = Pixels(#Gap), width, height, other.RECT, work.RECT, dx, dy, mouse.POINT
  Select message
    Case #WM_WINDOWPOSCHANGING
      If layer = #Layer_Desktop And quiet = 0 And locked
        *position = lParam : *position\hwndInsertAfter = #HWND_BOTTOM : *position\flags & ~#SWP_NOZORDER
      EndIf
    Case #WM_LBUTTONDOWN, #WM_RBUTTONUP ; only designs, in the classic panels AsmUI gets the mouse
      i = GetProp_(window, "PB_WindowID") - 1
      If i >= #Panels : Grip(window) : If message = #WM_LBUTTONDOWN : PostEvent(#Ev_Drag, i, 0) : Else : PostEvent(#Ev_Menu, i, 0) : EndIf : EndIf
    Case #WM_MOUSEACTIVATE : ProcedureReturn 3 ; MA_NOACTIVATE: the program in front stays in front
    Case #WM_MOVING ; snap to the edges of the screen and of the panels beside it, not while Ctrl is held
      ; Windows continues from the place where the panel snapped, so the panel would lose the mouse. It is always calculated from the mouse
      *area = lParam : width = *area\right - *area\left : height = *area\bottom - *area\top : dx = near : dy = near
      GetCursorPos_(@mouse)
      *area\left = mouse\x - gripX : *area\top = mouse\y - gripY : *area\right = *area\left + width : *area\bottom = *area\top + height
      other\left = mouse\x : other\top = mouse\y : other\right = mouse\x + 1 : other\bottom = mouse\y + 1 : WorkArea(@other, @work) ; the monitor with the mouse, so a panel can go to another one
      If GetAsyncKeyState_(#VK_CONTROL) & $8000 : KeepInside(*area, @work) : ProcedureReturn #True : EndIf
      If Abs(*area\left - work\left - #Margin) < Abs(dx) : dx = *area\left - work\left - #Margin : EndIf
      If Abs(*area\right - work\right + #Margin) < Abs(dx) : dx = *area\right - work\right + #Margin : EndIf
      If Abs(*area\top - work\top - #Margin) < Abs(dy) : dy = *area\top - work\top - #Margin : EndIf
      If Abs(*area\bottom - work\bottom + #Margin) < Abs(dy) : dy = *area\bottom - work\bottom + #Margin : EndIf
      For i = 0 To last
        If IsWindow(i) = 0 Or WindowID(i) = window Or panel(i)\visible = 0 : Continue : EndIf
        GetWindowRect_(WindowID(i), @other)
        If *area\top < other\bottom + 2 * near And *area\bottom > other\top - 2 * near ; beside, above or below it, not somewhere else on the screen
          If Abs(*area\left - other\left) < Abs(dx) : dx = *area\left - other\left : EndIf
          If Abs(*area\left - other\right - near) < Abs(dx) : dx = *area\left - other\right - near : EndIf
          If Abs(*area\right - other\left + near) < Abs(dx) : dx = *area\right - other\left + near : EndIf
        EndIf
        If *area\left < other\right + 2 * near And *area\right > other\left - 2 * near
          If Abs(*area\top - other\top) < Abs(dy) : dy = *area\top - other\top : EndIf
          If Abs(*area\top - other\bottom - near) < Abs(dy) : dy = *area\top - other\bottom - near : EndIf
          If Abs(*area\bottom - other\top + near) < Abs(dy) : dy = *area\bottom - other\top + near : EndIf
        EndIf
      Next
      If Abs(dx) < near : *area\left - dx : *area\right = *area\left + width : EndIf
      If Abs(dy) < near : *area\top - dy : *area\bottom = *area\top + height : EndIf
      KeepInside(*area, @work)
      ProcedureReturn #True
  EndSelect
  ProcedureReturn #PB_ProcessPureBasicEvents
EndProcedure

Procedure Heights()
  Protected i
  For i = 0 To #Panels - 1 : panel(i)\width = 190 : panel(i)\height = 236 : Next
  panel(#P_Cpu)\height = 97 + (HW::CoreCount() + 2) * #Row + 64
  panel(#P_Net)\height = 248
  panel(#P_Drives)\height = 28 + HW::DriveCount() * #DriveHeight + 54
EndProcedure

Procedure ApplyPanel(i) ; size, position, opacity, layer
  Protected width = Pixels(panel(i)\width), height = Pixels(panel(i)\height), after = #HWND_NOTOPMOST, area.RECT, work.RECT
  area\left = panel(i)\x : area\top = panel(i)\y : area\right = area\left + width : area\bottom = area\top + height
  WorkArea(@area, @work) : KeepInside(@area, @work) : panel(i)\x = area\left : panel(i)\y = area\top
  If layer = #Layer_Top Or locked = 0 : after = #HWND_TOPMOST : ElseIf layer = #Layer_Desktop : after = #HWND_BOTTOM : EndIf
  quiet = #True
  If after = #HWND_BOTTOM : SetWindowPos_(WindowID(i), #HWND_NOTOPMOST, 0, 0, 0, 0, #SWP_NOMOVE | #SWP_NOSIZE | #SWP_NOACTIVATE) : EndIf
  SetWindowPos_(WindowID(i), after, panel(i)\x, panel(i)\y, width, height, #SWP_NOACTIVATE)
  quiet = #False
  AUI::ViewResize(panel(i)\view, 0, 0, Round(DesktopUnscaledX(width), #PB_Round_Up), Round(DesktopUnscaledY(height), #PB_Round_Up))
  AUI::ViewSetZoom(panel(i)\view, zoom)
  AUI::ControlResize(panel(i)\control, 0, 0, panel(i)\width, panel(i)\height)
  If i >= #Panels : If panel(i)\visible : ShowSkin(i) : EndIf : ProcedureReturn : EndIf
  SetWindowRgn_(WindowID(i), CreateRoundRectRgn_(0, 0, width + 1, height + 1, Pixels(10), Pixels(10)), #True)
  SetLayeredWindowAttributes_(WindowID(i), 0, opacity * 255 / 100, #LWA_ALPHA)
EndProcedure

Procedure.f Covered(i, x, y) ; how much of panel i would lie on other panels at this place, 0 to 1
  Protected k, w, h, width = Pixels(panel(i)\width), height = Pixels(panel(i)\height), sum.f
  For k = 0 To last
    If k = i Or panel(k)\visible = 0 Or panel(k)\placed = 0 : Continue : EndIf
    w = Pixels(panel(k)\width) + panel(k)\x : If x + width < w : w = x + width : EndIf
    h = Pixels(panel(k)\height) + panel(k)\y : If y + height < h : h = y + height : EndIf
    If x > panel(k)\x : w - x : Else : w - panel(k)\x : EndIf
    If y > panel(k)\y : h - y : Else : h - panel(k)\y : EndIf
    If w > 0 And h > 0 : sum + 1.0 * w * h / (width * height) : EndIf
  Next
  ProcedureReturn sum
EndProcedure

Procedure Place(i, x, y, *work.RECT) ; here if it is free and on the screen, otherwise at the free place that is nearest to the top left
  Protected gap = Pixels(#Gap), px, py, width = Pixels(panel(i)\width), height = Pixels(panel(i)\height), least.f = 1e9, now.f
  panel(i)\placed = #False
  If Covered(i, x, y) > 0 Or x < *work\left + #Margin Or y < *work\top + #Margin Or x + width > *work\right - #Margin Or y + height > *work\bottom - #Margin
    py = *work\top + #Margin
    Repeat
      px = *work\left + #Margin
      Repeat
        now = Covered(i, px, py)
        If now < least : least = now : x = px : y = py : EndIf ; if the screen is full, where it covers the least
        px + gap
      Until px + width > *work\right - #Margin Or least = 0
      py + gap
    Until py + height > *work\bottom - #Margin Or least = 0
  EndIf
  panel(i)\x = x : panel(i)\y = y : panel(i)\placed = #True
EndProcedure

Procedure ArrangeIn(all, *work.RECT) ; the lists at the top, the rest in columns at the right edge
  Protected i, x, y, gap = Pixels(#Gap), right = *work\right + gap - #Margin, column = *work\right - #Margin
  If all : For i = 0 To last : panel(i)\placed = #False : Next : EndIf
  y = *work\top + #Margin
  For i = #P_Cpu To #P_Drives
    If panel(i)\visible = 0 : Continue : EndIf
    If y > *work\top + #Margin And y + Pixels(panel(i)\height) > *work\bottom - #Margin : right - Pixels(panel(i)\width) - gap : y = *work\top + #Margin : EndIf
    column = right - Pixels(panel(i)\width) - gap
    If panel(i)\placed = 0 : Place(i, column, y, *work) : EndIf
    y + Pixels(panel(i)\height) + gap
  Next
  x = *work\left + #Margin : y = *work\top + #Margin
  For i = 0 To #P_Gpu
    If panel(i)\visible = 0 : Continue : EndIf
    If x > *work\left + #Margin And x + Pixels(panel(i)\width) > column : x = *work\left + #Margin : y + Pixels(panel(i)\height) + gap : EndIf
    If panel(i)\placed = 0 : Place(i, x, y, *work) : EndIf
    x + Pixels(panel(i)\width) + gap
  Next
  For i = #Panels To last
    If panel(i)\visible And panel(i)\placed = 0 : Place(i, *work\left + #Margin, *work\top + #Margin, *work) : EndIf
  Next
EndProcedure

Procedure Arrange(all)
  Protected work.RECT
  SystemParametersInfo_(#SPI_GETWORKAREA, 0, @work, 0)
  ArrangeIn(all, @work)
EndProcedure

Procedure Separate() ; a panel that is mostly hidden by others, or hides them, gets a free place
  Protected i, work.RECT, moved
  SystemParametersInfo_(#SPI_GETWORKAREA, 0, @work, 0)
  For i = 0 To last
    If panel(i)\visible And Covered(i, panel(i)\x, panel(i)\y) > 0.25 : Place(i, panel(i)\x, panel(i)\y, @work) : moved + 1 : EndIf
  Next
  ProcedureReturn moved
EndProcedure
Procedure BackToScreen() ; a monitor may be gone since the last time
  Protected i, place.RECT
  For i = 0 To last
    place\left = panel(i)\x + 20 : place\top = panel(i)\y + 5 : place\right = panel(i)\x + Pixels(panel(i)\width) - 20 : place\bottom = panel(i)\y + 40
    If MonitorFromRect_(@place, 0) = 0 : panel(i)\placed = #False : EndIf
  Next
EndProcedure

Procedure ChangeZoom(new) ; the distances grow with the panels, measured from the nearer edge
  Protected i, work.RECT, factor.f = new / zoom, width, height, x, y
  SystemParametersInfo_(#SPI_GETWORKAREA, 0, @work, 0)
  Protected Dim oldWidth(last), Dim oldHeight(last)
  For i = 0 To last : oldWidth(i) = Pixels(panel(i)\width) : oldHeight(i) = Pixels(panel(i)\height) : Next
  zoom = new
  For i = 0 To last
    width = Pixels(panel(i)\width) : height = Pixels(panel(i)\height)
    x = work\left + (panel(i)\x - work\left) * factor : y = work\top + (panel(i)\y - work\top) * factor
    If panel(i)\x + oldWidth(i) / 2 > (work\left + work\right) / 2 : x = work\right - (work\right - panel(i)\x - oldWidth(i)) * factor - width : EndIf
    panel(i)\x = x : panel(i)\y = y
  Next
  For i = 0 To last
    If panel(i)\visible And (Covered(i, panel(i)\x, panel(i)\y) > 0.02 Or panel(i)\y + Pixels(panel(i)\height) > work\bottom - #Margin) : Place(i, panel(i)\x, panel(i)\y, @work) : EndIf
  Next
EndProcedure

Procedure ApplyAll()
  Protected i
  For i = 0 To last : ApplyPanel(i) : HideWindow(i, Bool(panel(i)\visible = 0), #PB_Window_NoActivate) : Next
EndProcedure

Procedure OpenPanel(i, *procedure)
  If OpenWindow(i, 0, 0, panel(i)\width, panel(i)\height, panel(i)\name$, #PB_Window_BorderLess | #PB_Window_Invisible) = 0 : ProcedureReturn #False : EndIf
  SetWindowLongPtr_(WindowID(i), #GWL_EXSTYLE, (GetWindowLongPtr_(WindowID(i), #GWL_EXSTYLE) | #WS_EX_TOOLWINDOW | #WS_EX_LAYERED | $08000000) & ~#WS_EX_APPWINDOW) ; $08000000 = WS_EX_NOACTIVATE
  SetWindowCallback(@WindowProc(), i)
  panel(i)\view = AUI::ViewCreate(WindowID(i), 0, 0, panel(i)\width, panel(i)\height)
  If panel(i)\view = 0 : ProcedureReturn #False : EndIf
  panel(i)\control = AUI::CustomCreate(panel(i)\view, 0, 0, panel(i)\width, panel(i)\height, panel(i)\name$, AUI::#Role_General, *procedure, i)
  If i >= #Panels : ShowWindow_(AUI::ViewWindow(panel(i)\view), #SW_HIDE) : EndIf ; it only paints, the window shows the picture
  ProcedureReturn #True
EndProcedure

Procedure OpenPanels()
  Protected i, names$ = "Top CPU Meter,Top GPU Meter,Top IO Meter,Top RAM Meter,Top VRAM Meter,GPU Meter,CPU Meter,Network Meter,Drives Meter"
  For i = 0 To #Panels - 1
    panel(i)\name$ = StringField(names$, i + 1, ",")
    If OpenPanel(i, @PanelProc()) = 0 : ProcedureReturn #False : EndIf
  Next
  ProcedureReturn #True
EndProcedure

; --- Designs ---

Procedure ReadSkin(i) ; again after every change of the file, so the designer shows its work on the desktop at once
  Protected new.SKIN::DOC, path$ = SKIN::folder$ + panel(i)\file$, *canvas.SKIN::ITEM
  panel(i)\stamp = GetFileDate(path$, #PB_Date_Modified)
  If SKIN::Load(@new, path$) = 0 : ProcedureReturn #False : EndIf ; then the old one stays
  HW::Lock() : CopyList(new\item(), panel(i)\doc\item()) : HW::Unlock()
  *canvas = FirstElement(panel(i)\doc\item())
  panel(i)\width = *canvas\n[SKIN::#K_W] : panel(i)\height = *canvas\n[SKIN::#K_H]
  panel(i)\name$ = GetFilePart(panel(i)\file$, #PB_FileSystem_NoExtension)
  ProcedureReturn #True
EndProcedure

Procedure FindSkin(file$)
  Protected i
  For i = #Panels To last : If LCase(panel(i)\file$) = LCase(file$) : ProcedureReturn i : EndIf : Next
  ProcedureReturn -1
EndProcedure

Procedure ScanSkins() ; new and deleted files
  Protected i, file$, NewList files$(), folder = ExamineDirectory(#PB_Any, SKIN::folder$, "*.json")
  If folder = 0 : ProcedureReturn : EndIf
  While NextDirectoryEntry(folder) : If DirectoryEntryType(folder) = #PB_DirectoryEntry_File : AddElement(files$()) : files$() = DirectoryEntryName(folder) : EndIf : Wend
  FinishDirectory(folder) : SortList(files$(), #PB_Sort_Ascending | #PB_Sort_NoCase)
  For i = #Panels To last
    panel(i)\gone = #True : ForEach files$() : If LCase(files$()) = LCase(panel(i)\file$) : panel(i)\gone = #False : EndIf : Next
    If panel(i)\gone And panel(i)\visible : panel(i)\visible = #False : HideWindow(i, #True) : EndIf
  Next
  ForEach files$()
    If FindSkin(files$()) >= 0 Or last >= #Panels + #MaxSkins - 1 : Continue : EndIf
    i = last + 1 : panel(i)\file$ = files$()
    If panel(i)\doc = 0 : panel(i)\doc = AllocateStructure(SKIN::DOC) : EndIf
    If ReadSkin(i) = 0 : Continue : EndIf ; no design
    If OpenPanel(i, @SkinProc()) = 0 : Continue : EndIf
    last = i : panel(i)\visible = #False : panel(i)\placed = #False
    OpenPreferences(setupFile$)
    If PreferenceGroup("Design " + files$())
      panel(i)\visible = ReadPreferenceInteger("Visible", 0)
      panel(i)\x = ReadPreferenceInteger("X", -99999) : panel(i)\y = ReadPreferenceInteger("Y", -99999) : panel(i)\placed = Bool(panel(i)\x <> -99999)
    EndIf
    ClosePreferences()
  Next
EndProcedure

Procedure ReadPositions()
  Protected i, area.RECT
  For i = 0 To last
    If panel(i)\visible : GetWindowRect_(WindowID(i), @area) : panel(i)\x = area\left : panel(i)\y = area\top : EndIf
  Next
EndProcedure

; --- Settings ---

Procedure LoadSetup()
  Protected i
  OpenPreferences(setupFile$)
  PreferenceGroup("General")
  zoom = ReadPreferenceInteger("Zoom", 100) : opacity = ReadPreferenceInteger("Opacity", 90) : layer = ReadPreferenceInteger("Layer", #Layer_Desktop)
  If zoom < 50 Or zoom > 300 : zoom = 100 : EndIf
  If opacity < 30 Or opacity > 100 : opacity = 90 : EndIf
  hideIp = ReadPreferenceInteger("HideIP", 1) : HW::tempSource = ReadPreferenceInteger("TempSource", HW::#Temp_Automatic)
  If HW::tempSource < 0 Or HW::tempSource > HW::#Temp_Amd : HW::tempSource = HW::#Temp_Automatic : EndIf
  HW::pingHost$ = ReadPreferenceString("PingHost", HW::#PingDefault$)
  If HW::pingHost$ = "1.1.1.1" : HW::pingHost$ = HW::#PingDefault$ : EndIf ; the default of the first version
  HW::v\netTotalDown = ReadPreferenceQuad("TotalDown", 0) : HW::v\netTotalUp = ReadPreferenceQuad("TotalUp", 0)
  For i = 0 To last
    PreferenceGroup("Panel" + Str(i + 1))
    panel(i)\visible = ReadPreferenceInteger("Visible", 1)
    panel(i)\x = ReadPreferenceInteger("X", -99999) : panel(i)\y = ReadPreferenceInteger("Y", -99999) : panel(i)\placed = Bool(panel(i)\x <> -99999)
  Next
  ClosePreferences()
EndProcedure

Procedure SaveSetup()
  Protected i
  If testing : ProcedureReturn : EndIf
  ReadPositions()
  If CreatePreferences(setupFile$) = 0 : ProcedureReturn #False : EndIf
  PreferenceGroup("General")
  WritePreferenceInteger("Zoom", zoom) : WritePreferenceInteger("Opacity", opacity) : WritePreferenceInteger("Layer", layer)
  WritePreferenceInteger("HideIP", hideIp) : WritePreferenceInteger("TempSource", HW::tempSource)
  HW::Lock()
  WritePreferenceString("PingHost", HW::pingHost$) : WritePreferenceQuad("TotalDown", HW::v\netTotalDown) : WritePreferenceQuad("TotalUp", HW::v\netTotalUp)
  HW::Unlock()
  For i = 0 To last
    If i < #Panels : PreferenceGroup("Panel" + Str(i + 1)) : Else : PreferenceGroup("Design " + panel(i)\file$) : EndIf
    WritePreferenceInteger("Visible", panel(i)\visible)
    If panel(i)\placed : WritePreferenceInteger("X", panel(i)\x) : WritePreferenceInteger("Y", panel(i)\y) : EndIf
  Next
  ClosePreferences()
  ProcedureReturn #True
EndProcedure

; --- Temperature reader ---

Procedure RunReader(parameter$) ; Windows asks, then the reader sets itself up or removes itself. #False: it did not work, the user knows why
  Protected from$ = GetPathPart(ProgramFilename()), temp$, name$, i, info.SHELLEXECUTEINFO, verb$ = "runas", file$, code.l = -1
  If GetDriveType_(Left(from$, 3)) = #DRIVE_REMOTE Or Left(from$, 2) = "\\" ; programs with administrator rights often do not see network drives
    temp$ = GetTemporaryDirectory() + "DeskMeter setup\" : CreateDirectory(temp$)
    For i = 1 To 3 : name$ = StringField("DeskMeterSensor.exe|AMDFamily17.bin|AMDFamily17-LICENSE.txt", i, "|") : CopyFile(from$ + name$, temp$ + name$) : Next
    from$ = temp$
  EndIf
  file$ = from$ + "DeskMeterSensor.exe"
  If FileSize(file$) <= 0 : MessageRequester(#Name, "DeskMeterSensor.exe is missing beside the program.", #PB_MessageRequester_Warning) : ProcedureReturn #False : EndIf
  info\cbSize = SizeOf(SHELLEXECUTEINFO) : info\fMask = $40 : info\lpVerb = @verb$ : info\lpFile = @file$ : info\lpParameters = @parameter$ : info\nShow = #SW_SHOWNORMAL
  If ShellExecuteEx_(@info) = 0 Or info\hProcess = 0 : MessageRequester(#Name, "Nothing was changed: Windows did not start the setup.", #PB_MessageRequester_Info) : ProcedureReturn #False : EndIf
  If WaitForSingleObject_(info\hProcess, 90000) = 0 : GetExitCodeProcess_(info\hProcess, @code) : EndIf
  CloseHandle_(info\hProcess)
  If temp$ : For i = 1 To 3 : DeleteFile(temp$ + StringField("DeskMeterSensor.exe|AMDFamily17.bin|AMDFamily17-LICENSE.txt", i, "|")) : Next : RemoveDirectory_(temp$) : EndIf
  If code = 0 : ProcedureReturn #True : EndIf
  name$ = "error " + Str(code)
  If code >= 1 And code <= 5 : name$ = StringField("it has no administrator rights|the folder in Program Files cannot be made|its files cannot be copied or deleted|the Windows Task Scheduler refuses the task|the Windows Task Scheduler does not start it", code, "|") : EndIf
  MessageRequester(#Name, "The temperature reader reports: " + name$ + ".", #PB_MessageRequester_Warning)
  ProcedureReturn #False
EndProcedure

Procedure SetupReader() ; #True: it runs
  Protected text$, i, before = HW::tempSource
  If HW::IsRyzen() = 0 : MessageRequester(#Name, "The temperature reader is only made for AMD Ryzen so far. HWiNFO can deliver the temperature of other processors.", #PB_MessageRequester_Info) : ProcedureReturn #False : EndIf
  If SENSE::PawnInstalled() = 0 : MessageRequester(#Name, "The temperature reader needs PawnIO, a signed open-source driver. Please install it from pawnio.eu first, then choose this again.", #PB_MessageRequester_Info) : ProcedureReturn #False : EndIf
  text$ = "Set up the temperature reader?" + #LF$ + #LF$ + "Windows only lets administrators read this sensor. So a small program is copied into Program Files and starts with Windows. It only reads the temperature and the clock, and it takes no commands. DeskMeter itself needs no special rights." + #LF$ + #LF$
  text$ + "Windows asks once now, for DeskMeterSensor.exe. You can remove it at any time with this menu."
  If MessageRequester(#Name, text$, #PB_MessageRequester_YesNo | #PB_MessageRequester_Info) <> #PB_MessageRequester_Yes : ProcedureReturn #False : EndIf
  If RunReader("/install") = 0 : ProcedureReturn #False : EndIf
  HW::tempSource = HW::#Temp_Reader
  For i = 1 To 80 : If HW::readerState > SENSE::#Starting : Break : EndIf : Delay(100) : Next
  If HW::readerState < 0 : HW::tempSource = before : MessageRequester(#Name, "The temperature reader is set up, but does not answer yet. The sensor check shows more.", #PB_MessageRequester_Warning) : ProcedureReturn #False : EndIf
  If HW::readerState > SENSE::#Works : MessageRequester(#Name, "The temperature reader " + SENSE::StateText(HW::readerState) + ".", #PB_MessageRequester_Info) : EndIf
  ProcedureReturn #True
EndProcedure

; --- Menu ---

Procedure ShowMenu(window)
  Protected i, only = -1, count
  ScanSkins()
  For i = 0 To last : If panel(i)\visible : If i < #Panels : count | 1 : only = 0 : Else : count + 2 : only = i : EndIf : EndIf : Next
  If CreatePopupMenu(0)
    If locked : MenuItem(#M_Lock, "Unlock to move the panels") : Else : MenuItem(#M_Lock, "Lock the panels") : EndIf
    MenuBar()
    OpenSubMenu("Interface")
      MenuItem(#M_Only, "Classic panels") : SetMenuItemState(0, #M_Only, Bool(count = 1)) : MenuBar()
      For i = #Panels To last : If panel(i)\gone = 0 : MenuItem(#M_Only + i, panel(i)\name$) : SetMenuItemState(0, #M_Only + i, Bool(count = 2 And only = i)) : EndIf : Next
    CloseSubMenu()
    OpenSubMenu("Show or hide")
      For i = 0 To last
        If i = #Panels : MenuBar() : EndIf
        If panel(i)\gone = 0 : MenuItem(#M_Panel + i, panel(i)\name$) : SetMenuItemState(0, #M_Panel + i, panel(i)\visible) : EndIf
      Next
    CloseSubMenu()
    MenuItem(#M_Designer, "Design your own …")
    MenuItem(#M_Folder, "Open the folder with the designs")
    MenuBar()
    OpenSubMenu("Size")
      For i = 1 To CountString(zooms$, ",") + 1 : MenuItem(#M_Zoom + i, StringField(zooms$, i, ",") + " %") : SetMenuItemState(0, #M_Zoom + i, Bool(Val(StringField(zooms$, i, ",")) = zoom)) : Next
    CloseSubMenu()
    OpenSubMenu("Opacity")
      For i = 1 To CountString(opacities$, ",") + 1 : MenuItem(#M_Opacity + i, StringField(opacities$, i, ",") + " %") : SetMenuItemState(0, #M_Opacity + i, Bool(Val(StringField(opacities$, i, ",")) = opacity)) : Next
    CloseSubMenu()
    OpenSubMenu("Layer")
      MenuItem(#M_Layer + #Layer_Desktop, "Behind all windows") : MenuItem(#M_Layer + #Layer_Normal, "Normal") : MenuItem(#M_Layer + #Layer_Top, "Always on top")
      SetMenuItemState(0, #M_Layer + layer, #True)
    CloseSubMenu()
    MenuBar()
    MenuItem(#M_Arrange, "Back to the standard positions …")
    MenuItem(#M_Hide, "Hide IP addresses") : SetMenuItemState(0, #M_Hide, hideIp)
    MenuItem(#M_AskIp, "Look up the external IP (asks api.ipify.org)")
    MenuItem(#M_Ping, "Ping address …")
    MenuItem(#M_ResetSession, "Set current traffic to zero") : MenuItem(#M_ResetTotal, "Set total traffic to zero")
    MenuBar()
    MenuItem(#M_Check, "Sensor check …")
    OpenSubMenu("CPU temperature")
      MenuItem(#M_Temp + HW::#Temp_Automatic, "Automatic (the first that answers)") : MenuItem(#M_Temp + HW::#Temp_Reader, "Temperature reader with PawnIO (AMD Ryzen)" + Mid(" …", 1, 2 * Bool(HW::readerState < 0)))
      MenuItem(#M_Temp + HW::#Temp_Hwinfo, "HWiNFO") : MenuItem(#M_Temp + HW::#Temp_Amd, "AMD Software (Adrenalin)")
      SetMenuItemState(0, #M_Temp + HW::tempSource, #True)
      If FileSize(SENSE::Folder() + "DeskMeterSensor.exe") >= 0 : MenuBar() : MenuItem(#M_TempRemove, "Remove the temperature reader …") : EndIf
    CloseSubMenu()
    MenuItem(#M_Start, "Start with Windows") : SetMenuItemState(0, #M_Start, START::IsOn())
    MenuBar() : MenuItem(#M_Exit, "Exit")
    SetForegroundWindow_(WindowID(window)) ; otherwise a click elsewhere would not close the menu
    DisplayPopupMenu(0, WindowID(window))
  EndIf
EndProcedure

Procedure TrayIcon() ; a small curve
  Protected image = CreateImage(#PB_Any, 32, 32, 32, #PB_Image_Transparent), i, info.ICONINFO, mask
  StartDrawing(ImageOutput(image))
  DrawingMode(#PB_2DDrawing_AllChannels) : RoundBox(0, 0, 32, 32, 6, 6, RGBA(0, 0, 0, 255))
  For i = 0 To 2 : LineXY(4, 22 + i, 11, 12 + i, RGBA(112, 224, 112, 255)) : LineXY(11, 12 + i, 18, 19 + i, RGBA(112, 224, 112, 255)) : LineXY(18, 19 + i, 27, 7 + i, RGBA(255, 160, 32, 255)) : Next
  StopDrawing()
  mask = CreateBitmap_(32, 32, 1, 1, 0)
  info\fIcon = #True : info\hbmMask = mask : info\hbmColor = ImageID(image)
  i = CreateIconIndirect_(@info)
  DeleteObject_(mask) : FreeImage(image)
  ProcedureReturn i
EndProcedure

Procedure SaveText(file$, text$)
  Protected file = CreateFile(#PB_Any, file$)
  If file : WriteStringFormat(file, #PB_UTF8) : WriteString(file, text$, #PB_UTF8) : CloseFile(file) : EndIf
EndProcedure

Procedure Values() : PostEvent(#Ev_Values) : EndProcedure ; called in the thread

Procedure Redraw()
  Protected i
  For i = 0 To last : If panel(i)\visible : If i < #Panels : AUI::CustomRedraw(panel(i)\control) : Else : ShowSkin(i) : EndIf : EndIf : Next
EndProcedure

Procedure ShowOnly(which) ; 0 = the classic panels, otherwise one design
  Protected i
  For i = 0 To last : panel(i)\visible = Bool((which = 0 And i < #Panels) Or (which And i = which)) : Next
  Arrange(#False) : ApplyAll()
EndProcedure

Procedure CheckSkins() ; once a second
  Protected i, file, name$, show$ = GetPathPart(ProgramFilename()) + "Show.txt"
  For i = #Panels To last
    If panel(i)\visible And GetFileDate(SKIN::folder$ + panel(i)\file$, #PB_Date_Modified) <> panel(i)\stamp And FileSize(SKIN::folder$ + panel(i)\file$) > 0
      ReadPositions() : If ReadSkin(i) : ApplyPanel(i) : EndIf
    EndIf
  Next
  If FileSize(show$) > 0 ; the designer wants to show its design. A file, because Windows blocks messages to a program with administrator rights
    file = ReadFile(#PB_Any, show$, #PB_File_SharedRead) : If file : name$ = GetFilePart(ReadString(file, #PB_UTF8)) : CloseFile(file) : EndIf
    DeleteFile(show$) : ScanSkins() : i = FindSkin(name$)
    If i >= 0 : ReadPositions() : ReadSkin(i) : ShowOnly(i) : SaveSetup() : EndIf
  EndIf
EndProcedure

Procedure Wait(milliseconds)
  Protected limit.q = ElapsedMilliseconds() + milliseconds
  While ElapsedMilliseconds() < limit : If WaitWindowEvent(20) = #Ev_Values : Redraw() : EndIf : Wend
EndProcedure

Procedure Shots(folder$)
  Protected i, area.RECT, image, dc
  hideIp = #True : Wait(8000)
  For i = #Panels To last : image = SkinPicture(i) : SaveImage(image, folder$ + "\" + panel(i)\name$ + ".png", #PB_ImagePlugin_PNG, 0, 32) : FreeImage(image) : Next
  For i = 0 To #Panels - 1
    GetClientRect_(AUI::ViewWindow(panel(i)\view), @area)
    image = CreateImage(#PB_Any, area\right, area\bottom, 24)
    dc = StartDrawing(ImageOutput(image)) : SendMessage_(AUI::ViewWindow(panel(i)\view), #WM_PRINTCLIENT, dc, 4) : StopDrawing()
    SaveImage(image, folder$ + "\" + RemoveString(panel(i)\name$, " ") + ".png", #PB_ImagePlugin_PNG) : FreeImage(image)
  Next
EndProcedure

Global failed, tests, report$
Procedure Expect(name$, got$, wanted$)
  tests + 1 : If got$ <> wanted$ : failed + 1 : report$ + "FAIL " + name$ + ": got [" + got$ + "], wanted [" + wanted$ + "]" + #CRLF$ : EndIf
EndProcedure

Procedure TestPing() ; with a server of our own, so it does not depend on the Internet
  Protected server, port, from.String, time.f
  Expect("host", HW::HostOf("my.server.com:27015"), "my.server.com") : Expect("port", Str(HW::PortOf("my.server.com:27015")), "27015") : Expect("no port", Str(HW::PortOf("my.server.com")), "443")
  For port = 47210 To 47230 : server = CreateNetworkServer(#PB_Any, port, #PB_Network_TCP | #PB_Network_IPv4, "127.0.0.1") : If server : Break : EndIf : Next
  time = HW::Reach("127.0.0.1:" + Str(port), @from, #False) : Expect("TCP answers", Str(Bool(time >= 0 And time < 500)) + from\s, "1TCP")
  CloseNetworkServer(server)
  time = HW::Reach("127.0.0.1:" + Str(port), @from, #False) : Expect("nobody there", StrF(time, 0) + from\s, "-1")
  time = HW::Reach("127.0.0.1", @from) : Expect("a real ping comes first", Str(Bool(time >= 0)) + from\s, "1")
EndProcedure

Procedure TestLayout() ; no panel may cover another one, on any screen that has enough room
  Protected i, k, work.RECT, bad, oldZoom = zoom, height = panel(#P_Cpu)\height, drives = panel(#P_Drives)\height, off
  panel(#P_Cpu)\height = 97 + 34 * #Row + 64 : panel(#P_Drives)\height = 28 + 10 * #DriveHeight + 54 ; 32 threads, ten drives
  For k = 1 To 6
    work\left = 0 : work\top = 0 : work\right = Val(StringField("1920,2560,3840,3440,3840,2522", k, ",")) : work\bottom = Val(StringField("1040,1400,2120,1400,2120,1976", k, ","))
    zoom = Val(StringField("75,100,100,100,150,100", k, ",")) * 100 / DesktopScaledX(100) : bad = 0 : off = 0
    ArrangeIn(#True, @work)
    For i = 0 To last
      If panel(i)\visible = 0 : Continue : EndIf
      If Covered(i, panel(i)\x, panel(i)\y) > 0 : bad + 1 : EndIf
      If panel(i)\x < #Margin Or panel(i)\y < #Margin Or panel(i)\x + Pixels(panel(i)\width) > work\right - #Margin Or panel(i)\y + Pixels(panel(i)\height) > work\bottom - #Margin : off + 1 : EndIf
    Next
    Expect("covered on " + Str(work\right) + "x" + Str(work\bottom), Str(bad), "0") : Expect("outside of " + Str(work\right) + "x" + Str(work\bottom), Str(off), "0")
  Next
  panel(2)\x = panel(0)\x : panel(2)\y = panel(0)\y : Expect("one behind another", Str(Bool(Covered(2, panel(2)\x, panel(2)\y) > 0.9)), "1") ; exactly what must not stay
  Place(2, panel(2)\x, panel(2)\y, @work) : Expect("gets a free place", StrF(Covered(2, panel(2)\x, panel(2)\y), 2), "0.00")
  zoom = oldZoom : panel(#P_Cpu)\height = height : panel(#P_Drives)\height = drives
EndProcedure

Procedure TestSkins()
  Protected i, first.SKIN::DOC, second.SKIN::DOC, text$, image, a, b, *item.SKIN::ITEM
  Expect("five designs or more", Str(Bool(last - #Panels + 1 >= 5)), "1")
  For i = #Panels To last
    text$ = SKIN::Text(panel(i)\doc) : Expect(panel(i)\name$ + " parses", Str(SKIN::Parse(@first, text$)), "1") : Expect(panel(i)\name$ + " unchanged after saving", SKIN::Text(@first), text$)
    ForEach panel(i)\doc\item() : *item = panel(i)\doc\item()
      If SKIN::type(*item\type)\has[SKIN::#K_Image] And *item\s$[SKIN::#K_Image] : Expect(panel(i)\name$ + " has " + *item\s$[SKIN::#K_Image], Str(Bool(SKIN::FilePath(*item\s$[SKIN::#K_Image]) <> "")), "1") : EndIf
      If SKIN::type(*item\type)\has[SKIN::#K_Value] And *item\s$[SKIN::#K_Value] : Expect("value " + *item\s$[SKIN::#K_Value], Str(Bool(FindString(#LF$ + SKIN::Names(), #LF$ + *item\s$[SKIN::#K_Value] + "|") > 0)), "1") : EndIf
    Next
  Next
  *item = SKIN::Clear(@first) : SKIN::Set(*item, SKIN::#K_W, "100") : SKIN::Set(*item, SKIN::#K_H, "100") : SKIN::Set(*item, SKIN::#K_Radius, "50") : SKIN::Set(*item, SKIN::#K_Color, "#FF000080")
  i = FindSkin("Orbit.json")
  If i >= 0
    CopyList(panel(i)\doc\item(), second\item()) : CopyList(first\item(), panel(i)\doc\item()) : image = SkinPicture(i)
    StartDrawing(ImageOutput(image)) : DrawingMode(#PB_2DDrawing_AllChannels) : a = Point(0, 0) : b = Point(Pixels(50), Pixels(50)) : StopDrawing() : FreeImage(image)
    Expect("the corner of a circle is transparent", Str(Alpha(a)), "0") : Expect("half transparent", Str(Bool(Abs(Alpha(b) - 128) < 3)), "1") : Expect("its colour", Str(Bool(Abs(Red(b) - 128) < 3 And Green(b) < 3)), "1")
    CopyList(second\item(), panel(i)\doc\item())
  EndIf
  Expect("network path", SKIN::FilePath("\\server\x.png"), "") : Expect("network path with slashes", SKIN::FilePath("//server/x.png"), "") : Expect("out of the folder", SKIN::FilePath("../../x.png"), "")
  Expect("no JSON", Str(SKIN::Parse(@second, "{ oh")), "0") : Expect("other JSON", Str(SKIN::Parse(@second, "[1,2]")), "0") : Expect("empty", Str(SKIN::Parse(@second, "")), "0")
  Expect("odd values", Str(SKIN::Parse(@second, ~"{\"canvas\":{\"w\":1e99,\"h\":-5,\"color\":7,\"image\":null},\"items\":[5,{\"type\":\"nonsense\"},{\"type\":3},{\"type\":\"bar\",\"dir\":\"sideways\",\"max\":0,\"segments\":-3}]}")), "1")
  Expect("one item is left", Str(ListSize(second\item())), "2") : FirstElement(second\item()) : Expect("limited size", Str(second\item()\n[SKIN::#K_W]) + "x" + Str(second\item()\n[SKIN::#K_H]), "4000x40")
  Expect("quotes and line breaks", Str(Bool(SKIN::ColorOf("#12345678") <> 0)) + SKIN::ColorText(SKIN::ColorOf("#12345678")), "1#12345678") : Expect("no colour", Str(SKIN::ColorOf("#12")) + SKIN::ColorText(0), "0none")
  *item = SKIN::Add(@second, SKIN::#T_Text) : SKIN::Set(*item, SKIN::#K_Text, ~"a \"b\" \\ c\nd") : SKIN::Parse(@first, SKIN::Text(@second)) : LastElement(first\item()) : Expect("text survives", first\item()\s$[SKIN::#K_Text], ~"a \"b\" \\ c\nd")
  SKIN::Parse(@first, ~"{\"canvas\":{},\"items\":[{\"type\":\"list\",\"rainbow\":1},{\"type\":\"list\",\"rainbow\":true},{\"type\":\"list\",\"rainbow\":0}]}") : text$ = "" : ForEach first\item() : text$ + Str(first\item()\n[SKIN::#K_Rainbow]) : Next : Expect("switches as number and word", text$, "0110")
  Expect("template", SKIN::Fill("a {nonsense} {b"), "a n/a {b")
EndProcedure

Procedure Test(file$)
  Protected i, sum.f, last.d, memory, *shared.SENSE::SHARED, copy.SENSE::SHARED, *amd = AllocateMemory(480)
  START::name$ = "DeskMeter self-test" ; never the real entry
  START::Change(ProgramFilename()) : Expect("starts with Windows", Str(START::IsOn()), "1")
  START::Change("C:\Other\DeskMeter.exe") : Expect("another copy starts", Str(START::IsOn()), "0")
  START::Change("") : Expect("does not start", Str(START::IsOn()), "0")
  ; the shared memory of the temperature reader, played by the test
  HW::pause = #True : Delay(1500) : SENSE::Close() : SENSE::mapName$ = "Local\DeskMeter_SelfTest"
  Expect("no reader", Str(SENSE::Look(@copy)), "0")
  memory = CreateFileMapping_(#INVALID_HANDLE_VALUE, 0, #PAGE_READWRITE, 0, SizeOf(SENSE::SHARED), SENSE::mapName$)
  *shared = MapViewOfFile_(memory, #FILE_MAP_WRITE, 0, 0, SizeOf(SENSE::SHARED))
  *shared\magic = SENSE::#Magic : *shared\size = SizeOf(SENSE::SHARED) : *shared\time = SENSE::Uptime() : *shared\temp = 45.5
  Expect("reader", Str(SENSE::Look(@copy)) + StrF(copy\temp, 1), "145.5")
  *shared\counter = 1 : Expect("reader is writing", Str(SENSE::Look(@copy)), "0")
  *shared\counter = 2 : *shared\time - 6000 : Expect("reader has ended", Str(SENSE::Look(@copy)), "0")
  *shared\time + 6000 : *shared\magic = 1 : Expect("something else", Str(SENSE::Look(@copy)), "0")
  SENSE::Close() : UnmapViewOfFile_(*shared) : CloseHandle_(memory) : SENSE::mapName$ = "Global\DeskMeter_Sensor" : HW::pause = #False
  ; the figures AMD Software shares: clock, voltage, temperature
  PokeD(*amd + 456, 2432.7) : PokeD(*amd + 464, 1.199) : PokeD(*amd + 472, 58.5) : Expect("AMD", StrF(SENSE::AmdValue(*amd, 1000), 1), "58.5")
  Expect("AMD still fresh", StrF(SENSE::AmdValue(*amd, 20000), 1), "58.5") : Expect("AMD has ended", StrF(SENSE::AmdValue(*amd, 21000), 1), "-1.0")
  PokeD(*amd + 472, 395) : Expect("AMD too hot", StrF(SENSE::AmdValue(*amd, 22000), 1), "-1.0")
  PokeD(*amd + 472, 58) : PokeD(*amd + 464, 2432) : Expect("AMD other layout", StrF(SENSE::AmdValue(*amd, 23000), 1), "-1.0") : FreeMemory(*amd)
  Expect("GB", Bytes(23.37 * 1073741824), "23.37 GB") : Expect("0", Bytes(0), "0.000 kB") : Expect("TB", Bytes(3.147 * 1099511627776), "3.147 TB") : Expect("MB", Bytes(880.35 * 1048576), "880.4 MB")
  Expect("short", Short(480.2 * 1024), "480.2 kB") : Expect("bits", Bits(125000), "1.0 Mbit/s") : Expect("no bits", Bits(0), "0.0 kbit/s")
  Expect("AMD name", HW::ShortName("AMD Ryzen 9 5950X 16-Core Processor            "), "Ryzen 9 5950X")
  Expect("Intel name", HW::ShortName("Intel(R) Core(TM) i7-12700K CPU @ 3.60GHz"), "Core i7-12700K") : Expect("GPU name", HW::ShortName("NVIDIA GeForce RTX 3080"), "GeForce RTX 3080")
  Expect("Ryzen", StrF(SENSE::RyzenTemperature(364 << 21, "Ryzen 9 5950X"), 3), "45.500") : Expect("Ryzen range", StrF(SENSE::RyzenTemperature((873 << 21) | $80000, "Ryzen 9 5950X"), 3), "60.125")
  Expect("chiplet", StrF(SENSE::ChipletTemperature($A78), 3), "30.000") : Expect("no chiplet", StrF(SENSE::ChipletTemperature(0), 0), "-1")
  Expect("Ryzen highest bit", StrF(SENSE::RyzenTemperature((1200 << 21) | $30000, "Ryzen 9 5950X"), 3), "101.000") : Expect("2700X", StrF(SENSE::RyzenTemperature(480 << 21, "AMD Ryzen 7 2700X"), 3), "50.000")
  TestLayout() : TestPing() : TestSkins()
  Wait(4000)
  HW::Lock()
  Expect("values arrive", Str(HW::v\ready), "1") : Expect("load in range", Str(Bool(HW::v\cpu >= 0 And HW::v\cpu <= 100)), "1") : Expect("memory", Str(Bool(HW::v\ramUsed > 0 And HW::v\ramUsed < HW::v\ramTotal)), "1")
  For i = 0 To HW::v\cores - 1 : sum + HW::core(i) : Next : Expect("the cores make the load", Str(Bool(Abs(sum / HW::v\cores - HW::v\cpu) < 0.1)), "1")
  Expect("list of programs", Str(HW::topCount(HW::#TopRam)), "10") : last = 1e30
  For i = 0 To HW::topCount(HW::#TopRam) - 1 : Expect("order " + Str(i), Str(Bool(HW::top(HW::#TopRam, i)\size <= last)), "1") : last = HW::top(HW::#TopRam, i)\size : Next
  Expect("drives", Str(ListSize(HW::drive())), Str(HW::DriveCount()))
  HW::Unlock()
  SaveText(file$, report$ + Str(tests - failed) + " of " + Str(tests) + " passed" + #CRLF$)
EndProcedure

; --- Main program ---

Define mode$ = ProgramParameter(0), target$ = ProgramParameter(1), event, window, i, icon, saveAt.q, text$, drives, area.RECT
If mode$ = "/check"
  HW::Start(@Values()) : Delay(7000) : SaveText(target$, HW::Report()) : HW::Stop() : End
EndIf
If mode$ <> "/shot" And mode$ <> "/test"
  handleSingle = CreateMutex_(0, #True, "DeskMeter_ZebnClaude")
  If handleSingle = 0 Or GetLastError_() = #ERROR_ALREADY_EXISTS : End : EndIf
EndIf
If AUI::Init() = 0 : MessageRequester(#Name, "AsmUI does not start, error " + Str(AUI::LastError())) : End 1 : EndIf
AUI::ThemeSet(AUI::#Theme_Dark) : AUI::ThemeSetColor(AUI::#Theme_Dark, AUI::#Palette_Background, 0)
LoadSetup() : Heights() : SKIN::Setup(GetPathPart(ProgramFilename()) + "Skins\") : SKIN::hideIp = hideIp
If OpenPanels() = 0 : MessageRequester(#Name, "The panels could not be opened, error " + Str(AUI::LastError())) : End 1 : EndIf
ScanSkins() : BackToScreen() : Arrange(#False) : drives = HW::DriveCount()
HW::Start(@Values())
If mode$ = "/shot" Or mode$ = "/test"
  testing = #True
  For i = 0 To last : ApplyPanel(i) : Next
  If mode$ = "/shot" : Shots(target$) : Else : Test(target$) : EndIf
  HW::Stop() : AUI::Shutdown() : End Bool(failed > 0)
EndIf
ApplyAll()
icon = TrayIcon() : AddSysTrayIcon(0, WindowID(0), icon) : SysTrayIconToolTip(0, #Name)
saveAt = ElapsedMilliseconds() + 300000

Repeat
  event = WaitWindowEvent() : window = EventWindow()
  Select event
    Case #Ev_Values
      CheckSkins() : Redraw()
      If ElapsedMilliseconds() > saveAt : SaveSetup() : saveAt = ElapsedMilliseconds() + 300000 : EndIf ; the traffic survives a crash
      If HW::DriveCount() <> drives : drives = HW::DriveCount() : Heights() : ReadPositions() : ApplyPanel(#P_Drives) : EndIf
    Case #Ev_Drag
      i = #VK_LBUTTON : If GetSystemMetrics_(#SM_SWAPBUTTON) : i = #VK_RBUTTON : EndIf
      If locked = 0 And GetAsyncKeyState_(i) & $8000 ; after a short click the button is already up, then the panel would stick to the mouse
        SetWindowPos_(WindowID(window), #HWND_TOPMOST, 0, 0, 0, 0, #SWP_NOMOVE | #SWP_NOSIZE | #SWP_NOACTIVATE) ; in front of the other panels
        ReleaseCapture_() : SendMessage_(WindowID(window), #WM_NCLBUTTONDOWN, #HTCAPTION, 0) ; Windows moves the panel until the button is released
        SaveSetup()
      EndIf
    Case #Ev_Menu : ShowMenu(window)
    Case #PB_Event_SysTray : If EventType() = #PB_EventType_RightClick Or EventType() = #PB_EventType_LeftClick : ShowMenu(0) : EndIf
    Case #PB_Event_Menu
      i = EventMenu() : ReadPositions()
      Select i
        Case #M_Panel To #M_Panel + #Panels + #MaxSkins - 1
          i - #M_Panel : panel(i)\visible = 1 - panel(i)\visible
          Arrange(#False) : ApplyPanel(i) : HideWindow(i, Bool(panel(i)\visible = 0), #PB_Window_NoActivate)
        Case #M_Zoom + 1 To #M_Zoom + 9 : ChangeZoom(Val(StringField(zooms$, i - #M_Zoom, ","))) : ApplyAll()
        Case #M_Opacity + 1 To #M_Opacity + 9 : opacity = Val(StringField(opacities$, i - #M_Opacity, ",")) : ApplyAll()
        Case #M_Layer To #M_Layer + #Layer_Top : layer = i - #M_Layer : ApplyAll()
        Case #M_Lock
          locked = 1 - locked
          If locked = 0 : Separate() : EndIf
          ApplyAll()
        Case #M_Only : ShowOnly(0)
        Case #M_Only + #Panels To #M_Only + #Panels + #MaxSkins - 1 : ShowOnly(i - #M_Only)
        Case #M_Folder : RunProgram("explorer.exe", #DQUOTE$ + RTrim(SKIN::folder$, "\") + #DQUOTE$, "")
        Case #M_Designer
          text$ = "" : For i = #Panels To last : If panel(i)\visible : text$ = panel(i)\file$ : EndIf : Next
          SaveText(GetPathPart(ProgramFilename()) + "Edit.txt", text$)
          RunProgram("explorer.exe", #DQUOTE$ + GetPathPart(ProgramFilename()) + "DeskMeterDesigner.exe" + #DQUOTE$, "") ; through the Explorer it runs without administrator rights, otherwise it could not take pictures from there
        Case #M_Hide : hideIp = 1 - hideIp : SKIN::hideIp = hideIp
        Case #M_AskIp : HW::AskExternalIp()
        Case #M_Ping
          text$ = InputRequester(#Name, "Name or address of the server, for example of your game. With a port for TCP: my.server.com:27015" + #LF$ + "If it does not answer a ping, the time to open a TCP connection is shown. Enter off for no ping.", HW::pingHost$, 0, WindowID(window))
          text$ = RemoveString(Trim(text$), " ")
          If text$ ; empty = closed without OK
            If LCase(text$) = "off" : text$ = "" : EndIf
            HW::Lock() : HW::pingHost$ = text$ : HW::v\ping = -1 : HW::v\pingFrom$ = "" : HW::Unlock()
          EndIf
        Case #M_ResetSession : HW::Lock() : HW::v\netSessionDown = 0 : HW::v\netSessionUp = 0 : HW::v\netPeak = 0 : HW::Unlock()
        Case #M_ResetTotal : HW::Lock() : HW::v\netTotalDown = 0 : HW::v\netTotalUp = 0 : HW::Unlock()
        Case #M_Arrange
          If MessageRequester(#Name, "Move all panels back to the standard positions? Your own positions are lost.", #PB_MessageRequester_YesNo | #PB_MessageRequester_Info) = #PB_MessageRequester_Yes : Arrange(#True) : ApplyAll() : EndIf
        Case #M_Check
          text$ = HW::Report() : SaveText(GetPathPart(ProgramFilename()) + "SensorCheck.txt", text$)
          MessageRequester(#Name + " - sensor check", text$ + #CRLF$ + "Also saved as SensorCheck.txt beside the program.", #PB_MessageRequester_Info)
        Case #M_Temp + HW::#Temp_Reader : If HW::readerState >= 0 Or SetupReader() : HW::tempSource = HW::#Temp_Reader : EndIf
        Case #M_Temp To #M_Temp + HW::#Temp_Amd : HW::tempSource = i - #M_Temp
        Case #M_TempRemove : If RunReader("/remove") And HW::tempSource = HW::#Temp_Reader : HW::tempSource = HW::#Temp_Automatic : EndIf
        Case #M_Start
          If START::IsOn() : START::Change("") : ElseIf START::Change(ProgramFilename()) = 0 : MessageRequester(#Name, "Windows did not save the setting.", #PB_MessageRequester_Warning) : EndIf
        Case #M_Exit : Break
      EndSelect
      SaveSetup() : Redraw()
  EndSelect
ForEver
SaveSetup()
RemoveSysTrayIcon(0) : HW::Stop() : AUI::Shutdown()
