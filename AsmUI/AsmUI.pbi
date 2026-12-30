; AsmUI - GUI-Framework für PureBasic 6.50 x64
;
; Vorlage: tools\Build.ps1 setzt Version und Funktionen ein und legt das Ergebnis zusammen mit
; asmui.obj in build\AsmUI ab. Diesen Ordner einbinden:
;
;   XIncludeFile "AsmUI\AsmUI.pbi"

CompilerIf #PB_Compiler_OS <> #PB_OS_Windows Or #PB_Compiler_Processor <> #PB_Processor_x64
  CompilerError "AsmUI gibt es nur für Windows x64."
CompilerEndIf

DeclareModule AUI
  #Version = 11000 ; muss zu AUI::Version() passen, sonst stammen .pbi und .obj aus verschiedenen Builds

  ; Ergebnis von AUI::LastError()
  #ErrorCode_None = 0 ; alles in Ordnung
  #ErrorCode_NotInitialized = 1 ; Init() fehlt
  #ErrorCode_AlreadyInitialized = 2 ; zweites Init() ohne Shutdown()
  #ErrorCode_WrongThread = 3 ; nicht der Thread, der Init() aufgerufen hat
  #ErrorCode_InvalidHandle = 4 ; Handle war nie gültig oder ist freigegeben
  #ErrorCode_WrongType = 5 ; Handle gehört zu einem anderen Objekttyp
  #ErrorCode_OutOfMemory = 6 ; Speicher reicht nicht, oder es passt nichts mehr hinein
  #ErrorCode_System = 7 ; eine Windows-Funktion ist fehlgeschlagen
  #ErrorCode_InvalidWindow = 8 ; das übergebene Fensterhandle gibt es nicht
  #ErrorCode_NotFocusable = 9 ; Control oder Fenster nimmt den Fokus gerade nicht an
  #ErrorCode_TextTooLong = 10 ; zu viel für ein Textfeld (32767 Zeichen) oder einen Editor
  #ErrorCode_LayoutConflict = 11 ; passt nicht in dieses Layout, siehe LayoutAdd()
  #ErrorCode_Busy = 12 ; ViewCreate(), ObjectFree() oder Shutdown() läuft noch
  #ErrorCode_FileNotFound = 13 ; Datei fehlt oder ist nicht lesbar
  #ErrorCode_InvalidSvg = 14 ; kein gültiges SVG
  #ErrorCode_PictureTooBig = 15 ; mehr Punkte, Elemente, Text, Schachtelung oder Pixel, als AsmUI zeichnet
  #ErrorCode_NameNotFound = 16 ; die Oberfläche hat kein Control mit diesem Namen
  #ErrorCode_WrongView = 17 ; die Gruppe des Optionsfelds liegt in einer anderen View
  #ErrorCode_InvalidIndex = 18 ; diesen Eintrag, diese Reihe oder diese Stelle gibt es nicht
  #ErrorCode_InvalidColor = 19 ; diese Farbe gibt es im Design nicht, oder ihr Wert ist ungültig
  #ErrorCode_InvalidCallback = 20 ; CustomCreate() bekam nicht die Adresse einer Prozedur
  #ErrorCode_NotPainting = 21 ; Paint- und Path-Funktionen gehen nur während #Custom_Paint
  #ErrorCode_WrongVersion = 22 ; asmui_svg.dll und asmui.dll stammen aus verschiedenen Versionen
  #ErrorCode_InvalidPicture = 23 ; kein Bild, das sich lesen lässt, oder abgeschnitten
  #ErrorCode_NotAsked = 24 ; CustomRow() geht nur während #Custom_Row
  #ErrorCode_InvalidFont = 25 ; keine Schrift, die sich lesen lässt, oder abgeschnitten

  #Event = #PB_Event_FirstCustomValue + $4155 ; meldet WaitWindowEvent(), EventData() ist das Handle

  ; EventType() dazu
  #Event_Click = #PB_EventType_FirstCustomValue + 1 ; Button oder Menüeintrag betätigt, Doppelklick oder Eingabetaste auf einer Zeile
  #Event_Change = #PB_EventType_FirstCustomValue + 2 ; der Benutzer hat Wert oder Text geändert
  #Event_Theme = #PB_EventType_FirstCustomValue + 3 ; Windows hat andere Farben, EventData() ist eine View
  #Event_Sort = #PB_EventType_FirstCustomValue + 4 ; der Benutzer hat eine Tabelle sortiert
  #Event_Zoom = #PB_EventType_FirstCustomValue + 5 ; der Benutzer hat ein Diagramm vergrößert oder verschoben oder den Zoom einer View geändert
  #Event_Close = #PB_EventType_FirstCustomValue + 6 ; der Benutzer will eine Seite schließen, EventData() ist die Seite
  #Event_Move = #PB_EventType_FirstCustomValue + 7 ; der Benutzer hat einen Reiter verschoben, EventData() ist seine Seite
  #Event_Drop = #PB_EventType_FirstCustomValue + 8 ; der Benutzer hat etwas abgelegt, EventData() ist das Ziel
  #Event_Drag = #PB_EventType_FirstCustomValue + 9 ; der Benutzer will etwas ziehen, EventData() ist die Quelle
  #Event_Menu = #PB_EventType_FirstCustomValue + 10 ; der Benutzer will ein Kontextmenü, EventData() ist die Seite des Reiters, die Liste oder die Tabelle
  #Event_Submit = #PB_EventType_FirstCustomValue + 11 ; Eingabetaste in einem Textfeld oder Zahlenfeld, nicht im Editor
  #Event_Focus = #PB_EventType_FirstCustomValue + 12 ; der Benutzer ist zu einem anderen Control gegangen, siehe ViewEnableFocus

  ; Flags für LabelCreate() und TableAddColumn(), Werte für ThemeSet(), ThemeSetColor() und ThemeGetColor()
  #Landmark_None = 0 ; kein Bereich
  #Landmark_Main = 1 ; Hauptteil, davon nur einer je Fenster
  #Landmark_Navigation = 2 ; Navigation
  #Landmark_Search = 3 ; Suche
  #Landmark_Form = 4 ; Formular
  #Landmark_Region = 5 ; ein anderer, ihn beschreibt sein Name
  #Live_Off = 0 ; nur auf Nachfrage vorlesen
  #Live_Polite = 1 ; vorlesen, sobald der Screenreader mit seinem Satz fertig ist
  #Live_Assertive = 2 ; sofort, nur für Dringendes
  #Font_Italic = 1 ; kursiv
  #Font_Tabular = 2 ; alle Ziffern gleich breit, für Zahlen untereinander und laufende Uhren
  #Label_Left = 0 ; linksbündig
  #Label_Right = 1 ; rechtsbündig
  #Label_Center = 2 ; zentriert
  #Label_Wrap = 16 ; mehrzeilig ab der Oberkante, sonst senkrecht mittig
  #Role_General = 0 ; nimmt Fokus und Eingaben an, bedient wird es nur von der Prozedur
  #Role_Button = 1 ; Maus, Leertaste und Eingabetaste melden #Event_Click
  #Role_Switch = 2 ; Maus und Leertaste wechseln den Wert zwischen 0 und 1
  #Role_Slider = 3 ; Wert mit Bereich, Tasten und Mausrad wirken wie beim Slider
  #Role_Progress = 4 ; Wert mit Bereich, nur Anzeige ohne Fokus und Maus
  #Role_Image = 5 ; nur Anzeige ohne Fokus und Maus
  #Role_Text = 6 ; nur Anzeige ohne Fokus und Maus, für Screenreader Text statt Bild
  #Role_List = 7 ; Liste mit Zeilen, der Wert ist die gewählte Zeile, -1 = keine
  #Custom_Paint = 1 ; zeichnen, X und Y sind Breite und Höhe
  #Custom_MouseDown = 2 ; linke Maustaste gedrückt
  #Custom_MouseMove = 3 ; Maus bewegt, Value = 1, solange die Taste unten ist, sonst 0
  #Custom_MouseUp = 4 ; losgelassen, Value = 1, wenn die Maus noch über dem Control steht
  #Custom_MouseCancel = 5 ; kommt statt #Custom_MouseUp, wenn etwas dazwischenkam
  #Custom_MouseWheel = 6 ; Value = Drehung, 120 je Raste, positiv nach oben
  #Custom_KeyDown = 7 ; Value = Taste, zum Beispiel #VK_LEFT
  #Custom_KeyUp = 8 ; ebenso, auch wenn die Taste schon woanders gedrückt wurde
  #Custom_Char = 9 ; Value = getipptes Zeichen
  #Custom_Free = 10 ; das Control ist freigegeben, jetzt darf auch *Info weg
  #Custom_RightDown = 11 ; rechte Maustaste gedrückt; nur bei 1 folgt #Custom_RightUp
  #Custom_RightUp = 12 ; losgelassen, Value wie bei #Custom_MouseUp; bei 0 folgt #Custom_Menu
  #Custom_Menu = 13 ; Kontextmenü gewünscht: Value = 0 mit der Maus, 1 mit der Tastatur
  #Custom_Row = 14 ; nur #Role_List: Was steht in Zeile Value? Die Antwort gibt CustomRow()
  #Custom_RowShow = 15 ; nur #Role_List: Zeile Value soll in den sichtbaren Teil rollen
  #Custom_DoubleClick = 16 ; Doppelklick mit links, kommt nach dem zweiten #Custom_MouseDown
  #State_Hover = 1 ; die Maus steht darüber
  #State_Pressed = 2 ; gedrückt, mit der Maus oder der Leertaste
  #State_Focused = 4 ; hat den Tastaturfokus
  #State_Disabled = 8 ; gesperrt
  #Cursor_Arrow = 0 ; Pfeil, so ist es am Anfang
  #Cursor_Hand = 1 ; Hand wie über einem Link
  #Cursor_Text = 2 ; Strich wie in einem Textfeld
  #Cursor_Cross = 3 ; Fadenkreuz
  #Cursor_SizeX = 4 ; Doppelpfeil waagerecht
  #Cursor_SizeY = 5 ; Doppelpfeil senkrecht
  #Cursor_Move = 6 ; Pfeile in alle vier Richtungen
  #Cursor_Forbidden = 7 ; hier geht es nicht
  #Cursor_Wait = 8 ; bitte warten
  #Cursor_Help = 9 ; Pfeil mit Fragezeichen
  #Text_Left = 0 ; linksbündig
  #Text_Right = 1 ; rechtsbündig
  #Text_Center = 2 ; zentriert
  #Text_Top = 4 ; oben, sonst senkrecht mittig
  #Text_Bottom = 8 ; unten
  #Text_Wrap = 16 ; mehrzeilig
  #Text_Bold = 32 ; fett
  #Column_Left = 0 ; linksbündig
  #Column_Right = 1 ; rechtsbündig
  #Column_Center = 2 ; zentriert
  #Column_Number = 4 ; nach Zahlen sortieren, sonst nach Text
  #Column_Unsorted = 16 ; ein Klick auf die Überschrift sortiert nicht
  #Theme_Light = 0 ; Hintergrund wie die Fenster von Windows
  #Theme_Dark = 1 ; heller Text auf dunklem Grund
  #Theme_System = 2 ; hell oder dunkel, wie in Windows für Apps eingestellt
  #Palette_Background = 0 ; Hintergrund der Views
  #Palette_Surface = 1 ; Flächen, zum Beispiel von Buttons
  #Palette_Field = 2 ; Textfelder, Listen, Menüs und Tooltips
  #Palette_Text = 3 ; Schrift
  #Palette_Border = 4 ; Rahmen
  #Palette_Accent = 5 ; Haken, Fortschritt, Auswahl und Fokus
  #Palette_AccentText = 6 ; Schrift auf der Akzentfarbe, nur für ThemeGetColor()
  #Palette_DisabledText = 7 ; gesperrte Schrift, nur für ThemeGetColor()
  #Palette_Default = 16777216 ; Wert für ThemeSetColor(): die Farbe von AsmUI
  #Palette_System = 33554432 ; Wert für ThemeSetColor(): die Akzentfarbe von Windows
  #Drop_Text = 1 ; Text
  #Drop_Files = 2 ; Dateien und Ordner
  #Drop_Private = 4 ; Daten nur für das eigene Programm, andere nehmen sie nicht an
  #Drag_None = 0 ; nichts, der Benutzer hat abgebrochen
  #Drag_Copy = 1 ; kopieren
  #Drag_Move = 2 ; verschieben

  Import #PB_Compiler_FilePath + "asmui.obj"
    ControlSetAccessibleName.l(control.i, text.s) As "AUI_ControlSetAccessibleName"
    ControlSetAccessibleHeading.l(control.i, level.l) As "AUI_ControlSetAccessibleHeading"
    ControlSetAccessibleLandmark.l(control.i, landmark.l) As "AUI_ControlSetAccessibleLandmark"
    ControlSetAccessibleLive.l(control.i, mode.l) As "AUI_ControlSetAccessibleLive"
    Init.l() As "AUI_Init"
    Shutdown.l() As "AUI_Shutdown"
    LastError.l() As "AUI_LastError"
    PictureLoad.i(file.s) As "AUI_PictureLoad"
    PictureFromImage.i(image.i) As "AUI_PictureFromImage"
    PictureWidth.f(picture.i) As "AUI_PictureWidth"
    PictureHeight.f(picture.i) As "AUI_PictureHeight"
    FontFromMemory.i(memory.i, size.l, weight.l, spacing.f, flags.l) As "AUI_FontFromMemory"
    FontCreate.i(family.s, weight.l, spacing.f, flags.l) As "AUI_FontCreate"
    FontTextWidth.f(font.i, size.f, text.s) As "AUI_FontTextWidth"
    FontTextHeight.f(font.i, size.f, text.s, width.f) As "AUI_FontTextHeight"
    ComboCreate.i(view.i, x.l, y.l, width.l, height.l) As "AUI_ComboCreate"
    LabelCreate.i(view.i, x.l, y.l, width.l, height.l, text.s, flags.l) As "AUI_LabelCreate"
    ButtonCreate.i(view.i, x.l, y.l, width.l, height.l, text.s) As "AUI_ButtonCreate"
    ImageCreate.i(view.i, x.l, y.l, width.l, height.l, picture.i) As "AUI_ImageCreate"
    CheckboxCreate.i(view.i, x.l, y.l, width.l, height.l, text.s) As "AUI_CheckboxCreate"
    SwitchCreate.i(view.i, x.l, y.l, width.l, height.l, text.s) As "AUI_SwitchCreate"
    SliderCreate.i(view.i, x.l, y.l, width.l, height.l, minimum.l, maximum.l) As "AUI_SliderCreate"
    ProgressCreate.i(view.i, x.l, y.l, width.l, height.l, minimum.l, maximum.l) As "AUI_ProgressCreate"
    ControlSetText.l(control.i, text.s) As "AUI_ControlSetText"
    ControlSetPicture.l(control.i, picture.i) As "AUI_ControlSetPicture"
    ControlSetFont.l(control.i, font.i, size.f) As "AUI_ControlSetFont"
    ControlSetValue.l(control.i, value.l) As "AUI_ControlSetValue"
    ControlGetValue.l(control.i) As "AUI_ControlGetValue"
    ControlSetRange.l(control.i, minimum.l, maximum.l) As "AUI_ControlSetRange"
    ControlResize.l(control.i, x.l, y.l, width.l, height.l) As "AUI_ControlResize"
    ControlGetX.l(control.i) As "AUI_ControlGetX"
    ControlGetY.l(control.i) As "AUI_ControlGetY"
    ControlGetWidth.l(control.i) As "AUI_ControlGetWidth"
    ControlGetHeight.l(control.i) As "AUI_ControlGetHeight"
    ControlGetVisible.l(control.i) As "AUI_ControlGetVisible"
    ControlShow.l(control.i, visible.l) As "AUI_ControlShow"
    ControlEnable.l(control.i, enabled.l) As "AUI_ControlEnable"
    ControlFocus.l(control.i) As "AUI_ControlFocus"
    CustomCreate.i(view.i, x.l, y.l, width.l, height.l, text.s, role.l, callback.i, info.i) As "AUI_CustomCreate"
    CustomInfo.i(control.i) As "AUI_CustomInfo"
    CustomRedraw.l(control.i) As "AUI_CustomRedraw"
    CustomState.l(control.i) As "AUI_CustomState"
    CustomWidth.l(control.i) As "AUI_CustomWidth"
    CustomHeight.l(control.i) As "AUI_CustomHeight"
    CustomClick.l(control.i) As "AUI_CustomClick"
    CustomChange.l(control.i, value.l) As "AUI_CustomChange"
    CustomSetCursor.l(control.i, cursor.l) As "AUI_CustomSetCursor"
    CustomSetCursorHandle.l(control.i, cursor.i) As "AUI_CustomSetCursorHandle"
    CustomSetRowCount.l(control.i, count.l) As "AUI_CustomSetRowCount"
    CustomRow.l(text.s, x.f, y.f, width.f, height.f) As "AUI_CustomRow"
    PaintBox.l(x.f, y.f, width.f, height.f, color.l, radius.f, line.f) As "AUI_PaintBox"
    PaintCircle.l(x.f, y.f, radius.f, color.l, line.f) As "AUI_PaintCircle"
    PaintLine.l(x1.f, y1.f, x2.f, y2.f, color.l, width.f) As "AUI_PaintLine"
    PaintSetFont.l(font.i) As "AUI_PaintSetFont"
    PaintText.l(x.f, y.f, width.f, height.f, text.s, color.l, flags.l, size.f) As "AUI_PaintText"
    PaintTextWidth.f(text.s, flags.l, size.f) As "AUI_PaintTextWidth"
    PaintPicture.l(x.f, y.f, width.f, height.f, picture.i, color.l, alpha.l) As "AUI_PaintPicture"
    PaintFocus.l() As "AUI_PaintFocus"
    PaintClip.l(x.f, y.f, width.f, height.f) As "AUI_PaintClip"
    PathMove.l(x.f, y.f) As "AUI_PathMove"
    PathLine.l(x.f, y.f) As "AUI_PathLine"
    PathCurve.l(x1.f, y1.f, x2.f, y2.f, x.f, y.f) As "AUI_PathCurve"
    PathArc.l(x.f, y.f, radius.f, start.f, sweep.f) As "AUI_PathArc"
    PathClose.l() As "AUI_PathClose"
    PathGradient.l(x1.f, y1.f, x2.f, y2.f, color2.l) As "AUI_PathGradient"
    PathGradientRadial.l(x.f, y.f, radius.f, color2.l) As "AUI_PathGradientRadial"
    PathGradientColor.l(position.f, color.l) As "AUI_PathGradientColor"
    PathDash.l(dash.f, gap.f, offset.f) As "AUI_PathDash"
    PathFill.l(color.l) As "AUI_PathFill"
    PathStroke.l(color.l, width.f) As "AUI_PathStroke"
    EditorCreate.i(view.i, x.l, y.l, width.l, height.l, text.s) As "AUI_EditorCreate"
    EditorSetWrap.l(editor.i, on.l) As "AUI_EditorSetWrap"
    EditorAppend.l(editor.i, text.s) As "AUI_EditorAppend"
    AnimationEnable.l(on.l) As "AUI_AnimationEnable"
    AnimationIsActive.l() As "AUI_AnimationIsActive"
    TextFieldCreate.i(view.i, x.l, y.l, width.l, height.l, text.s) As "AUI_TextFieldCreate"
    TextFieldSelect.l(field.i, start.l, count.l) As "AUI_TextFieldSelect"
    TextFieldReplace.l(field.i, text.s) As "AUI_TextFieldReplace"
    TextFieldSelectionStart.l(field.i) As "AUI_TextFieldSelectionStart"
    TextFieldSelectionLength.l(field.i) As "AUI_TextFieldSelectionLength"
    TextFieldSetPassword.l(field.i, on.l) As "AUI_TextFieldSetPassword"
    TextFieldSetReadOnly.l(field.i, on.l) As "AUI_TextFieldSetReadOnly"
    TextFieldSetFrame.l(field.i, on.l) As "AUI_TextFieldSetFrame"
    GroupCreate.i(view.i, x.l, y.l, width.l, height.l, text.s) As "AUI_GroupCreate"
    KnobCreate.i(view.i, x.l, y.l, width.l, height.l, minimum.l, maximum.l) As "AUI_KnobCreate"
    RowCreate.i(view.i, gap.l) As "AUI_RowCreate"
    ColumnCreate.i(view.i, gap.l) As "AUI_ColumnCreate"
    LayoutAdd.l(layout.i, control.i, size.l, grow.l) As "AUI_LayoutAdd"
    LayoutSpace.l(layout.i, size.l, grow.l) As "AUI_LayoutSpace"
    LayoutFill.l(layout.i, margin.l) As "AUI_LayoutFill"
    ListCreate.i(view.i, x.l, y.l, width.l, height.l) As "AUI_ListCreate"
    ListAdd.l(list.i, text.s) As "AUI_ListAdd"
    ListInsert.l(list.i, index.l, text.s) As "AUI_ListInsert"
    ListRemove.l(list.i, index.l) As "AUI_ListRemove"
    ListClear.l(list.i) As "AUI_ListClear"
    ListCount.l(list.i) As "AUI_ListCount"
    ListSetText.l(list.i, index.l, text.s) As "AUI_ListSetText"
    ListSetData.l(list.i, index.l, value.i) As "AUI_ListSetData"
    ListGetData.i(list.i, index.l) As "AUI_ListGetData"
    ListSetPicture.l(list.i, index.l, picture.i) As "AUI_ListSetPicture"
    ListSetMultiSelect.l(list.i, on.l) As "AUI_ListSetMultiSelect"
    ListSelect.l(list.i, index.l, selected.l) As "AUI_ListSelect"
    ListIsSelected.l(list.i, index.l) As "AUI_ListIsSelected"
    ListSelectedCount.l(list.i) As "AUI_ListSelectedCount"
    ListNextSelected.l(list.i, after.l) As "AUI_ListNextSelected"
    ListEnableMenu.l(list.i, on.l) As "AUI_ListEnableMenu"
    ListMenuRow.l(list.i) As "AUI_ListMenuRow"
    NumberFieldCreate.i(view.i, x.l, y.l, width.l, height.l, minimum.l, maximum.l) As "AUI_NumberFieldCreate"
    NumberFieldSetDecimals.l(field.i, decimals.l) As "AUI_NumberFieldSetDecimals"
    NumberFieldSetStep.l(field.i, units.l) As "AUI_NumberFieldSetStep"
    OptionCreate.i(view.i, x.l, y.l, width.l, height.l, text.s, group.i) As "AUI_OptionCreate"
    ScrollAreaCreate.i(view.i, x.l, y.l, width.l, height.l) As "AUI_ScrollAreaCreate"
    ScrollAreaSetHorizontal.l(area.i, on.l) As "AUI_ScrollAreaSetHorizontal"
    ControlSetScrollX.l(control.i, value.l) As "AUI_ControlSetScrollX"
    ControlGetScrollX.l(control.i) As "AUI_ControlGetScrollX"
    ControlReveal.l(control.i) As "AUI_ControlReveal"
    TableCreate.i(view.i, x.l, y.l, width.l, height.l) As "AUI_TableCreate"
    TableAddColumn.l(table.i, title.s, width.l, flags.l) As "AUI_TableAddColumn"
    TableColumnCount.l(table.i) As "AUI_TableColumnCount"
    TableSetColumnTitle.l(table.i, column.l, title.s) As "AUI_TableSetColumnTitle"
    TableSetColumnWidth.l(table.i, column.l, width.l) As "AUI_TableSetColumnWidth"
    TableGetColumnWidth.l(table.i, column.l) As "AUI_TableGetColumnWidth"
    TableSetText.l(table.i, row.l, column.l, text.s) As "AUI_TableSetText"
    TableSort.l(table.i, column.l, descending.l) As "AUI_TableSort"
    TableSortedBy.l(table.i) As "AUI_TableSortedBy"
    TableIsDescending.l(table.i) As "AUI_TableIsDescending"
    TabsCreate.i(view.i, x.l, y.l, width.l, height.l) As "AUI_TabsCreate"
    TabsAdd.i(tabs.i, text.s) As "AUI_TabsAdd"
    TabsCount.l(tabs.i) As "AUI_TabsCount"
    TabsGetPage.i(tabs.i, index.l) As "AUI_TabsGetPage"
    TabsGetIndex.l(page.i) As "AUI_TabsGetIndex"
    TabsMove.l(page.i, index.l) As "AUI_TabsMove"
    TabsSetClosable.l(object.i, on.l) As "AUI_TabsSetClosable"
    TabsSetMovable.l(tabs.i, on.l) As "AUI_TabsSetMovable"
    TabsEnableMenu.l(tabs.i, on.l) As "AUI_TabsEnableMenu"
    ThemeSet.l(theme.l) As "AUI_ThemeSet"
    ThemeGet.l() As "AUI_ThemeGet"
    ThemeBackground.l() As "AUI_ThemeBackground"
    ThemeHighContrast.l() As "AUI_ThemeHighContrast"
    ThemeIsDark.l() As "AUI_ThemeIsDark"
    ThemeSetColor.l(theme.l, index.l, color.l) As "AUI_ThemeSetColor"
    ThemeGetColor.l(index.l) As "AUI_ThemeGetColor"
    ThemeContrast.f(theme.l) As "AUI_ThemeContrast"
    ThemeTitleBar.l(window.i) As "AUI_ThemeTitleBar"
    DropEnable.l(target.i, formats.l) As "AUI_DropEnable"
    DropFormat.l() As "AUI_DropFormat"
    DropAction.l() As "AUI_DropAction"
    DropSource.i() As "AUI_DropSource"
    DropIndex.l() As "AUI_DropIndex"
    DropX.l() As "AUI_DropX"
    DropY.l() As "AUI_DropY"
    DragEnable.l(control.i, on.l) As "AUI_DragEnable"
    DragStart.l(source.i, format.l, text.s, actions.l) As "AUI_DragStart"
    ViewSetAccessKeys.l(view.i, on.l) As "AUI_ViewSetAccessKeys"
    MenuCreate.i(view.i) As "AUI_MenuCreate"
    MenuAdd.i(menu.i, text.s) As "AUI_MenuAdd"
    MenuAddSub.i(menu.i, text.s) As "AUI_MenuAddSub"
    MenuShow.l(menu.i, control.i) As "AUI_MenuShow"
    MenuBarCreate.i(view.i, x.l, y.l, width.l, height.l) As "AUI_MenuBarCreate"
    ControlSetTooltip.l(control.i, text.s) As "AUI_ControlSetTooltip"
    ViewCreate.i(parent.i, x.l, y.l, width.l, height.l) As "AUI_ViewCreate"
    ViewResize.l(view.i, x.l, y.l, width.l, height.l) As "AUI_ViewResize"
    ViewSetZoom.l(view.i, percent.l) As "AUI_ViewSetZoom"
    ViewEnableZoom.l(view.i, on.l) As "AUI_ViewEnableZoom"
    ViewGetZoom.l(view.i) As "AUI_ViewGetZoom"
    ViewGetFocus.i(view.i) As "AUI_ViewGetFocus"
    ViewEnableFocus.l(view.i, on.l) As "AUI_ViewEnableFocus"
    ViewWindow.i(view.i) As "AUI_ViewWindow"
    ObjectFree.l(handle.i) As "AUI_ObjectFree"
    Version.l() As "AUI_Version"
  EndImport

  ; Beschriftung eines Controls oder Inhalt eines Textfelds, bei einem Fehler leer
  Declare.s ControlGetText(control.i)

  ; Text eines Eintrags von Liste oder ComboBox, bei einem Fehler leer
  Declare.s ListGetText(list.i, index.l)

  ; Text einer Zelle, bei einem Fehler leer
  Declare.s TableGetText(table.i, row.l, column.l)

  ; Zuletzt abgelegter Text, bei Dateien ihre vollen Pfade, getrennt durch Chr(10); leer, wenn noch nichts abgelegt wurde
  Declare.s DropText()
EndDeclareModule

Module AUI
  EnableExplicit

  ; Diese Funktionen stehen nur hier, in AsmUI_Svg.pbi und in AsmUI_Chart.pbi, die meisten arbeiten mit Zeigern
  Import #PB_Compiler_FilePath + "asmui.obj"
    ErrorSet.l(code.l) As "AUI_ErrorSet"
    PictureCreate.i(width.f, height.f) As "AUI_PictureCreate"
    PictureAdd.l(picture.i, shape.i) As "AUI_PictureAdd"
    OutlineCreate.i(family.s, size.f, weight.l, italic.l, spacing.f, text.s) As "AUI_OutlineCreate"
    OutlineFree.l(outline.i) As "AUI_OutlineFree"
    OutlineFamily.l(family.s) As "AUI_OutlineFamily"
    BoardCreate.i(view.i, width.l, height.l, picture.i) As "AUI_BoardCreate"
    BoardAdd.l(board.i, control.i, x.l, y.l, width.l, height.l, edges.l) As "AUI_BoardAdd"
    BoardName.l(board.i, control.i, key.s) As "AUI_BoardName"
    BoardFind.i(board.i, key.s) As "AUI_BoardFind"
    BoardSize.l(board.i, axis.l) As "AUI_BoardSize"
    BoardText.i(view.i, text.s) As "AUI_BoardText"
    BoardTextWidth.l(view.i, text.s) As "AUI_BoardTextWidth"
    ControlTextPointer.i(control.i) As "AUI_ControlTextPointer"
    CustomKeep.l(control.i, on.l) As "AUI_CustomKeep"
    CustomPost.l(control.i, type.l) As "AUI_CustomPost"
    ListTextPointer.i(list.i, index.l) As "AUI_ListTextPointer"
    TableTextPointer.i(table.i, row.l, column.l) As "AUI_TableTextPointer"
    EventConnect.l(callback.i) As "AUI_EventConnect"
    DropTextPointer.i() As "AUI_DropTextPointer"
  EndImport

  ; Läuft im UI-Thread, wenn ein Control etwas meldet. parent ist das Fenster oder der Container,
  ; in dem die View liegt; EventWindow() liefert die Nummer des Fensters oder -1.
  Procedure Post(parent, type.l, handle)
    Protected root = GetAncestor_(parent, #GA_ROOT), window = GetProp_(root, "PB_WindowID") - 1
    PostEvent(#Event, window, 0, #PB_EventType_FirstCustomValue + type, handle)
  EndProcedure

  Procedure.s ControlGetText(control.i)
    Protected *text = ControlTextPointer(control)
    If *text = 0 : ProcedureReturn "" : EndIf
    ProcedureReturn PeekS(*text)
  EndProcedure

  Procedure.s ListGetText(list.i, index.l)
    Protected *text = ListTextPointer(list, index)
    If *text = 0 : ProcedureReturn "" : EndIf
    ProcedureReturn PeekS(*text)
  EndProcedure

  Procedure.s TableGetText(table.i, row.l, column.l)
    Protected *text = TableTextPointer(table, row, column)
    If *text = 0 : ProcedureReturn "" : EndIf
    ProcedureReturn PeekS(*text)
  EndProcedure

  Procedure.s DropText()
    Protected *text = DropTextPointer()
    If *text = 0 : ProcedureReturn "" : EndIf
    ProcedureReturn PeekS(*text)
  EndProcedure

  EventConnect(@Post())
EndModule
