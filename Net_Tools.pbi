; Net_Tools.pbi - the network part of the examples: adapters, names, ping, hardware addresses. Author: ZebnClaude
;
; It knows nothing about AsmUI. Everything here may block, so call it in threads; only Start() and Adapters() are quick.
CompilerIf #PB_Compiler_Thread = 0
  CompilerError "Please turn on 'Create threadsafe executable' in the compiler options."
CompilerEndIf

DeclareModule Net
  Structure ADAPTER
    name$
    mac$
    ip.l
    mask.l
    gateway.l ; 0 = none
  EndStructure

  Declare Start() ; once at the beginning
  Declare Adapters(List adapter.ADAPTER()) ; those with an IPv4 address, returns their number
  Declare.l Resolve(host$) ; IPv4 address, or 0
  Declare.s NameOf(ip.l) ; name of an address, or ""
  Declare.f Ping(ip.l, timeout) ; milliseconds, or -1
  Declare.f Knock(ip.l, port, timeout) ; milliseconds until a TCP connection is there, or -1. For networks that block pings
  Declare.s Mac(ip.l) ; hardware address of a device in the own network, or ""
  Declare.s Text(ip.l) ; "192.168.1.1"
  Declare.l Host(ip.l) ; the bytes in reverse order, to calculate with. Also the way back
  Declare IsPrivate(ip.l)
  Declare.d Now() ; exact milliseconds
EndDeclareModule

Module Net
  EnableExplicit

  Structure IPTEXT Align #PB_Structure_AlignC
    *next
    address.a[16]
    mask.a[16]
    context.l
  EndStructure

  Structure ADAPTERINFO Align #PB_Structure_AlignC
    *next.ADAPTERINFO
    combo.l
    name.a[260]
    description.a[132]
    macLength.l
    mac.a[8]
    index.l
    type.l
    dhcp.l
    *current
    address.IPTEXT
    gateway.IPTEXT
  EndStructure

  Structure ADDRESSINFO Align #PB_Structure_AlignC
    flags.l
    family.l
    type.l
    protocol.l
    length.i
    *name
    *address
    *next
  EndStructure

  Structure SOCKADDRESS ; sockaddr_in
    family.w
    port.w
    ip.l
    zero.q
  EndStructure

  Structure SOCKETSET Align #PB_Structure_AlignC ; fd_set with room for one
    count.l
    socket.i
  EndStructure

  Structure WAITTIME
    seconds.l
    micro.l
  EndStructure

  Structure ECHOREPLY Align #PB_Structure_AlignC
    ip.l
    status.l
    time.l
    size.w
    reserved.w
    *data
    options.q[2]
  EndStructure

  Import "iphlpapi.lib"
    N_GetAdaptersInfo.l(*buffer, *size) As "GetAdaptersInfo"
    N_IcmpCreateFile.i() As "IcmpCreateFile"
    N_IcmpCloseHandle.l(handle.i) As "IcmpCloseHandle"
    N_IcmpSendEcho.l(handle.i, ip.l, *data, size.w, *options, *reply, replySize.l, timeout.l) As "IcmpSendEcho"
    N_SendARP.l(ip.l, source.l, *mac, *length) As "SendARP"
  EndImport
  Import "ws2_32.lib"
    N_WSAStartup.l(version.w, *data) As "WSAStartup"
    N_GetAddrInfo.l(host.p-unicode, *service, *hints, *result) As "GetAddrInfoW"
    N_FreeAddrInfo(*result) As "FreeAddrInfoW"
    N_Socket.i(family.l, type.l, protocol.l) As "socket"
    N_Control.l(socket.i, command.l, *value) As "ioctlsocket"
    N_Connect.l(socket.i, *address, length.l) As "connect"
    N_Select.l(count.l, *read, *write, *except, *time) As "select"
    N_Close.l(socket.i) As "closesocket"
    N_GetNameInfo.l(*address, length.l, *host, hostSize.l, *service, serviceSize.l, flags.l) As "GetNameInfoW"
  EndImport

  Procedure Start()
    Protected *data = AllocateMemory(1024), result
    result = Bool(N_WSAStartup($202, *data) = 0)
    FreeMemory(*data)
    ProcedureReturn result
  EndProcedure

  Procedure.d Now()
    Static frequency.q
    Protected count.q
    If frequency = 0 : QueryPerformanceFrequency_(@frequency) : EndIf
    QueryPerformanceCounter_(@count)
    ProcedureReturn count * 1000.0 / frequency
  EndProcedure

  Procedure.s Text(ip.l)
    ProcedureReturn Str(ip & $FF) + "." + Str((ip >> 8) & $FF) + "." + Str((ip >> 16) & $FF) + "." + Str((ip >> 24) & $FF)
  EndProcedure

  Procedure.l Host(ip.l)
    ProcedureReturn ((ip & $FF) << 24) | ((ip & $FF00) << 8) | ((ip >> 8) & $FF00) | ((ip >> 24) & $FF)
  EndProcedure

  Procedure.l FromText(text$)
    ProcedureReturn Val(StringField(text$, 1, ".")) | (Val(StringField(text$, 2, ".")) << 8) | (Val(StringField(text$, 3, ".")) << 16) | (Val(StringField(text$, 4, ".")) << 24)
  EndProcedure

  Procedure IsPrivate(ip.l)
    Protected a = ip & $FF, b = (ip >> 8) & $FF
    ProcedureReturn Bool(a = 10 Or (a = 172 And b >= 16 And b <= 31) Or (a = 192 And b = 168))
  EndProcedure

  Procedure.s MacText(*mac.Ascii, length)
    Protected i, text$
    For i = 0 To length - 1
      If i : text$ + ":" : EndIf
      text$ + RSet(Hex(PeekA(*mac + i)), 2, "0")
    Next
    ProcedureReturn text$
  EndProcedure

  Procedure Adapters(List adapter.ADAPTER())
    Protected size.l, *buffer, *info.ADAPTERINFO, ip.l
    ClearList(adapter())
    N_GetAdaptersInfo(0, @size)
    If size = 0 : ProcedureReturn 0 : EndIf
    *buffer = AllocateMemory(size + 4096)
    size + 4096
    If N_GetAdaptersInfo(*buffer, @size) = 0
      *info = *buffer
      While *info
        ip = FromText(PeekS(@*info\address\address, -1, #PB_Ascii))
        If ip
          AddElement(adapter())
          adapter()\name$ = PeekS(@*info\description, -1, #PB_Ascii)
          adapter()\mac$ = MacText(@*info\mac, *info\macLength)
          adapter()\ip = ip
          adapter()\mask = FromText(PeekS(@*info\address\mask, -1, #PB_Ascii))
          adapter()\gateway = FromText(PeekS(@*info\gateway\address, -1, #PB_Ascii))
          If adapter()\gateway : MoveElement(adapter(), #PB_List_First) : LastElement(adapter()) : EndIf ; the way to the Internet first
        EndIf
        *info = *info\next
      Wend
    EndIf
    FreeMemory(*buffer)
    ProcedureReturn ListSize(adapter())
  EndProcedure

  Procedure.l Resolve(host$)
    Protected hints.ADDRESSINFO, *result.ADDRESSINFO, *address.SOCKADDRESS, ip.l
    hints\family = 2 ; IPv4
    If N_GetAddrInfo(host$, 0, @hints, @*result) = 0 And *result
      *address = *result\address : ip = *address\ip
      N_FreeAddrInfo(*result)
    EndIf
    ProcedureReturn ip
  EndProcedure

  Procedure.s NameOf(ip.l)
    Protected address.SOCKADDRESS, *name = AllocateMemory(2052), name$
    address\family = 2 : address\ip = ip
    If N_GetNameInfo(@address, SizeOf(SOCKADDRESS), *name, 1025, 0, 0, 4) = 0 : name$ = PeekS(*name) : EndIf ; 4 = only real names
    FreeMemory(*name)
    ProcedureReturn name$
  EndProcedure

  Procedure.f Ping(ip.l, timeout)
    Protected handle = N_IcmpCreateFile(), data$ = "AsmUI example ping", *reply.ECHOREPLY, time.d, result.f = -1
    If handle = -1 : ProcedureReturn -1 : EndIf
    *reply = AllocateMemory(256)
    time = Now()
    If N_IcmpSendEcho(handle, ip, @data$, 32, 0, *reply, 256, timeout) And *reply\status = 0 ; Windows itself only counts whole milliseconds
      result = Now() - time
    EndIf
    FreeMemory(*reply)
    N_IcmpCloseHandle(handle)
    ProcedureReturn result
  EndProcedure

  Procedure.f Knock(ip.l, port, timeout)
    Protected socket = N_Socket(2, 1, 6), address.SOCKADDRESS, on.l = 1, ready.SOCKETSET, failed.SOCKETSET, wait.WAITTIME, time.d, result.f = -1
    If socket = -1 : ProcedureReturn -1 : EndIf
    N_Control(socket, $8004667E, @on) ; FIONBIO: connect() returns at once, select() waits
    address\family = 2 : address\ip = ip : address\port = ((port & $FF) << 8) | (port >> 8)
    ready\count = 1 : ready\socket = socket : failed\count = 1 : failed\socket = socket
    wait\seconds = timeout / 1000 : wait\micro = (timeout % 1000) * 1000
    time = Now()
    N_Connect(socket, @address, SizeOf(SOCKADDRESS))
    If N_Select(0, 0, @ready, @failed, @wait) > 0 And ready\count : result = Now() - time : EndIf
    N_Close(socket)
    ProcedureReturn result
  EndProcedure

  Procedure.s Mac(ip.l)
    Protected mac.q, length.l = 6
    If N_SendARP(ip, 0, @mac, @length) = 0 And length = 6 : ProcedureReturn MacText(@mac, 6) : EndIf
    ProcedureReturn ""
  EndProcedure
EndModule
