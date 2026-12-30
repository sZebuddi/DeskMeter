; Hardware.pbi - reads the computer directly, without HWiNFO, Lua or other helper programs. Author: ZebnClaude
;
;   Processes, processor, memory   NtQuerySystemInformation
;   Graphics load and memory       performance counters of Windows (PDH), the same source as the Task Manager
;   Graphics temperature, clock    NVIDIA: nvml.dll of the driver. Others: D3DKMTQueryAdapterInfo, like the Task Manager
;   Processor temperature          PawnIO, a signed driver (needs administrator rights), or HWiNFO if it is running
;   Network, drives                iphlpapi and PDH
;
; One thread reads everything once a second. Lock() before reading the variables below, Unlock() afterwards.
XIncludeFile "Net_Tools.pbi"

DeclareModule HW
  #Points = 100 ; length of the curves
  #TopRows = 10
  #MaxCores = 64
  Enumeration ; the lists of programs
    #TopCpu
    #TopGpu
    #TopIo
    #TopRam
    #TopVram
  EndEnumeration
  Enumeration ; curves
    #H_Cpu
    #H_Gpu
    #H_Io
    #H_Ram
    #H_Vram
    #H_Down
    #H_Up
    #H_Read
    #H_Write
    #H_Core ; and the following ones, one per core
  EndEnumeration

  Structure TOPROW
    name$
    size.d ; bytes, or bytes per second for #TopIo
    percent.f
  EndStructure

  Structure DRIVE
    letter$
    label$
    total.q
    free.q
    busy.f
    read.d
    write.d
  EndStructure

  Structure VALUES
    cores.l
    cpuName$
    cpu.f
    cpuClock.f ; MHz, the fastest core while it works
    cpuClockFrom$ ; PawnIO = measured, Windows = as Windows tells it, which may stand still
    clockPauses.f ; the fastest core with its pauses, -1 = unknown
    clockAll.f ; the average of all threads with their pauses
    cpuTemp.f ; -1 = unknown
    cpuTempFrom$ ; where it comes from, or why it is missing
    ramTotal.q
    ramUsed.q
    pageTotal.q
    pageUsed.q
    gpuName$
    gpu.f
    gpuClock.f ; MHz, -1 = unknown
    gpuMemoryClock.f
    gpuTemp.f
    gpuFan.f ; percent (NVIDIA) or revolutions (others), -1 = unknown
    gpuFanUnit$
    gpuFrom$
    vramTotal.q
    vramUsed.q
    netName$
    netKind$
    netIp$
    netDown.d ; bytes per second
    netUp.d
    netPeak.d
    netSessionDown.q
    netSessionUp.q
    netTotalDown.q
    netTotalUp.q
    ping.f ; milliseconds, -1 = no answer
    pingFrom$ ; "" = a real ping, "TCP" = opening a connection, "router" = the Internet did not answer, this is the way to the router
    externalIp$
    ready.l
  EndStructure

  Global v.VALUES
  Global Dim core.f(#MaxCores - 1)
  Global Dim top.TOPROW(#TopVram, #TopRows - 1)
  Global Dim topCount.l(#TopVram)
  Global Dim history.f(#H_Core + #MaxCores - 1, #Points - 1) ; ring, -1 = no value yet
  Global place.l ; the oldest point
  Global NewList drive.DRIVE()
  #PingDefault$ = "www.google.com" ; not a DNS service like 1.1.1.1, some firewalls block those
  Global pingHost$ = #PingDefault$ ; name or address, also with a port for TCP: "my.server.com:27015". Empty = no ping

  Global pause ; the thread writes nothing, for the designer with its invented values
  Declare Start(*changed) ; *changed is called in the thread after every round, 0 = nothing
  Declare Stop()
  Declare KeepValues() ; remembers v while something else is shown, for the designer
  Declare RestoreValues() ; ... and brings it back, empty if nothing was kept
  Declare Lock()
  Declare Unlock()
  Declare AskExternalIp() ; asks api.ipify.org, only when the user wants it
  Declare IsAdmin()
  Declare.s Report() ; which value comes from where
  Declare.f RyzenTemperature(raw.l, name$) ; public only for the test
  Declare.f ChipletTemperature(raw.l) ; public only for the test
  Declare.s ShortName(name$)
  Declare.s HostOf(address$) ; "my.server.com:27015" -> "my.server.com"
  Declare PortOf(address$) ; -> 27015, without a port 443
  Declare.f Reach(address$, *from.String, tryPing = #True) ; milliseconds to this address, or -1
  Declare DriveCount()
  Declare CoreCount()
EndDeclareModule

Module HW
  EnableExplicit
  #Fmt_Double = $200 | $8000 ; without limiting to 100 percent

  Prototype.l NtQuery(class.l, *buffer, size.l, *needed)
  Prototype.l PdhOpen(source.i, user.i, *query)
  Prototype.l PdhAdd(query.i, path.p-unicode, user.i, *counter)
  Prototype.l PdhCollect(query.i)
  Prototype.l PdhArray(counter.i, format.l, *size, *count, *items)
  Prototype.l PdhValue(counter.i, format.l, *type, *value)
  Prototype.l Kmt(*data)
  Prototype.l BestInterface(ip.l, *index)
  Prototype.l IfEntry(*row)
  Prototype.l AddrTable(*table, *size, sort.l)
  Prototype.l Nvml0()
  Prototype.l NvmlHandle(index.l, *device)
  Prototype.l Nvml2(device.i, *value)
  Prototype.l Nvml3(device.i, kind.l, *value)
  Prototype.l NvmlName(device.i, *text, length.l)
  Prototype Changed()

  Structure PDHITEM Align #PB_Structure_AlignC
    *name
    status.l
    value.d
  EndStructure
  Structure PDHNUMBER Align #PB_Structure_AlignC
    status.l
    value.d
  EndStructure
  Structure KMTINFO Align #PB_Structure_AlignC ; D3DKMT_QUERYADAPTERINFO
    adapter.l
    type.l
    *data
    size.l
  EndStructure
  Structure KMTLIST Align #PB_Structure_AlignC ; D3DKMT_ENUMADAPTERS2
    count.l
    *adapters
  EndStructure
  Structure KMTADAPTER ; D3DKMT_ADAPTERINFO
    handle.l
    luidLow.l
    luidHigh.l
    sources.l
    moves.l
  EndStructure
  Structure KMTPERF Align #PB_Structure_AlignC ; D3DKMT_ADAPTER_PERFDATA
    index.l
    memoryClock.q
    memoryClockMax.q
    memoryClockMaxOC.q
    bandwidth.q
    pcie.q
    fan.l
    power.l
    temperature.l ; tenths of a degree
    state.a
  EndStructure
  Structure KMTNODE Align #PB_Structure_AlignC ; D3DKMT_NODE_PERFDATA
    node.l
    index.l
    clock.q
    clockMax.q
    clockMaxOC.q
    voltage.l
    voltageMax.l
    voltageMaxOC.l
    latency.q
    reserved.q
  EndStructure
  Structure BEFORE
    cpu.q
    io.q
    created.q
    round.l
  EndStructure
  Structure PROGRAM
    name$
    cpu.f
    ram.d
    io.d
    gpu.f
    vram.d
  EndStructure
  Structure DISKRATE
    busy.f
    read.d
    write.d
  EndStructure

  Global mutex = CreateMutex(), thread, pingThread, ipThread, stopping, *changedProc, round.l
  Global query, cEngine, cProcessMemory, cAdapterMemory, cClock, cBusy, cRead, cWrite
  Global Query_.NtQuery, POpen.PdhOpen, PAdd.PdhAdd, PCollect.PdhCollect, PArray.PdhArray, PValue.PdhValue
  Global KEnum.Kmt, KQuery.Kmt, BestIf.BestInterface, IfRow.IfEntry, IpTable.AddrTable
  Global kmtAdapter.l, luid$, device, nvTemp.Nvml3, nvClock.Nvml3, nvMemory.Nvml2, nvFan.Nvml2
  Global baseClock.f, family, adapters$, gpuDone, memoryKind$ = "Dedicated", vendor$, pawn = -1, pciMutex, pawnState$
  Global *buffer, bufferSize = 1 << 20
  Global NewMap before.BEFORE(), NewMap program.PROGRAM(), NewMap nameOf.s(), NewMap rate.DISKRATE()
  Global ticksStart.q, ticksTime.d, clockMissing, windowsClock.f, Dim mperfBefore.q(#MaxCores), Dim aperfBefore.q(#MaxCores), Dim timeBefore.d(#MaxCores)
  Global Dim idleBefore.q(#MaxCores), Dim allBefore.q(#MaxCores)

  Procedure Lock() : LockMutex(mutex) : EndProcedure
  Procedure Unlock() : UnlockMutex(mutex) : EndProcedure

  Procedure.s Registry(key$, value$)
    Protected key, size.l = 1024, *data = AllocateMemory(1026), result$
    If RegOpenKeyEx_(#HKEY_LOCAL_MACHINE, key$, 0, #KEY_READ, @key) = 0
      If RegQueryValueEx_(key, value$, 0, 0, *data, @size) = 0
        If size = 4 : result$ = Str(PeekL(*data)) : Else : result$ = PeekS(*data) : EndIf
      EndIf
      RegCloseKey_(key)
    EndIf
    FreeMemory(*data)
    ProcedureReturn result$
  EndProcedure

  Procedure.s ShortName(name$) ; "AMD Ryzen 9 5950X 16-Core Processor" -> "Ryzen 9 5950X"
    Protected i, word$, result$
    name$ = RemoveString(RemoveString(RemoveString(name$, "(R)"), "(TM)"), "(tm)")
    If FindString(name$, " @") : name$ = Left(name$, FindString(name$, " @") - 1) : EndIf
    For i = 1 To CountString(name$, " ") + 1
      word$ = StringField(name$, i, " ")
      If word$ = "" Or word$ = "AMD" Or word$ = "NVIDIA" Or word$ = "Intel" Or word$ = "Processor" Or word$ = "CPU" Or FindString(word$, "-Core") : Continue : EndIf
      result$ + word$ + " "
    Next
    ProcedureReturn Trim(result$)
  EndProcedure

  Procedure IsAdmin()
    Protected token, elevated.l, size.l
    If OpenProcessToken_(GetCurrentProcess_(), #TOKEN_QUERY, @token)
      GetTokenInformation_(token, 20, @elevated, 4, @size) ; 20 = TokenElevation
      CloseHandle_(token)
    EndIf
    ProcedureReturn Bool(elevated)
  EndProcedure

  Procedure CoreCount()
    Protected info.SYSTEM_INFO
    GetSystemInfo_(@info)
    If info\dwNumberOfProcessors > #MaxCores : ProcedureReturn #MaxCores : EndIf
    ProcedureReturn info\dwNumberOfProcessors
  EndProcedure

  Procedure DriveCount()
    Protected i, count, letters = GetLogicalDrives_(), type
    For i = 0 To 25
      If letters & (1 << i)
        type = GetDriveType_(Chr(65 + i) + ":\")
        If type = #DRIVE_FIXED Or type = #DRIVE_REMOVABLE : count + 1 : EndIf
      EndIf
    Next
    ProcedureReturn count
  EndProcedure

  ; --- Processor temperature ---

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

  Procedure OpenPawn() ; the interface is that of PawnIO 2: load a signed module, then call a function of it by name
    Protected file, size, *module, done.l, path$
    If vendor$ <> "AuthenticAMD" Or (family <> 23 And family <> 25 And family <> 26)
      pawnState$ = "only made for AMD Ryzen so far" : ProcedureReturn
    EndIf
    pawn = CreateFile_("\\?\GLOBALROOT\Device\PawnIO", #GENERIC_READ | #GENERIC_WRITE, #FILE_SHARE_READ | #FILE_SHARE_WRITE, 0, #OPEN_EXISTING, #FILE_ATTRIBUTE_NORMAL, 0)
    If pawn = -1
      Select GetLastError_()
        Case #ERROR_ACCESS_DENIED : pawnState$ = "PawnIO is there, but needs administrator rights"
        Case #ERROR_FILE_NOT_FOUND, #ERROR_PATH_NOT_FOUND : pawnState$ = "PawnIO is not installed"
        Default : pawnState$ = "PawnIO does not open, error " + Str(GetLastError_())
      EndSelect
      ProcedureReturn
    EndIf
    path$ = GetPathPart(ProgramFilename()) + "AMDFamily17.bin"
    file = ReadFile(#PB_Any, path$)
    If file
      size = Lof(file)
      If size > 0
        *module = AllocateMemory(size)
        ReadData(file, *module, size)
        If DeviceIoControl_(pawn, $A1B22084, *module, size, 0, 0, @done, 0) : pawnState$ = "PawnIO" ; load
        Else : pawnState$ = "PawnIO refuses AMDFamily17.bin, error " + Str(GetLastError_()) : EndIf
        FreeMemory(*module)
      Else
        pawnState$ = "AMDFamily17.bin is empty"
      EndIf
      CloseFile(file)
    Else
      pawnState$ = "AMDFamily17.bin is missing beside the program"
    EndIf
    If pawnState$ <> "PawnIO" : CloseHandle_(pawn) : pawn = -1 : ProcedureReturn : EndIf
    ; all monitoring programs share this mutex, so that they do not disturb each other at the PCI bus
    pciMutex = CreateMutex_(0, #False, "Global\Access_PCI")
    If pciMutex = 0 : pciMutex = OpenMutex_(#SYNCHRONIZE, #False, "Global\Access_PCI") : EndIf
  EndProcedure

  Procedure.f PawnTemperature()
    Protected Dim in.a(39), out.q, done.l, wait, result.f = -1
    If pawn = -1 Or pciMutex = 0 : ProcedureReturn -1 : EndIf
    PokeS(@in(), "ioctl_read_smn", -1, #PB_Ascii) : PokeQ(@in() + 32, $59800)
    wait = WaitForSingleObject_(pciMutex, 100)
    If wait = 0 Or wait = $80 ; free, or left behind by a program that ended
      If DeviceIoControl_(pawn, $A1B22104, @in(), 40, @out, 8, @done, 0) And done = 8 And out ; execute
        result = RyzenTemperature(out, v\cpuName$)
      EndIf
      ReleaseMutex_(pciMutex)
    EndIf
    If result < 1 Or result > 125 : result = -1 : EndIf
    ProcedureReturn result
  EndProcedure

  Procedure PawnRead(function$, address.q, *out.Quad) ; one value from a function of the module
    Protected Dim in.a(39), done.l
    If pawn = -1 : ProcedureReturn #False : EndIf
    PokeS(@in(), function$, -1, #PB_Ascii) : PokeQ(@in() + 32, address)
    ProcedureReturn Bool(DeviceIoControl_(pawn, $A1B22104, @in(), 40, *out, 8, @done, 0) And done = 8)
  EndProcedure

  Procedure.f ChipletTemperature(raw.l) ; the lower 12 bits count eighths of a degree from -305 degrees, 0 = there is none
    Protected eighths.l = raw & $FFF
    If eighths = 0 : ProcedureReturn -1 : EndIf
    ProcedureReturn eighths * 0.125 - 305
  EndProcedure

  Procedure.s Chiplets() ; only for the sensor check. The addresses are those of Zen 2 and Zen 3, as in LibreHardwareMonitor
    Protected i, out.q, wait, value.f, text$
    If pawn = -1 Or pciMutex = 0 Or (family <> 23 And family <> 25) : ProcedureReturn "" : EndIf
    wait = WaitForSingleObject_(pciMutex, 500)
    If wait <> 0 And wait <> $80 : ProcedureReturn "" : EndIf
    For i = 0 To 7
      out = 0
      If PawnRead("ioctl_read_smn", $59954 + i * 4, @out)
        value = ChipletTemperature(out)
        If value > 0 And value < 125 : text$ + "  Chiplet " + Str(i + 1) + ": " + StrF(value, 1) + " °C   (PawnIO)" + #CRLF$ : EndIf
      EndIf
    Next
    ReleaseMutex_(pciMutex)
    ProcedureReturn text$
  EndProcedure

  CompilerIf #PB_Compiler_Backend = #PB_Backend_Asm
    Procedure.q Ticks() ; the time stamp counter of the processor, it always runs at the base clock
      !rdtsc
      !shl rdx,32
      !or rax,rdx
      ProcedureReturn
    EndProcedure
  CompilerElse
    Procedure.q Ticks() : ProcedureReturn 0 : EndProcedure
  CompilerEndIf

  Procedure.f MeasuredBase() ; MHz since Start(), more exact with every second
    Protected time.d = Net::Now() - ticksTime, count.q = Ticks() - ticksStart
    If time > 500 And count > 0 : ProcedureReturn count / (time * 1000) : EndIf
    ProcedureReturn baseClock
  EndProcedure

  ; The clock as in the Linux kernel (aperfmperf.c): MPERF counts at the base clock, APERF at the real clock, both only while
  ; the core is awake. Their ratio is the clock while it works, APERF per time is the clock with the pauses
  Procedure ReadClocks(*new.VALUES, count)
    Protected i, old, m.q, a.q, now.d, working.f, average.f, sum.f, valid, base.f
    *new\clockPauses = -1 : *new\clockAll = -1
    If pawn = -1 Or clockMissing > 5 : ProcedureReturn : EndIf ; the processor does not tell it
    base = MeasuredBase()
    old = SetThreadAffinityMask_(GetCurrentThread_(), 1)
    For i = 0 To count - 1 ; every core only knows its own counters
      SetThreadAffinityMask_(GetCurrentThread_(), 1 << i)
      If PawnRead("ioctl_read_msr", $C00000E7, @m) And PawnRead("ioctl_read_msr", $C00000E8, @a)
        now = Net::Now()
        If timeBefore(i) > 0 And m > mperfBefore(i) And a > aperfBefore(i)
          working = base * (a - aperfBefore(i)) / (m - mperfBefore(i)) : average = (a - aperfBefore(i)) / ((now - timeBefore(i)) * 1000)
          If working > 100 And working < 9000
            If working > *new\cpuClock : *new\cpuClock = working : *new\cpuClockFrom$ = "PawnIO" : EndIf
            If average > *new\clockPauses : *new\clockPauses = average : EndIf
            sum + average : valid + 1
          EndIf
        EndIf
        mperfBefore(i) = m : aperfBefore(i) = a : timeBefore(i) = now
      EndIf
    Next
    If old : SetThreadAffinityMask_(GetCurrentThread_(), old) : EndIf
    If valid : *new\clockAll = sum / valid : clockMissing = 0 : Else : clockMissing + 1 : EndIf
  EndProcedure
  Procedure.f HwinfoTemperature() ; HWiNFO64 with "Shared Memory Support"
    Protected handle, *map, i, offset.l, size.l, count.l, *row, label$, result.f = -1
    handle = OpenFileMapping_(#FILE_MAP_READ, #False, "Global\HWiNFO_SENS_SM2")
    If handle = 0 : ProcedureReturn -1 : EndIf
    *map = MapViewOfFile_(handle, #FILE_MAP_READ, 0, 0, 0)
    If *map
      If PeekL(*map) = $53695748 ; "HWiS", it says "DEAD" when switched off
        offset = PeekL(*map + 32) : size = PeekL(*map + 36) : count = PeekL(*map + 40)
        If size >= 292 And count > 0 And count < 20000
          For i = 0 To count - 1
            *row = *map + offset + i * size
            If PeekL(*row) = 1 ; a temperature
              label$ = PeekS(*row + 12, 127, #PB_Ascii)
              If Left(label$, 8) = "CPU (Tct" Or label$ = "CPU Package" Or label$ = "CPU Die (average)" : result = PeekD(*row + 284) : Break : EndIf
            EndIf
          Next
        EndIf
      EndIf
      UnmapViewOfFile_(*map)
    EndIf
    CloseHandle_(handle)
    ProcedureReturn result
  EndProcedure

  ; --- Reading performance counters ---

  Procedure Items(counter, *count.Long) ; the caller frees the memory
    Protected size.l, *items
    *count\l = 0
    If counter = 0 : ProcedureReturn 0 : EndIf
    PArray(counter, #Fmt_Double, @size, *count, 0)
    If size <= 0 : *count\l = 0 : ProcedureReturn 0 : EndIf
    size + 8192 : *items = AllocateMemory(size)
    If PArray(counter, #Fmt_Double, @size, *count, *items) : FreeMemory(*items) : *count\l = 0 : ProcedureReturn 0 : EndIf
    ProcedureReturn *items
  EndProcedure

  ; --- Graphics card ---

  Procedure KmtAsk(adapter.l, type.l, *data, size.l)
    Protected info.KMTINFO
    info\adapter = adapter : info\type = type : info\data = *data : info\size = size
    ProcedureReturn Bool(KQuery(@info) = 0)
  EndProcedure

  Procedure OpenGpu()
    Protected library, list.KMTLIST, *a.KMTADAPTER, *names = AllocateMemory(4 * 520 + 2), Dim memory.q(3), best.q = -2, software, kind.l, own.q, i, name$, luidText$
    Protected init.Nvml0, getHandle.NvmlHandle, getName.NvmlName, *items, count.l, NewMap counted()
    *items = Items(cEngine, @count)
    For i = 0 To count - 1
      name$ = LCase(PeekS(PeekI(*items + i * SizeOf(PDHITEM)))) ; pid_1348_luid_0x00000000_0x0000b2b2_phys_0_eng_0_engtype_3d
      counted(StringField(name$, 3, "_") + "_" + StringField(name$, 4, "_") + "_" + StringField(name$, 5, "_")) = #True
    Next
    If *items : FreeMemory(*items) : EndIf
    library = OpenLibrary(#PB_Any, "gdi32.dll")
    If library : KEnum = GetFunction(library, "D3DKMTEnumAdapters2") : KQuery = GetFunction(library, "D3DKMTQueryAdapterInfo") : EndIf
    If KEnum And KQuery And KEnum(@list) = 0 And list\count > 0
      list\adapters = AllocateMemory((list\count + 4) * SizeOf(KMTADAPTER))
      If KEnum(@list) = 0
        For i = 0 To list\count - 1 ; the one with the most memory of its own
          *a = list\adapters + i * SizeOf(KMTADAPTER)
          FillMemory(*names, 2080) : memory(0) = 0
          KmtAsk(*a\handle, 8, *names, 2080) ; KMTQAITYPE_ADAPTERREGISTRYINFO
          KmtAsk(*a\handle, 3, @memory(), 24) ; KMTQAITYPE_GETSEGMENTSIZE
          name$ = PeekS(*names, 260)
          luidText$ = "luid_0x" + RSet(Hex(*a\luidHigh, #PB_Long), 8, "0") + "_0x" + RSet(Hex(*a\luidLow, #PB_Long), 8, "0")
          kind = 0 : KmtAsk(*a\handle, 15, @kind, 4) : software = Bool(kind & 4) ; KMTQAITYPE_ADAPTERTYPE
          If name$ = "" : name$ = "Graphics adapter" : If software : name$ = "Software renderer" : EndIf : EndIf
          own = memory(0)
          If software Or FindString(name$, "Basic Render") : memory(0) = -1 : EndIf ; only if there is nothing better
          adapters$ + "  " + luidText$ + "  " + name$ + ", own memory " + Str(own >> 20) + " MB" + #CRLF$
          If MapSize(counted()) And FindMapElement(counted(), LCase(luidText$)) = 0 : Continue : EndIf ; Windows lists some cards twice, but counts only one of them
          If memory(0) > best
            best = memory(0) : kmtAdapter = *a\handle : luid$ = LCase(luidText$)
            v\gpuName$ = name$ : v\vramTotal = memory(0) : memoryKind$ = "Dedicated"
            If memory(0) < 1 << 30 And memory(2) > 0 : v\vramTotal = memory(2) : memoryKind$ = "Shared" : EndIf ; built-in graphics use the normal memory
          EndIf
        Next
      EndIf
      FreeMemory(list\adapters)
    EndIf
    FreeMemory(*names)
    v\gpuFrom$ = "Windows (D3DKMT)" : gpuDone = #True

    library = OpenLibrary(#PB_Any, "nvml.dll")
    If library And FindString(v\gpuName$, "NVIDIA", 1, #PB_String_NoCase)
      init = GetFunction(library, "nvmlInit_v2") : getHandle = GetFunction(library, "nvmlDeviceGetHandleByIndex_v2")
      nvTemp = GetFunction(library, "nvmlDeviceGetTemperature") : nvClock = GetFunction(library, "nvmlDeviceGetClockInfo") : nvFan = GetFunction(library, "nvmlDeviceGetFanSpeed")
      If init And getHandle And nvTemp And nvClock And init() = 0
        If getHandle(0, @device) = 0 : v\gpuFrom$ = "NVIDIA driver (nvml.dll)" : Else : device = 0 : EndIf
      EndIf
    EndIf
  EndProcedure

  Procedure ReadGpu(*new.VALUES)
    Protected perf.KMTPERF, node.KMTNODE, number.l
    *new\gpuTemp = -1 : *new\gpuClock = -1 : *new\gpuMemoryClock = -1 : *new\gpuFan = -1
    If device
      If nvTemp(device, 0, @number) = 0 : *new\gpuTemp = number : EndIf
      If nvClock(device, 0, @number) = 0 : *new\gpuClock = number : EndIf
      If nvClock(device, 2, @number) = 0 : *new\gpuMemoryClock = number : EndIf
      If nvFan And nvFan(device, @number) = 0 : *new\gpuFan = number : *new\gpuFanUnit$ = " %" : EndIf
    ElseIf kmtAdapter
      If KmtAsk(kmtAdapter, 62, @perf, SizeOf(KMTPERF)) ; KMTQAITYPE_ADAPTERPERFDATA. A 0 means that the driver does not tell it
        If perf\temperature > 0 : *new\gpuTemp = perf\temperature / 10.0 : EndIf
        If perf\memoryClock > 0 : *new\gpuMemoryClock = perf\memoryClock / 1000000.0 : EndIf
        If perf\fan > 0 : *new\gpuFan = perf\fan : *new\gpuFanUnit$ = " rpm" : EndIf
      EndIf
      If KmtAsk(kmtAdapter, 61, @node, SizeOf(KMTNODE)) And node\clock > 0 ; KMTQAITYPE_NODEPERFDATA, node 0 = 3D
        *new\gpuClock = node\clock / 1000000.0
      EndIf
    EndIf
  EndProcedure

  ; --- Performance counters ---

  Procedure Counter(path$)
    Protected result
    If query And PAdd(query, path$, 0, @result) = 0 : ProcedureReturn result : EndIf
  EndProcedure

  Procedure OpenCounters()
    Protected library = OpenLibrary(#PB_Any, "pdh.dll")
    If library = 0 : ProcedureReturn : EndIf
    POpen = GetFunction(library, "PdhOpenQueryW") : PAdd = GetFunction(library, "PdhAddEnglishCounterW") : PCollect = GetFunction(library, "PdhCollectQueryData")
    PArray = GetFunction(library, "PdhGetFormattedCounterArrayW") : PValue = GetFunction(library, "PdhGetFormattedCounterValue")
    If POpen(0, 0, @query) : query = 0 : ProcedureReturn : EndIf
    cEngine = Counter("\GPU Engine(*)\Utilization Percentage")
    PCollect(query) : Delay(100) : PCollect(query) : OpenGpu() ; it needs the names of the engines
    cProcessMemory = Counter("\GPU Process Memory(*)\" + memoryKind$ + " Usage")
    cAdapterMemory = Counter("\GPU Adapter Memory(*)\" + memoryKind$ + " Usage")
    cClock = Counter("\Processor Information(_Total)\% Processor Performance")
    cBusy = Counter("\LogicalDisk(*)\% Idle Time")
    cRead = Counter("\LogicalDisk(*)\Disk Read Bytes/sec")
    cWrite = Counter("\LogicalDisk(*)\Disk Write Bytes/sec")
    PCollect(query)
  EndProcedure

  Procedure ProgramOf(pid$) ; the map element of the program, all processes with the same name share one
    Protected name$ = nameOf(pid$)
    If name$ = "" : ProcedureReturn #False : EndIf
    program(LCase(name$))\name$ = name$
    ProcedureReturn #True
  EndProcedure

  Procedure ReadGpuCounters(*new.VALUES)
    Protected *items, *item.PDHITEM, count.l, i, name$, pid$, at, NewMap engine.f(), NewMap process.f(), key$
    *items = Items(cEngine, @count)
    For i = 0 To count - 1
      *item = *items + i * SizeOf(PDHITEM)
      If *item\status & $FFFFFFFE Or *item\value <= 0 : Continue : EndIf
      name$ = LCase(PeekS(*item\name)) ; pid_1348_luid_0x00000000_0x0000b2b2_phys_0_eng_0_engtype_3d
      If luid$ And FindString(name$, luid$) = 0 : Continue : EndIf
      pid$ = StringField(name$, 2, "_") : at = FindString(name$, "_luid_") : key$ = Mid(name$, at)
      engine(key$) + *item\value
      If *item\value > process(pid$) : process(pid$) = *item\value : EndIf
    Next
    If *items : FreeMemory(*items) : EndIf
    ForEach engine() : If engine() > *new\gpu : *new\gpu = engine() : EndIf : Next ; the busiest part, like the Task Manager
    If *new\gpu > 100 : *new\gpu = 100 : EndIf
    ForEach process() : If ProgramOf(MapKey(process())) : program()\gpu + process() : EndIf : Next

    *items = Items(cProcessMemory, @count)
    For i = 0 To count - 1
      *item = *items + i * SizeOf(PDHITEM)
      name$ = LCase(PeekS(*item\name))
      If luid$ And FindString(name$, luid$) = 0 : Continue : EndIf
      If ProgramOf(StringField(name$, 2, "_")) : program()\vram + *item\value : EndIf
    Next
    If *items : FreeMemory(*items) : EndIf

    *items = Items(cAdapterMemory, @count)
    For i = 0 To count - 1
      *item = *items + i * SizeOf(PDHITEM)
      If luid$ = "" Or FindString(LCase(PeekS(*item\name)), luid$) : *new\vramUsed + *item\value : EndIf
    Next
    If *items : FreeMemory(*items) : EndIf
  EndProcedure

  Procedure ReadDiskCounters()
    Protected *items, *item.PDHITEM, count.l, i, pass, counter
    ClearMap(rate())
    For pass = 0 To 2
      counter = cBusy : If pass = 1 : counter = cRead : ElseIf pass = 2 : counter = cWrite : EndIf
      *items = Items(counter, @count)
      For i = 0 To count - 1
        *item = *items + i * SizeOf(PDHITEM)
        If *item\status & $FFFFFFFE : Continue : EndIf
        FindMapElement(rate(), PeekS(*item\name)) : If MapSize(rate()) = 0 Or FindMapElement(rate(), PeekS(*item\name)) = 0 : AddMapElement(rate(), PeekS(*item\name)) : EndIf
        Select pass
          Case 0 : rate()\busy = 100 - *item\value : If rate()\busy < 0 : rate()\busy = 0 : ElseIf rate()\busy > 100 : rate()\busy = 100 : EndIf
          Case 1 : rate()\read = *item\value
          Case 2 : rate()\write = *item\value
        EndSelect
      Next
      If *items : FreeMemory(*items) : EndIf
    Next
  EndProcedure

  Procedure ReadDrives(List target.DRIVE())
    Protected i, letters = GetLogicalDrives_(), type, root$, free.q, total.q, all.q, *label = AllocateMemory(1024)
    For i = 0 To 25
      If letters & (1 << i) = 0 : Continue : EndIf
      root$ = Chr(65 + i) + ":\" : type = GetDriveType_(root$)
      If type <> #DRIVE_FIXED And type <> #DRIVE_REMOVABLE : Continue : EndIf ; a network drive may block for a long time
      If GetDiskFreeSpaceEx_(root$, @free, @total, @all) = 0 : Continue : EndIf
      AddElement(target())
      target()\letter$ = Chr(65 + i) + ":" : target()\total = total : target()\free = all
      FillMemory(*label, 1024)
      If GetVolumeInformation_(root$, *label, 260, 0, 0, 0, 0, 0) : target()\label$ = PeekS(*label) : EndIf
    Next
    FreeMemory(*label)
  EndProcedure

  ; --- Processes, processor, memory ---

  Procedure ReadCores(Array load.f(1), count)
    Protected Dim raw.q(6 * #MaxCores), needed.l, i, idle.q, all.q, idleSum.q, allSum.q
    If Query_(8, @raw(), 48 * count, @needed) : ProcedureReturn : EndIf ; SystemProcessorPerformanceInformation
    For i = 0 To count - 1
      idle = raw(i * 6) : all = raw(i * 6 + 1) + raw(i * 6 + 2) ; the kernel time contains the idle time
      load(i) = 0
      If all > allBefore(i) : load(i) = 100 - 100.0 * (idle - idleBefore(i)) / (all - allBefore(i)) : EndIf
      If load(i) < 0 : load(i) = 0 : ElseIf load(i) > 100 : load(i) = 100 : EndIf
      idleBefore(i) = idle : allBefore(i) = all
    Next
  EndProcedure

  Procedure ReadProcesses(seconds.d, count)
    Protected needed.l, status.l, *p, pid$, name$, cpu.q, io.q, created.q, length
    ClearMap(program()) : ClearMap(nameOf())
    Repeat
      status = Query_(5, *buffer, bufferSize, @needed) ; SystemProcessInformation
      If status <> $C0000004 : Break : EndIf
      FreeMemory(*buffer) : bufferSize = needed + 262144 : *buffer = AllocateMemory(bufferSize)
    ForEver
    If status : ProcedureReturn : EndIf
    round + 1 : *p = *buffer
    Repeat
      If PeekQ(*p + 80) ; process 0 is the idle time
        pid$ = Str(PeekQ(*p + 80)) : length = PeekU(*p + 56) / 2
        name$ = "System" : If length : name$ = PeekS(PeekI(*p + 64), length) : EndIf
        If LCase(Right(name$, 4)) = ".exe" : name$ = Left(name$, Len(name$) - 4) : EndIf
        nameOf(pid$) = name$
        If ProgramOf(pid$)
          program()\ram + PeekQ(*p + 8) ; the private working set, as in the Task Manager
          cpu = PeekQ(*p + 40) + PeekQ(*p + 48) : io = PeekQ(*p + 232) + PeekQ(*p + 240) : created = PeekQ(*p + 32)
          If FindMapElement(before(), pid$) And before()\created = created And seconds > 0
            program()\cpu + (cpu - before()\cpu) / (seconds * 100000.0 * count)
            program()\io + (io - before()\io) / seconds
          EndIf
          before(pid$)\cpu = cpu : before()\io = io : before()\created = created : before()\round = round
        EndIf
      EndIf
      If PeekL(*p) = 0 : Break : EndIf
      *p + PeekL(*p)
    ForEver
    ForEach before() : If before()\round <> round : DeleteMapElement(before()) : EndIf : Next
  EndProcedure

  Procedure Fill(kind, List rows.TOPROW()) ; the largest ones, called with the lock
    Protected n
    ForEach rows()
      If n = #TopRows : Break : EndIf
      top(kind, n) = rows() : n + 1
    Next
    topCount(kind) = n
  EndProcedure

  Procedure Ranking(kind, List rows.TOPROW())
    Protected total.d, size.d, percent.f
    ClearList(rows())
    ForEach program() : total + program()\io : Next
    ForEach program()
      size = 0 : percent = 0
      Select kind
        Case #TopCpu : size = program()\ram : percent = program()\cpu
        Case #TopGpu : size = program()\vram : percent = program()\gpu
        Case #TopIo : size = program()\io : If total > 0 : percent = 100 * size / total : EndIf
        Case #TopRam : size = program()\ram
        Case #TopVram : size = program()\vram
      EndSelect
      If (kind <= #TopGpu And percent < 0.005) Or (kind > #TopGpu And size <= 0) : Continue : EndIf
      AddElement(rows()) : rows()\name$ = program()\name$ : rows()\size = size : rows()\percent = percent
    Next
    If kind <= #TopGpu : SortStructuredList(rows(), #PB_Sort_Descending, OffsetOf(TOPROW\percent), #PB_Float)
    Else : SortStructuredList(rows(), #PB_Sort_Descending, OffsetOf(TOPROW\size), #PB_Double) : EndIf
  EndProcedure

  Procedure ReadPageFile(*new.VALUES)
    Protected Dim raw.a(4095), needed.l, *p = @raw()
    If Query_(18, *p, 4096, @needed) Or needed = 0 : ProcedureReturn : EndIf ; SystemPageFileInformation, counted in pages
    Repeat
      *new\pageTotal + PeekL(*p + 4) * 4096 : *new\pageUsed + PeekL(*p + 8) * 4096
      If PeekL(*p) = 0 : Break : EndIf
      *p + PeekL(*p)
    ForEver
  EndProcedure

  ; --- Network ---

  Procedure ReadNetwork(*new.VALUES, *down.Quad, *up.Quad)
    Protected index.l, *row = AllocateMemory(1400), *table, size.l, i
    If BestIf And IfRow And BestIf($08080808, @index) = 0 ; the way to the Internet. This only asks the routing table
      PokeL(*row + 8, index)
      If IfRow(*row) = 0 ; MIB_IF_ROW2
        *new\netName$ = PeekS(*row + 542, 256)
        *new\netKind$ = PeekS(*row + 28, 256)
        *down\q = PeekQ(*row + 1208) : *up\q = PeekQ(*row + 1280)
      EndIf
      IpTable(0, @size, 0)
      If size
        size + 1024 : *table = AllocateMemory(size)
        If IpTable(*table, @size, 0) = 0
          For i = 0 To PeekL(*table) - 1
            If PeekL(*table + 4 + i * 24 + 4) = index : *new\netIp$ = Net::Text(PeekL(*table + 4 + i * 24)) : Break : EndIf
          Next
        EndIf
        FreeMemory(*table)
      EndIf
    EndIf
    FreeMemory(*row)
  EndProcedure

  Procedure.s HostOf(address$) : ProcedureReturn Trim(StringField(address$, 1, ":")) : EndProcedure

  Procedure PortOf(address$)
    Protected port = Val(StringField(address$, 2, ":"))
    If port < 1 Or port > 65535 : port = 443 : EndIf
    ProcedureReturn port
  EndProcedure

  Procedure.f Reach(address$, *from.String, tryPing = #True)
    Protected ip.l = Net::Resolve(HostOf(address$)), result.f = -1 ; finding the address does not count
    *from\s = ""
    If ip = 0 : ProcedureReturn -1 : EndIf
    If tryPing : result = Net::Ping(ip, 2000) : EndIf
    If result < 0 ; opening a TCP connection also takes one way there and back. No data is sent, it is closed at once
      result = Net::Knock(ip, PortOf(address$), 2000)
      If result >= 0 : *from\s = "TCP" : EndIf
    EndIf
    ProcedureReturn result
  EndProcedure

  Procedure PingLoop(unused)
    Protected result.f, i, address$, before$, own$, from.String, blocked, NewList adapter.Net::ADAPTER()
    Repeat
      Lock() : address$ = pingHost$ : own$ = v\netIp$ : Unlock()
      If address$ <> before$ : blocked = 0 : before$ = address$ : EndIf
      result = -1 : from\s = ""
      If address$
        result = Reach(address$, @from, Bool(blocked % 60 < 2)) ; after two pings without answer only one try in five minutes
        If from\s = "TCP" : blocked + 1 : If blocked = 60 : blocked = 1 : EndIf : EndIf
        If result < 0
          Net::Adapters(adapter())
          ForEach adapter()
            If Net::Text(adapter()\ip) = own$ And adapter()\gateway : result = Net::Ping(adapter()\gateway, 2000) : If result >= 0 : from\s = "router" : EndIf : Break : EndIf
          Next
        EndIf
      EndIf
      Lock()
      If address$ = pingHost$ : v\ping = result : v\pingFrom$ = from\s : EndIf ; not if it was changed meanwhile
      Unlock()
      For i = 1 To 50
        If stopping : ProcedureReturn : EndIf
        Delay(100)
        Lock() : own$ = pingHost$ : Unlock() : If own$ <> address$ : Break : EndIf
      Next
    ForEver
  EndProcedure
  Procedure IpLoop(unused)
    Protected *answer = ReceiveHTTPMemory("https://api.ipify.org", 0, "DeskMeter"), text$ = "no answer", got$
    If *answer
      got$ = Trim(PeekS(*answer, MemorySize(*answer), #PB_UTF8 | #PB_ByteLength))
      If Len(got$) < 46 And CountString(got$, ".") = 3 : text$ = got$ : EndIf
      FreeMemory(*answer)
    EndIf
    Lock() : v\externalIp$ = text$ : Unlock()
  EndProcedure

  Procedure AskExternalIp()
    If ipThread And IsThread(ipThread) : ProcedureReturn : EndIf
    Lock() : v\externalIp$ = "asking …" : Unlock()
    ipThread = CreateThread(@IpLoop(), 0)
  EndProcedure

  ; --- The thread ---

  Procedure Remember(kind, value.f) : history(kind, place) = value : EndProcedure

  Procedure Loop(unused)
    Protected changed.Changed = *changedProc, new.VALUES, status.MEMORYSTATUSEX, number.PDHNUMBER, type.l
    Protected last.d, now.d, seconds.d, i, sum.f, count = v\cores, down.q, up.q, downBefore.q, upBefore.q, netBefore$, addDown.q, addUp.q, io.d, reads.d, writes.d, start.d
    Protected Dim load.f(#MaxCores - 1)
    Protected NewList disks.DRIVE(), NewList r0.TOPROW(), NewList r1.TOPROW(), NewList r2.TOPROW(), NewList r3.TOPROW(), NewList r4.TOPROW()
    ReadCores(load(), count) : ReadProcesses(0, count) : last = Net::Now()
    ReadNetwork(@new, @downBefore, @upBefore) : netBefore$ = new\netName$
    ReadDrives(disks())
    For i = 1 To 10 : If stopping : ProcedureReturn : EndIf : Delay(100) : Next
    Repeat
      While pause And stopping = 0 : Delay(100) : Wend
      start = Net::Now()
      ClearStructure(@new, VALUES) : InitializeStructure(@new, VALUES)
      now = Net::Now() : seconds = (now - last) / 1000 : last = now
      ReadCores(load(), count)
      sum = 0 : For i = 0 To count - 1 : sum + load(i) : Next : new\cpu = sum / count
      ReadProcesses(seconds, count)
      status\dwLength = SizeOf(MEMORYSTATUSEX) : GlobalMemoryStatusEx_(@status)
      new\ramTotal = status\ullTotalPhys : new\ramUsed = status\ullTotalPhys - status\ullAvailPhys
      ReadPageFile(@new)
      If query
        PCollect(query)
        ReadGpuCounters(@new) : ReadDiskCounters()
        If cClock And PValue(cClock, #Fmt_Double, @type, @number) = 0 : windowsClock = baseClock * number\value / 100 : EndIf
      EndIf
      ReadClocks(@new, count)
      If new\cpuClock <= 0 : new\cpuClock = windowsClock : new\cpuClockFrom$ = "Windows" : EndIf
      ReadGpu(@new)
      new\cpuTemp = PawnTemperature() : new\cpuTempFrom$ = "PawnIO"
      If new\cpuTemp < 0 : new\cpuTemp = HwinfoTemperature() : new\cpuTempFrom$ = "HWiNFO" : EndIf
      If new\cpuTemp < 0 : new\cpuTempFrom$ = pawnState$ : EndIf
      If round % 10 = 0 Or ListSize(disks()) = 0 : ClearList(disks()) : ReadDrives(disks()) : EndIf
      down = 0 : up = 0 : ReadNetwork(@new, @down, @up)
      addDown = 0 : addUp = 0
      If new\netName$ <> "" And new\netName$ = netBefore$ And down >= downBefore And up >= upBefore : addDown = down - downBefore : addUp = up - upBefore : EndIf
      downBefore = down : upBefore = up : netBefore$ = new\netName$
      Ranking(#TopCpu, r0()) : Ranking(#TopGpu, r1()) : Ranking(#TopIo, r2()) : Ranking(#TopRam, r3()) : Ranking(#TopVram, r4())
      io = 0 : ForEach program() : io + program()\io : Next
      reads = 0 : writes = 0
      ForEach disks()
        disks()\busy = 0 : disks()\read = 0 : disks()\write = 0
        If FindMapElement(rate(), disks()\letter$) : disks()\busy = rate()\busy : disks()\read = rate()\read : disks()\write = rate()\write : EndIf
        reads + disks()\read : writes + disks()\write
      Next

      If pause : Continue : EndIf ; switched off during this round
      Lock()
      v\cpu = new\cpu : v\cpuClock = new\cpuClock : v\cpuClockFrom$ = new\cpuClockFrom$ : v\clockPauses = new\clockPauses : v\clockAll = new\clockAll : v\cpuTemp = new\cpuTemp : v\cpuTempFrom$ = new\cpuTempFrom$
      v\ramTotal = new\ramTotal : v\ramUsed = new\ramUsed : v\pageTotal = new\pageTotal : v\pageUsed = new\pageUsed
      v\gpu = new\gpu : v\gpuClock = new\gpuClock : v\gpuMemoryClock = new\gpuMemoryClock : v\gpuTemp = new\gpuTemp : v\gpuFan = new\gpuFan : v\gpuFanUnit$ = new\gpuFanUnit$ : v\vramUsed = new\vramUsed
      v\netName$ = new\netName$ : v\netKind$ = new\netKind$ : v\netIp$ = new\netIp$
      v\netDown = addDown / seconds : v\netUp = addUp / seconds
      If v\netDown > v\netPeak : v\netPeak = v\netDown : EndIf
      v\netSessionDown + addDown : v\netSessionUp + addUp : v\netTotalDown + addDown : v\netTotalUp + addUp
      CopyList(disks(), drive())
      For i = 0 To count - 1 : core(i) = load(i) : Remember(#H_Core + i, load(i)) : Next
      Fill(#TopCpu, r0()) : Fill(#TopGpu, r1()) : Fill(#TopIo, r2()) : Fill(#TopRam, r3()) : Fill(#TopVram, r4())
      Remember(#H_Cpu, v\cpu) : Remember(#H_Gpu, v\gpu) : Remember(#H_Io, io) : Remember(#H_Down, v\netDown) : Remember(#H_Up, v\netUp)
      Remember(#H_Read, reads) : Remember(#H_Write, writes)
      If v\ramTotal : Remember(#H_Ram, 100.0 * v\ramUsed / v\ramTotal) : EndIf
      If v\vramTotal : Remember(#H_Vram, 100.0 * v\vramUsed / v\vramTotal) : EndIf
      place = (place + 1) % #Points
      v\ready = #True
      Unlock()
      If changed : changed() : EndIf
      Repeat : Delay(50) : Until stopping Or Net::Now() - start >= 1000
    Until stopping
  EndProcedure

  Procedure Start(*changed)
    Protected library, i, k, key$ = "HARDWARE\DESCRIPTION\System\CentralProcessor\0"
    SetErrorMode_(1) ; no message box because of an empty card reader
    Net::Start()
    For i = 0 To ArraySize(history(), 1) : For k = 0 To #Points - 1 : history(i, k) = -1 : Next : Next
    *buffer = AllocateMemory(bufferSize) : *changedProc = *changed
    library = OpenLibrary(#PB_Any, "ntdll.dll") : Query_ = GetFunction(library, "NtQuerySystemInformation")
    library = OpenLibrary(#PB_Any, "iphlpapi.dll")
    BestIf = GetFunction(library, "GetBestInterface") : IfRow = GetFunction(library, "GetIfEntry2") : IpTable = GetFunction(library, "GetIpAddrTable")
    v\cores = CoreCount() : v\cpuName$ = Trim(Registry(key$, "ProcessorNameString")) : v\ping = -1 : v\cpuTemp = -1 : v\gpuTemp = -1
    ticksStart = Ticks() : ticksTime = Net::Now()
    baseClock = Val(Registry(key$, "~MHz")) : windowsClock = baseClock : vendor$ = Registry(key$, "VendorIdentifier")
    family = Val(StringField(Registry(key$, "Identifier"), 3, " "))
    OpenCounters() : If gpuDone = 0 : OpenGpu() : EndIf : OpenPawn()
    thread = CreateThread(@Loop(), 0) : pingThread = CreateThread(@PingLoop(), 0)
  EndProcedure

  Global kept.VALUES
  Procedure KeepValues() : CopyStructure(@v, @kept, VALUES) : EndProcedure
  Procedure RestoreValues() : CopyStructure(@kept, @v, VALUES) : EndProcedure

  Procedure Stop()
    stopping = #True
    If thread : WaitThread(thread, 5000) : EndIf
    If pingThread : WaitThread(pingThread, 3000) : EndIf
    If pawn <> -1 : CloseHandle_(pawn) : pawn = -1 : EndIf
    If pciMutex : CloseHandle_(pciMutex) : EndIf
  EndProcedure

  Procedure.s Known(value.f, unit$, from$)
    If value < 0 : ProcedureReturn "not available" : EndIf
    ProcedureReturn StrF(value, 0) + unit$ + "   (" + from$ + ")"
  EndProcedure

  Procedure.s Report()
    Protected text$, gpu$, chiplets$ = Chiplets(), clocks$
    Lock()
    text$ = "Processor: " + v\cpuName$ + ", " + Str(v\cores) + " threads" + #CRLF$
    text$ + "  Load: " + Known(v\cpu, " %", "Windows") + #CRLF$ + "  Clock: " + Known(v\cpuClock, " MHz", v\cpuClockFrom$) + #CRLF$
    clocks$ = "  Clock with pauses, fastest core: " + Known(v\clockPauses, " MHz", "PawnIO") + #CRLF$ + "  Clock with pauses, all cores: " + Known(v\clockAll, " MHz", "PawnIO") + #CRLF$
    clocks$ + "  Clock as Windows tells it: " + StrF(windowsClock, 0) + " MHz, base clock: registry " + StrF(baseClock, 0) + ", measured " + StrF(MeasuredBase(), 0) + " MHz" + #CRLF$
    If v\cpuTemp >= 0 : text$ + "  Temperature: " + Known(v\cpuTemp, " °C", v\cpuTempFrom$) + #CRLF$
    Else : text$ + "  Temperature: not available" + #CRLF$ : EndIf
    text$ + chiplets$ + clocks$ + "  PawnIO: "
    If pawn = -1 : text$ + ReplaceString(pawnState$, "PawnIO is ", "")
    ElseIf v\cpuTempFrom$ = "PawnIO" And v\cpuTemp >= 0 : text$ + "works"
    ElseIf pciMutex = 0 : text$ + "AMDFamily17.bin is loaded, but the PCI bus cannot be shared with other programs"
    Else : text$ + "AMDFamily17.bin is loaded, but the sensor gives no value (normal in a virtual machine)" : EndIf
    text$ + #CRLF$
    text$ + "  HWiNFO: " : If HwinfoTemperature() >= 0 : text$ + "running, temperature found" : Else : text$ + "not running, or without Shared Memory Support" : EndIf
    text$ + #CRLF$ + "  Administrator rights: " : If IsAdmin() : text$ + "yes" : Else : text$ + "no" : EndIf
    gpu$ = v\gpuName$ : If gpu$ = "" : gpu$ = "not found" : EndIf
    text$ + #CRLF$ + #CRLF$ + "Graphics: " + gpu$ + #CRLF$ + "  Load: " + Known(v\gpu, " %", "Windows") + #CRLF$
    text$ + "  Memory: " + StrD(v\vramUsed / 1048576.0, 0) + " of " + StrD(v\vramTotal / 1048576.0, 0) + " MB   (Windows)" + #CRLF$
    text$ + "  Clock: " + Known(v\gpuClock, " MHz", v\gpuFrom$) + #CRLF$ + "  Memory clock: " + Known(v\gpuMemoryClock, " MHz", v\gpuFrom$) + #CRLF$
    text$ + "  Temperature: " + Known(v\gpuTemp, " °C", v\gpuFrom$) + #CRLF$ + "  Fan: " + Known(v\gpuFan, v\gpuFanUnit$, v\gpuFrom$) + #CRLF$
    text$ + #CRLF$ + "Ping: "
    If pingHost$ = "" : text$ + "switched off"
    ElseIf v\ping < 0 : text$ + "neither " + pingHost$ + " nor the router answers"
    ElseIf v\pingFrom$ = "router" : text$ + pingHost$ + " does not answer, router " + StrF(v\ping, 1) + " ms"
    ElseIf v\pingFrom$ = "TCP" : text$ + HostOf(pingHost$) + " " + StrF(v\ping, 1) + " ms by TCP on port " + Str(PortOf(pingHost$)) + ", it does not answer a ping"
    Else : text$ + HostOf(pingHost$) + " " + StrF(v\ping, 1) + " ms" : EndIf
    text$ + #CRLF$ + #CRLF$ + "Graphics adapters (" + luid$ + " is used):" + #CRLF$ + adapters$
    Unlock()
    ProcedureReturn text$
  EndProcedure
EndModule
