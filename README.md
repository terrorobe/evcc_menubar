# EVCC MenuBar

A macOS menubar app for monitoring your evcc energy management system.

## Features

- Real-time display of energy flows in the menubar
- Configurable display options
- Smart formatting (hide zero values, remove .0 decimals)
- Auto-refresh with configurable interval
- Detailed energy flow breakdown in dropdown menu

## Menubar Display Format

```
☀️2.4 🔋↑51%/0.7 🏠1.4 🚗0.0 🔌0.3
```

- ☀️ = Solar/PV production (kW)
- 🔋 = Battery (↑charging/↓discharging) with SoC% and power (kW)
- 🏠 = House consumption (kW)
- 🚗 = EV charging/loadpoints (kW)
- 🔌 = Grid power (positive=export, negative=import)

## Building

```bash
swift build
```

## Running

```bash
.build/debug/EVCCMenuBar
```

Or build a release version:

```bash
swift build -c release
cp .build/release/EVCCMenuBar /Applications/
```

## Configuration

Click on the menubar icon and select "Preferences..." to configure:
- Which values to display
- Hide zero values
- Remove .0 decimals
- API endpoint (default: http://192.168.180.5:7070/api/state)
- Update interval