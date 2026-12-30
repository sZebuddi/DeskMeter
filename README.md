# DeskMeter

Meters for the desktop, modelled on a set of Rainmeter skins, written in PureBasic with [AsmUI](https://github.com/deepbluemind74/AsmUI).
No Rainmeter, no Lua, and HWiNFO is not needed. Author: ZebnClaude

**[Download](https://github.com/sZebuddi/DeskMeter/releases/latest)** | **[Manual (PDF)](DeskMeter-Manual.pdf)**

**The look of the classic panels is the work of [SilverAzide](https://github.com/SilverAzide): they are modelled on [Gadgets](https://github.com/SilverAzide/Gadgets), the
Rainmeter suite that one of us has used for years.** If you use Rainmeter, get the original: it does far more, such as weather, calendar and battery. Thank you, SilverAzide!

![The nine classic panels](Pictures/Classic-Panels.png)

*The classic panels. All pictures show invented values.*

Nine classic panels: top programs by CPU, GPU, IO, RAM and VRAM, plus GPU, CPU, network and drives. Seven designs that replace or join them:
LCARS, Night Drive, Orbit, Poster, Reactor, Sunset Grid, and **Zeb Classic**, the classic panels as one design that can be changed. And **DeskMeterDesigner.exe**, to change them or draw your own.

![Zeb Classic](Pictures/Zeb-Classic.png)

![The designs](Pictures/Designs.png)

![LCARS](Pictures/LCARS.png)

*LCARS*

- **Move**: right button > **Unlock to move the panels**. All panels come to the front with a yellow frame; drag them with the left button, they
  snap to the screen edges and to the panels beside them. They always stay 5 pixels away from the edge. Hold Ctrl to move them without snapping. A panel that is mostly hidden by another one moves to a free place. Then **Lock the panels**.
- **Menu**: right button on a panel, or the icon beside the clock. Lock, interface, show or hide, designer, size, opacity, layer, standard positions, sensor check, exit.
- **Ping**: right button > **Ping address**, for example the server of your game, also with a port: `my.server.com:27015`. `off` switches it off.
  If the server does not answer a ping, DeskMeter times how long opening a TCP connection takes, shown as `9.7 ms (TCP)`; no data is sent. If that
  fails too, it shows the time to the router, marked `(router)`. It asks every few seconds, `www.google.com` unless you change it. A server that
  answers neither ping nor TCP cannot be timed.
- The settings are in `DeskMeter.ini` beside the program.
- The external IP is only looked up when you click the line; this asks api.ipify.org.

## Designs and the designer

- **Interface** in the menu shows the classic panels or one design. **Show or hide** switches each one on and off, so several can be on the desktop.
- **Design your own …** opens the designer with the design that is on the desktop. Use **Save as** first if you want to keep the original.

![The designer](Pictures/Designer.png)

- **Add**: click a tile on the left, or drag it onto the canvas. Text, LED digits, box, picture, bar, ring, dial, graph, all cores, programs, drives.
- **Change**: drag to move, drag the handles to resize. Everything snaps to the edges and centres; Ctrl switches that off, Shift keeps the proportions.
  Ctrl+click or a frame selects several, Alt+click the item below, arrows move by 1, Shift+arrows by 10. Wheel = zoom, space+drag = move the view.
- **Pictures**: drop PNG, JPEG or BMP files from the Explorer onto the canvas. They are copied to `Skins\images`. Right button > **Make it the background**
  puts one under everything. The canvas and every picture can be covered, contained, stretched or tiled, with opacity and round corners.
- **Values in text**: `CPU {cpu} %`, `{cpu.clock/1000:2} GHz` (divided by 1000, two decimals), `{time:%hh:%ii}`. The list is under **Insert a value**.
- **Transparent**: canvas colour `none` lets items float on the desktop.
- **Show on desktop** saves and shows it. After that the desktop follows every time you save.
- **JSON** shows the design as text. A design is one `.json` file in `Skins`, colours are `#RRGGBB` or `#RRGGBBAA`. To pass one on, add its pictures.

The designer works with invented values, so every gauge shows something; **Live values** switches to those of your PC.

## Where the values come from

| Value | Source | Administrator |
|---|---|---|
| Programs, CPU load, memory, page file | Windows (`NtQuerySystemInformation`) | no |
| GPU load and memory, also per program | Windows performance counters, like the Task Manager | no |
| GPU temperature, clock, fan | NVIDIA: `nvml.dll` of the driver. Others: `D3DKMTQueryAdapterInfo` | no |
| CPU clock, fastest core while it works | PawnIO, otherwise Windows | PawnIO: yes |
| CPU temperature | 1. PawnIO  2. HWiNFO64, if it runs with Shared Memory Support | PawnIO: yes |
| Network, drives | Windows | no |

**Menu > Sensor check** shows which source answers on your PC and saves it as `SensorCheck.txt`.

## CPU temperature with PawnIO

Windows lets only a driver read the sensor of a Ryzen. PawnIO is such a driver, signed and open source.

1. Install PawnIO (https://pawnio.eu).
2. `AMDFamily17.bin` has to be beside `DeskMeter.exe`; it is already here (release 0.2.12, LGPL 2.1, see `AMDFamily17-LICENSE.txt`). It comes from https://github.com/namazso/PawnIO.Modules/releases.
   Despite its name it is also right for newer Ryzen processors, such as the 5950X.
3. Start DeskMeter from a local drive, not from a network drive: programs with administrator rights often do not see those.
4. Menu > **Restart as administrator**.

Only AMD Ryzen is supported this way; for Intel use HWiNFO. DeskMeter only reads, it never writes to the hardware.

## Build

`.\Build.ps1` (PureBasic 6.50 x64). `DeskMeter.exe /test result.txt` runs the self-test, `/check file.txt` the sensor check,
`/shot folder` saves pictures of the panels. `HardwareTest.pb` prints all values in a console.

| File | Content |
|---|---|
| `DeskMeter.pb` | panels, menu, settings |
| `DeskMeterDesigner.pb` | the designer; `/test result.txt` runs its self-test, `/shot file.png "Orbit"` saves a picture of it |
| `Skin.pbi` | reads, writes and paints designs, for both programs |
| `Skins\` | the designs; `images\Make-Images.ps1` draws their pictures |
| `Hardware.pbi` | reads all values in a thread, usable in your own programs |
| `Net_Tools.pbi` | ping and name lookup |
| `Manual\` | the text of the manual; `Make-Manual.ps1` makes the PDF |
| `AsmUI\` | AsmUI 1.10.0, our copy of 1.9.0 with two more events; licence in the folder |

## Limits

- At most 40 designs with up to 500 items each.
- At most 64 processor threads. With several graphics cards, the one with the most memory is shown.
- Network drives are left out, because one that does not answer would block the program.
- A value the driver does not tell is shown as `n/a`.

## What has been tested

DeskMeter has run on two PCs so far: a Ryzen 9 5950X with a GeForce GTX 1080 Ti (Windows 10) and a virtual machine (Windows 11).
The designs and the designer have only been tested in the virtual machine. Intel processors and AMD or Intel graphics are untested; reports are welcome,
please add the text of **Menu > Sensor check**. The programs are not signed, so Windows may warn at the first start.

## Credits

- [SilverAzide](https://github.com/SilverAzide), whose [Gadgets](https://github.com/SilverAzide/Gadgets) for Rainmeter the classic panels and Zeb Classic follow in layout and colours. Gadgets is
  licensed under [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/). DeskMeter was written from pictures of the panels: it contains no files, code or images from Gadgets.
  DeskMeter is not made or endorsed by SilverAzide.
- SilverAzide names the [All CPU Meter](https://forum.rainmeter.net/viewtopic.php?f=27&t=18381) by james31231 and the Windows Sidebar gadgets of AddGadgets.com as the origin of these meters.
- The design LCARS follows the computer displays that Michael Okuda created for Star Trek. It is a fan design with our own drawing and no files from elsewhere, and is not made or endorsed by the owners of Star Trek.

## Licence

MIT, see `LICENSE`. Included from others:

- [AsmUI](https://github.com/deepbluemind74/AsmUI) by deepbluemind74, MIT, see `AsmUI\LICENSE.txt`. `asmui.obj` and `AsmUI.pbi` are a changed version, not the original.
- `AMDFamily17.bin`, unchanged from [PawnIO.Modules](https://github.com/namazso/PawnIO.Modules) release 0.2.12 by namazso, LGPL 2.1 or later, see `AMDFamily17-LICENSE.txt`; the source is there.