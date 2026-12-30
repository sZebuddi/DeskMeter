; DeskMeterSensor.pb - the temperature reader of DeskMeter. Author: ZebnClaude
;
;   /install   copies itself into Program Files and makes a task that starts it when somebody signs in   (administrator)
;   /remove    takes both away again                                                                      (administrator)
;   /run       reads the processor once a second while a program looks at its values                      (started by the task)
;
; It only gives numbers away. It opens no window and no port, and it takes no commands: there is nothing in it that another program
; could use. It reads through PawnIO, a signed driver, and never writes to the hardware.
EnableExplicit
XIncludeFile "Sensor.pbi"

#Task$ = "DeskMeter Sensor"
#Single$ = "Global\DeskMeter_Sensor_Single"
#Exe$ = "DeskMeterSensor.exe"
Enumeration ; exit codes, DeskMeter explains them
  #Ok
  #NeedAdmin
  #NoFolder
  #NoCopy
  #NoTask
  #NoStart
  #Running
  #NoMemory
EndEnumeration

Structure SECURITY Align #PB_Structure_AlignC : nLength.l : *descriptor : inherit.l : EndStructure
Structure OBJECTINFO : attributes.l : access.l : handles.l : pointers.l : rest.l[10] : EndStructure
Prototype ToDescriptor(text$, revision.l, *descriptor, *size)
Prototype AskObject(handle, class.l, *data, size.l, *needed)

Global pawn = -1, pciMutex, cpuName$, vendor$, family, baseClock.f, cores, ticksStart.q, ticksTime.d, frequency.q
Global Dim mperfBefore.q(63), Dim aperfBefore.q(63), Dim timeBefore.d(63), clockMissing

Procedure.d Now() : Protected count.q : QueryPerformanceCounter_(@count) : ProcedureReturn count * 1000.0 / frequency : EndProcedure

Procedure.s Registry(value$)
  Protected key, size.l = 1024, *data = AllocateMemory(1026), result$
  If RegOpenKeyEx_(#HKEY_LOCAL_MACHINE, "HARDWARE\DESCRIPTION\System\CentralProcessor\0", 0, #KEY_READ, @key) = 0
    If RegQueryValueEx_(key, value$, 0, 0, *data, @size) = 0
      If size = 4 : result$ = Str(PeekL(*data)) : Else : result$ = PeekS(*data) : EndIf
    EndIf
    RegCloseKey_(key)
  EndIf
  FreeMemory(*data)
  ProcedureReturn result$
EndProcedure

Procedure IsAdmin()
  Protected token, elevated.l, size.l
  If OpenProcessToken_(GetCurrentProcess_(), #TOKEN_QUERY, @token)
    GetTokenInformation_(token, 20, @elevated, 4, @size) : CloseHandle_(token) ; 20 = TokenElevation
  EndIf
  ProcedureReturn Bool(elevated)
EndProcedure

Procedure Security(*security.SECURITY, text$) ; who may do what, in the language of Windows (SDDL)
  Protected library = OpenLibrary(#PB_Any, "advapi32.dll"), convert.ToDescriptor
  If library : convert = GetFunction(library, "ConvertStringSecurityDescriptorToSecurityDescriptorW") : EndIf
  *security\nLength = SizeOf(SECURITY) : *security\inherit = #False
  If convert = 0 : ProcedureReturn #False : EndIf
  ProcedureReturn convert(text$, 1, @*security\descriptor, 0)
EndProcedure

; --- PawnIO ---

Procedure OpenPawn() ; the interface is that of PawnIO 2: load a signed module, then call a function of it by name
  Protected file, size, *module, done.l, state = SENSE::#NoModule, security.SECURITY
  If vendor$ <> "AuthenticAMD" Or (family <> 23 And family <> 25 And family <> 26) : ProcedureReturn SENSE::#NotRyzen : EndIf
  pawn = CreateFile_("\\?\GLOBALROOT\Device\PawnIO", #GENERIC_READ | #GENERIC_WRITE, #FILE_SHARE_READ | #FILE_SHARE_WRITE, 0, #OPEN_EXISTING, #FILE_ATTRIBUTE_NORMAL, 0)
  If pawn = -1
    If GetLastError_() = #ERROR_ACCESS_DENIED : ProcedureReturn SENSE::#NoAccess : EndIf
    ProcedureReturn SENSE::#NoPawnIO
  EndIf
  file = ReadFile(#PB_Any, GetPathPart(ProgramFilename()) + "AMDFamily17.bin")
  If file
    size = Lof(file)
    If size > 0
      *module = AllocateMemory(size) : ReadData(file, *module, size)
      If DeviceIoControl_(pawn, $A1B22084, *module, size, 0, 0, @done, 0) : state = SENSE::#NoValue : Else : state = SENSE::#Refused : EndIf ; load
      FreeMemory(*module)
    EndIf
    CloseFile(file)
  EndIf
  If state <> SENSE::#NoValue : CloseHandle_(pawn) : pawn = -1 : ProcedureReturn state : EndIf
  If pciMutex = 0
    ; all monitoring programs share this mutex, so that they do not disturb each other at the PCI bus. The reader runs as Windows itself,
    ; so it has to let administrators in, otherwise it would lock the other programs out
    Security(@security, "D:(A;;GA;;;SY)(A;;GA;;;BA)")
    pciMutex = CreateMutex_(@security, #False, "Global\Access_PCI")
    If pciMutex = 0 : pciMutex = OpenMutex_(#SYNCHRONIZE, #False, "Global\Access_PCI") : EndIf
  EndIf
  ProcedureReturn state
EndProcedure

Procedure PawnRead(function$, address.q, *out.Quad) ; one value from a function of the module
  Protected Dim in.a(39), done.l
  PokeS(@in(), function$, -1, #PB_Ascii) : PokeQ(@in() + 32, address)
  ProcedureReturn Bool(DeviceIoControl_(pawn, $A1B22104, @in(), 40, *out, 8, @done, 0) And done = 8) ; execute
EndProcedure

Procedure ReadTemperatures(*new.SENSE::SHARED)
  Protected i, out.q, wait, value.f
  *new\temp = -1 : For i = 0 To 7 : *new\chiplet[i] = -1 : Next
  If pawn = -1 Or pciMutex = 0 : ProcedureReturn : EndIf
  wait = WaitForSingleObject_(pciMutex, 100)
  If wait <> 0 And wait <> $80 : ProcedureReturn : EndIf ; $80 = left behind by a program that ended
  If PawnRead("ioctl_read_smn", $59800, @out) And out
    value = SENSE::RyzenTemperature(out, cpuName$) : If value >= 1 And value <= 125 : *new\temp = value : EndIf
  EndIf
  If family = 23 Or family = 25 ; the addresses are those of Zen 2 and Zen 3, as in LibreHardwareMonitor
    For i = 0 To 7
      out = 0
      If PawnRead("ioctl_read_smn", $59954 + i * 4, @out)
        value = SENSE::ChipletTemperature(out) : If value > 0 And value < 125 : *new\chiplet[i] = value : EndIf
      EndIf
    Next
  EndIf
  ReleaseMutex_(pciMutex)
EndProcedure

; --- Clock ---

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

Procedure.f MeasuredBase() ; MHz since the start, more exact with every second
  Protected time.d = Now() - ticksTime, count.q = Ticks() - ticksStart
  If time > 500 And count > 0 : ProcedureReturn count / (time * 1000) : EndIf
  ProcedureReturn baseClock
EndProcedure

; The clock as in the Linux kernel (aperfmperf.c): MPERF counts at the base clock, APERF at the real clock, both only while
; the core is awake. Their ratio is the clock while it works, APERF per time is the clock with the pauses
Procedure ReadClocks(*new.SENSE::SHARED)
  Protected i, old, m.q, a.q, now.d, working.f, average.f, sum.f, valid, base.f
  *new\clock = -1 : *new\clockPauses = -1 : *new\clockAll = -1
  If pawn = -1 Or clockMissing > 5 : ProcedureReturn : EndIf ; the processor does not tell it
  base = MeasuredBase()
  old = SetThreadAffinityMask_(GetCurrentThread_(), 1)
  For i = 0 To cores - 1 ; every core only knows its own counters
    SetThreadAffinityMask_(GetCurrentThread_(), 1 << i)
    If PawnRead("ioctl_read_msr", $C00000E7, @m) And PawnRead("ioctl_read_msr", $C00000E8, @a)
      now = Now()
      If timeBefore(i) > 0 And m > mperfBefore(i) And a > aperfBefore(i)
        working = base * (a - aperfBefore(i)) / (m - mperfBefore(i)) : average = (a - aperfBefore(i)) / ((now - timeBefore(i)) * 1000)
        If working > 100 And working < 9000
          If working > *new\clock : *new\clock = working : EndIf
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

; --- Work ---

Procedure Run()
  Protected single, memory, *shared.SENSE::SHARED, security.SECURITY, new.SENSE::SHARED, info.SYSTEM_INFO, object.OBJECTINFO, state, tried.q, i, library, ask.AskObject, watched
  single = CreateMutex_(0, #True, #Single$)
  If single = 0 Or GetLastError_() = #ERROR_ALREADY_EXISTS : ProcedureReturn #Running : EndIf
  ; Windows and administrators may do everything, whoever is signed in may read
  If Security(@security, "D:(A;;GA;;;SY)(A;;GA;;;BA)(A;;GR;;;IU)") = 0 : ProcedureReturn #NoMemory : EndIf
  memory = CreateFileMapping_(#INVALID_HANDLE_VALUE, @security, #PAGE_READWRITE, 0, SizeOf(SENSE::SHARED), SENSE::mapName$)
  If memory : *shared = MapViewOfFile_(memory, #FILE_MAP_WRITE, 0, 0, SizeOf(SENSE::SHARED)) : EndIf
  If *shared = 0 : ProcedureReturn #NoMemory : EndIf
  library = OpenLibrary(#PB_Any, "ntdll.dll") : If library : ask = GetFunction(library, "NtQueryObject") : EndIf
  GetSystemInfo_(@info) : cores = info\dwNumberOfProcessors : If cores > 64 : cores = 64 : EndIf
  cpuName$ = Trim(Registry("ProcessorNameString")) : vendor$ = Registry("VendorIdentifier") : baseClock = Val(Registry("~MHz"))
  family = Val(StringField(Registry("Identifier"), 3, " "))
  ticksStart = Ticks() : ticksTime = Now()
  new\magic = SENSE::#Magic : new\size = SizeOf(SENSE::SHARED)
  Repeat
    ; how many programs have the memory open tells whether anybody looks. This way nobody has to tell the reader anything
    watched = #True
    If ask And ask(memory, 0, @object, SizeOf(OBJECTINFO), 0) = 0 : watched = Bool(object\handles > 1) : EndIf
    new\temp = -1 : new\clock = -1 : new\clockPauses = -1 : new\clockAll = -1 : For i = 0 To 7 : new\chiplet[i] = -1 : Next
    new\state = state
    If watched
      If pawn = -1 And (tried = 0 Or SENSE::Uptime() - tried > 60000) : state = OpenPawn() : tried = SENSE::Uptime() : EndIf ; PawnIO may come later
      new\state = state
      If pawn <> -1
        ReadTemperatures(@new) : ReadClocks(@new)
        If new\temp >= 0 : new\state = SENSE::#Works : EndIf
      EndIf
    Else
      For i = 0 To 63 : timeBefore(i) = 0 : Next
    EndIf
    new\counter = *shared\counter | 1 : new\time = SENSE::Uptime()
    *shared\counter = new\counter
    CopyMemory(@new, *shared, SizeOf(SENSE::SHARED))
    *shared\counter = new\counter + 1
    Delay(1000)
  ForEver
EndProcedure

; --- Set up and remove ---

Procedure Schedule(parameter$) ; the exit code of schtasks.exe
  Protected Dim path.c(#MAX_PATH), path$, program, code
  GetSystemDirectory_(@path(), #MAX_PATH) : path$ = PeekS(@path())
  program = RunProgram(path$ + "\schtasks.exe", parameter$, path$, #PB_Program_Open | #PB_Program_Hide)
  If program = 0 : ProcedureReturn -1 : EndIf
  If WaitProgram(program, 20000) = 0 : KillProgram(program) : CloseProgram(program) : ProcedureReturn -1 : EndIf
  code = ProgramExitCode(program) : CloseProgram(program)
  ProcedureReturn code
EndProcedure

Procedure.s TaskXml(program$) ; S-1-5-18 = Windows itself: no window, no password, and it does not depend on who signs in
  Protected x$ = "<?xml version='1.0' encoding='UTF-16'?>" + #CRLF$
  x$ + "<Task version='1.2' xmlns='http://schemas.microsoft.com/windows/2004/02/mit/task'>" + #CRLF$
  x$ + "<RegistrationInfo><Author>ZebnClaude</Author><Description>Reads the temperature and the clock of the processor for DeskMeter. It takes no commands. To remove it: menu of DeskMeter, CPU temperature.</Description></RegistrationInfo>" + #CRLF$
  x$ + "<Triggers><LogonTrigger><Enabled>true</Enabled></LogonTrigger></Triggers>" + #CRLF$
  x$ + "<Principals><Principal id='Author'><UserId>S-1-5-18</UserId><RunLevel>HighestAvailable</RunLevel></Principal></Principals>" + #CRLF$
  x$ + "<Settings><MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy><DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries><StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>"
  x$ + "<ExecutionTimeLimit>PT0S</ExecutionTimeLimit><Priority>7</Priority></Settings>" + #CRLF$ ; without a limit, otherwise it ends after three days
  program$ = ReplaceString(ReplaceString(program$, "&", "&amp;"), "<", "&lt;")
  ProcedureReturn x$ + "<Actions Context='Author'><Exec><Command>" + program$ + "</Command><Arguments>/run</Arguments></Exec></Actions>" + #CRLF$ + "</Task>" + #CRLF$
EndProcedure

Procedure EndReader() ; and wait until its files are free
  Protected i, single
  Schedule("/End /TN " + #DQUOTE$ + #Task$ + #DQUOTE$)
  For i = 1 To 50
    single = OpenMutex_(#SYNCHRONIZE, #False, #Single$)
    If single = 0 And GetLastError_() = #ERROR_FILE_NOT_FOUND : Break : EndIf
    If single : CloseHandle_(single) : EndIf
    Delay(100)
  Next
EndProcedure

Procedure Install()
  Protected source$ = GetPathPart(ProgramFilename()), target$ = SENSE::Folder(), name$, i, k, file, done
  If IsAdmin() = 0 : ProcedureReturn #NeedAdmin : EndIf
  If target$ = "" : ProcedureReturn #NoFolder : EndIf
  EndReader()
  If FileSize(RTrim(target$, "\")) <> -2 And CreateDirectory(RTrim(target$, "\")) = 0 : ProcedureReturn #NoFolder : EndIf
  For i = 1 To 3
    name$ = StringField(#Exe$ + "|AMDFamily17.bin|AMDFamily17-LICENSE.txt", i, "|")
    For k = 1 To 20
      done = CopyFile_(source$ + name$, target$ + name$, #False) : If done : Break : EndIf
      Delay(100)
    Next
    If done = 0 And i < 3 : ProcedureReturn #NoCopy : EndIf
  Next
  file = CreateFile(#PB_Any, target$ + "task.xml") ; here nobody else can change it before Windows reads it
  If file = 0 : ProcedureReturn #NoCopy : EndIf
  WriteStringFormat(file, #PB_Unicode) : WriteString(file, TaskXml(target$ + #Exe$), #PB_Unicode) : CloseFile(file)
  done = Schedule("/Create /F /TN " + #DQUOTE$ + #Task$ + #DQUOTE$ + " /XML " + #DQUOTE$ + target$ + "task.xml" + #DQUOTE$)
  DeleteFile(target$ + "task.xml")
  If done : ProcedureReturn #NoTask : EndIf
  If Schedule("/Run /TN " + #DQUOTE$ + #Task$ + #DQUOTE$) : ProcedureReturn #NoStart : EndIf
  ProcedureReturn #Ok
EndProcedure

Procedure Remove()
  Protected folder$ = SENSE::Folder(), i, k, name$
  If IsAdmin() = 0 : ProcedureReturn #NeedAdmin : EndIf
  If folder$ = "" : ProcedureReturn #NoFolder : EndIf
  EndReader()
  Schedule("/Delete /F /TN " + #DQUOTE$ + #Task$ + #DQUOTE$)
  For i = 1 To 3 ; only our own files, then the folder if it is empty
    name$ = folder$ + StringField(#Exe$ + "|AMDFamily17.bin|AMDFamily17-LICENSE.txt", i, "|")
    For k = 1 To 20 : If FileSize(name$) < 0 Or DeleteFile(name$) : Break : EndIf : Delay(100) : Next
  Next
  RemoveDirectory_(folder$)
  If FileSize(folder$ + #Exe$) >= 0 : ProcedureReturn #NoCopy : EndIf
  ProcedureReturn #Ok
EndProcedure

QueryPerformanceFrequency_(@frequency)
Select ProgramParameter(0)
  Case "/run"     : End Run()
  Case "/install" : End Install()
  Case "/remove"  : End Remove()
  Case "/xml"     : If CreateFile(0, ProgramParameter(1)) : WriteString(0, TaskXml(SENSE::Folder() + #Exe$), #PB_UTF8) : CloseFile(0) : EndIf ; to look at the task
  Default : MessageRequester("DeskMeter", "This is the temperature reader of DeskMeter." + #LF$ + #LF$ + "Set it up from the menu of DeskMeter: CPU temperature.", #PB_MessageRequester_Info)
EndSelect
