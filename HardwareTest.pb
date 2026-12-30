; HardwareTest.pb - shows everything Hardware.pbi can read, as text. For the console: HardwareTest.exe
EnableExplicit
XIncludeFile "Hardware.pbi"
Procedure Changed() : EndProcedure
Define i, k, seconds = 4
OpenConsole()
HW::Start(@Changed()) : Delay(seconds * 1000)
PrintN(HW::Report())
HW::Lock()
For k = HW::#TopCpu To HW::#TopVram
  PrintN("-- " + StringField("CPU,GPU,IO,RAM,VRAM", k + 1, ","))
  For i = 0 To HW::topCount(k) - 1 : PrintN("  " + LSet(HW::top(k, i)\name$, 26) + RSet(StrD(HW::top(k, i)\size / 1048576, 2), 12) + " MB" + RSet(StrF(HW::top(k, i)\percent, 2), 8) + " %") : Next
Next
PrintN("RAM " + StrD(HW::v\ramUsed / 1073741824, 2) + " / " + StrD(HW::v\ramTotal / 1073741824, 2) + "   page " + StrD(HW::v\pageUsed / 1073741824, 2) + " / " + StrD(HW::v\pageTotal / 1073741824, 2))
PrintN("Net " + HW::v\netKind$ + " | " + HW::v\netName$ + " | ip " + Str(Bool(HW::v\netIp$ <> "")) + " | down " + StrD(HW::v\netDown, 0) + " up " + StrD(HW::v\netUp, 0) + " session " + Str(HW::v\netSessionDown) + " | ping " + StrF(HW::v\ping, 1))
ForEach HW::drive() : PrintN("Drive " + HW::drive()\letter$ + " " + HW::drive()\label$ + " total " + StrD(HW::drive()\total / 1073741824, 2) + " free " + StrD(HW::drive()\free / 1073741824, 2) + " busy " + StrF(HW::drive()\busy, 1) + " r " + StrD(HW::drive()\read, 0) + " w " + StrD(HW::drive()\write, 0)) : Next
For i = 0 To HW::v\cores - 1 : Print(StrF(HW::core(i), 0) + " ") : Next : PrintN("")
PrintN("Ryzen 45.5 = " + StrF(SENSE::RyzenTemperature(364 << 21, "Ryzen 9 5950X"), 2) + ", range flag 60.125 = " + StrF(SENSE::RyzenTemperature((873 << 21) | $80000, "Ryzen 9 5950X"), 3))
HW::Unlock()
HW::Stop()
