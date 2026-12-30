; Sensor.pbi - what DeskMeter and its temperature reader have in common. Author: ZebnClaude
;
; DeskMeterSensor.exe reads the processor with administrator rights and writes a few numbers into shared memory. Everybody signed in
; to this PC may read them, nobody but Windows and administrators may write them. DeskMeter itself needs no special rights.

DeclareModule SENSE
  #Magic = $31534D44 ; "DMS1"
  Enumeration ; state of the reader
    #Starting
    #Works
    #NoPawnIO
    #NoModule
    #Refused
    #NotRyzen
    #NoValue
    #NoAccess
  EndEnumeration
  Structure SHARED
    magic.l
    size.l
    counter.l ; odd while the reader is writing
    state.l
    time.q    ; milliseconds since Windows started, renewed once a second while the reader lives
    temp.f    ; -1 = unknown, like all the others
    clock.f
    clockPauses.f
    clockAll.f
    chiplet.f[8]
  EndStructure
  Global mapName$ = "Global\DeskMeter_Sensor" ; the self-test uses another one
  Global amdName$ = "954b280e-5529-4492-bab2-bb7a502552f8"

  Declare.q Uptime()         ; milliseconds since Windows started, the same in every program
  Declare Look(*copy.SHARED) ; #False: the reader does not run
  Declare Close()            ; the reader rests while nobody has its memory open
  Declare.s StateText(state)
  Declare.f AmdTemperature() ; -1 = unknown
  Declare.f AmdValue(*map, now.q) ; public only for the test
  Declare AmdThere()         ; does AMD Software share its figures?
  Declare PawnInstalled()
  Declare.s Folder()         ; where the reader is installed
  Declare.f RyzenTemperature(raw.l, name$)
  Declare.f ChipletTemperature(raw.l)
EndDeclareModule

Module SENSE
  EnableExplicit
  Import "kernel32.lib" : GetTickCount64.q() : EndImport
  Global handle, *shared.SHARED, amdLast.q, amdClock.q, amdSince.q

  Procedure.q Uptime() : ProcedureReturn GetTickCount64() : EndProcedure

  Procedure Close()
    If *shared : UnmapViewOfFile_(*shared) : *shared = 0 : EndIf
    If handle : CloseHandle_(handle) : handle = 0 : EndIf
  EndProcedure

  Procedure Look(*copy.SHARED)
    Protected try, before.l, age.q
    If *shared = 0
      handle = OpenFileMapping_(#FILE_MAP_READ, #False, mapName$)
      If handle : *shared = MapViewOfFile_(handle, #FILE_MAP_READ, 0, 0, SizeOf(SHARED)) : EndIf
      If *shared = 0 : Close() : ProcedureReturn #False : EndIf
    EndIf
    For try = 1 To 20
      before = *shared\counter
      CopyMemory(*shared, *copy, SizeOf(SHARED))
      If before & 1 = 0 And before = *shared\counter
        age = Uptime() - *copy\time
        If *copy\magic = #Magic And *copy\size = SizeOf(SHARED) And age < 5000 : ProcedureReturn #True : EndIf
        Break
      EndIf
      Delay(1)
    Next
    Close() ; the reader ended or was replaced: look for a new one the next time
    ProcedureReturn #False
  EndProcedure

  Procedure.s StateText(state)
    Select state
      Case #Starting : ProcedureReturn "is starting"
      Case #Works    : ProcedureReturn "works"
      Case #NoPawnIO : ProcedureReturn "runs, but PawnIO is not installed"
      Case #NoModule : ProcedureReturn "runs, but AMDFamily17.bin is missing"
      Case #Refused  : ProcedureReturn "runs, but PawnIO refuses AMDFamily17.bin"
      Case #NotRyzen : ProcedureReturn "runs, but it is only made for AMD Ryzen so far"
      Case #NoValue  : ProcedureReturn "runs, but the sensor gives no value (normal in a virtual machine)"
      Case #NoAccess : ProcedureReturn "runs, but may not use PawnIO"
    EndSelect
    ProcedureReturn "answers with something unknown"
  EndProcedure

  ; AMD Software (Adrenalin) starts CPUMetricsServer.exe, which leaves its figures in shared memory for its own window. AMD does not
  ; document this. The layout was found by Brayan Ortega, github.com/BrayanOrteg/aegis (MIT). Clock and voltage are only looked at to see
  ; whether it is still the same layout: an unknown temperature is better than a wrong one
  Procedure.f AmdValue(*map, now.q)
    Protected clock.d = PeekD(*map + 456), volts.d = PeekD(*map + 464), temp.d = PeekD(*map + 472)
    If PeekQ(*map + 472) <> amdLast Or PeekQ(*map + 456) <> amdClock Or amdSince = 0
      amdLast = PeekQ(*map + 472) : amdClock = PeekQ(*map + 456) : amdSince = now
    EndIf
    If now - amdSince >= 20000 : ProcedureReturn -1 : EndIf ; nobody writes any more
    If temp >= 1 And temp <= 125 And clock >= 100 And clock <= 10000 And volts >= 0.2 And volts <= 2.5 : ProcedureReturn temp : EndIf
    ProcedureReturn -1
  EndProcedure

  Procedure.f AmdTemperature()
    Protected amd = OpenFileMapping_(#FILE_MAP_READ, #False, amdName$), *map, result.f = -1
    If amd = 0 : amdSince = 0 : ProcedureReturn -1 : EndIf
    *map = MapViewOfFile_(amd, #FILE_MAP_READ, 0, 0, 480) ; fails if there is less
    If *map : result = AmdValue(*map, Uptime()) : UnmapViewOfFile_(*map) : EndIf
    CloseHandle_(amd)
    ProcedureReturn result
  EndProcedure

  Procedure AmdThere()
    Protected amd = OpenFileMapping_(#FILE_MAP_READ, #False, amdName$)
    If amd : CloseHandle_(amd) : EndIf
    ProcedureReturn Bool(amd)
  EndProcedure

  Procedure PawnInstalled()
    Protected device = CreateFile_("\\?\GLOBALROOT\Device\PawnIO", #GENERIC_READ | #GENERIC_WRITE, #FILE_SHARE_READ | #FILE_SHARE_WRITE, 0, #OPEN_EXISTING, #FILE_ATTRIBUTE_NORMAL, 0)
    If device <> -1 : CloseHandle_(device) : ProcedureReturn #True : EndIf
    ProcedureReturn Bool(GetLastError_() = #ERROR_ACCESS_DENIED) ; it is there, but only for administrators
  EndProcedure

  Procedure.s Folder() ; asks Windows and not the environment, which every program can change
    Protected Dim path.c(#MAX_PATH)
    If SHGetFolderPath_(0, $26, 0, 0, @path()) : ProcedureReturn "" : EndIf ; $26 = Program Files
    ProcedureReturn PeekS(@path()) + "\DeskMeter Sensor\"
  EndProcedure

  Procedure.f RyzenTemperature(raw.l, name$)
    ; THM_TCON_CUR_TMP: the upper 11 bits count eighths of a degree. Two flags say that the scale starts at -49 degrees
    Protected eighths.l = (raw >> 21) & $7FF, result.f = eighths * 0.125
    If (raw & $80000) <> 0 Or (raw & $30000) = $30000 : result - 49 : EndIf
    ; the first generations report a value that is too high, for the fans
    If FindString(name$, "1600X") Or FindString(name$, "1700X") Or FindString(name$, "1800X") : result - 20
    ElseIf FindString(name$, "2700X") : result - 10
    ElseIf FindString(name$, "Threadripper 19") Or FindString(name$, "Threadripper 29") : result - 27
    EndIf
    ProcedureReturn result
  EndProcedure

  Procedure.f ChipletTemperature(raw.l) ; the lower 12 bits count eighths of a degree from -305 degrees, 0 = there is none
    Protected eighths.l = raw & $FFF
    If eighths = 0 : ProcedureReturn -1 : EndIf
    ProcedureReturn eighths * 0.125 - 305
  EndProcedure
EndModule
