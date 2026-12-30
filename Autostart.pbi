; Start with Windows: a value under HKEY_CURRENT_USER\...\Run, the usual way. Author: ZebnClaude

DeclareModule START
  Global name$ = "DeskMeter" ; of the value. The self-test uses another one
  Declare IsOn()             ; does this copy start with Windows?
  Declare Change(program$)   ; "" deletes the value
EndDeclareModule

Module START
  EnableExplicit
  #RunKey$ = "Software\Microsoft\Windows\CurrentVersion\Run"

  Procedure IsOn()
    Protected key, size.l = 4096, type.l, *buffer = AllocateMemory(size + 2), value$
    If RegOpenKeyEx_(#HKEY_CURRENT_USER, #RunKey$, 0, #KEY_READ, @key) = 0
      If RegQueryValueEx_(key, name$, 0, @type, *buffer, @size) = 0 And type = #REG_SZ : value$ = PeekS(*buffer) : EndIf
      RegCloseKey_(key)
    EndIf
    FreeMemory(*buffer)
    ProcedureReturn Bool(LCase(value$) = LCase(#DQUOTE$ + ProgramFilename() + #DQUOTE$))
  EndProcedure

  Procedure Change(program$)
    Protected key, value$ = #DQUOTE$ + program$ + #DQUOTE$, result
    If RegOpenKeyEx_(#HKEY_CURRENT_USER, #RunKey$, 0, #KEY_WRITE, @key) <> 0 : ProcedureReturn #False : EndIf
    If program$ = "" : result = RegDeleteValue_(key, name$) : If result = #ERROR_FILE_NOT_FOUND : result = 0 : EndIf
    Else : result = RegSetValueEx_(key, name$, 0, #REG_SZ, @value$, StringByteLength(value$) + SizeOf(Character)) : EndIf
    RegCloseKey_(key)
    ProcedureReturn Bool(result = 0)
  EndProcedure
EndModule
