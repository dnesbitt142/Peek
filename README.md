# Peek

**A process monitor for PC/GEOS Ensemble.**

Peek provides a graphical view of the applications, processes, libraries, drivers, memory blocks and handles in a running PC/GEOS system. It is designed for memory-constrained DOS-based systems and uses native GEOS controls, without requiring SWAT or a modified kernel. This tool was developed with ChatGPT.

**Current release:** 0.10.6.1 (22 December 2026)

## Features

- **Applications and Processes:** Browse loaded GEOS geodes with live status, resident RAM, fixed RAM and handle counts. Sort by any column.
- **System resource summary:** Monitor used, fixed, available and total memory and handles, regardless of which main tab is selected.
- **Detailed inspection:** View geode identity, version, sampled activity, owned memory, peak and minimum usage, threads, resources and library dependencies.
- **Memory display:** Explore individual memory blocks in a table or graphical view, with horizontal and vertical graph layouts and observed block movements.
- **Application management:** Request a normal application quit, or optionally enable a more direct native detach request for eligible applications. Force Quit is disabled by default and includes a warning.
- **Native GEOS interface:** Resizable windows, keyboard navigation, native menus, sortable headers and colour and monochrome application icons.

## Designed for a small footprint

Peek is written in ESP assembly with a native GEOS user interface. It uses bounded data structures, a single refresh timer and shared code, while avoiding unnecessary allocations and persistent handles.

| Resource | Current release |
| --- | ---: |
| Normal executable | 28,690 bytes |
| Error-checking executable | 28,710 bytes |
| Fixed application data, including stack | 15,504 bytes |
| Native geode resources | 8 |
| Handles attributed to Peek in the startup test | 23 |

The 0.10.6.1 resource audit reduced fixed memory by 128 bytes compared with 0.10.6.0, while adding the system-wide summary without increasing the observed retained handle count. Actual resident memory and handle usage vary with native UI activity and resource loading.

## Requirements

- A compatible, stock **real-mode PC/GEOS Ensemble** installation.
- The matching Extended UI library (EXTUI.GEO or EXTUIEC.GEO), supplied with compatible Ensemble builds.
- A kernel providing GEOS protocol 654.012 or newer, including `MemGetSwapDriverInfo`.

Peek 0.10.6.1 has been tested with normal and error-checking builds of Ensemble 6.0 Alpha (BLD1743) under Basebox, with 640 KB conventional RAM and XMS, EMS and UMB disabled. Experimental protected-mode kernels have not been supported or verified by this release.

## Installation

1. Download the appropriate `.geo` file for your Ensemble installation:
   - peek.geo]— normal (NC) build.
   - peekec.geo — error-checking (EC) build.
2. Exit Ensemble before installing or replacing an existing copy of Peek.
3. Copy the selected file into your Ensemble `WORLD` directory or an application folder within it.
4. Restart Ensemble and launch Peek from the desktop or GeoManager.

Install only one build: both use the same permanent geode name. To uninstall, close Peek and remove its installed geode.

## Understanding Peek's statistics

Memory totals refer to the resident, usable GEOS-managed heap, not the computer's entire installed RAM or its swap backing. Fixed memory and fixed handles are subsets of their corresponding Used values. Independently rounded whole-KB figures may differ by 1 KB when added. Activity, peaks and minima indicate observed samples, not complete lifetime measurements; the process list includes loaded geodes that may not have their own execution threads.

Force Quit uses a native application detach request, not a hardware-level process kill, and cannot guarantee termination of a hung application. Use normal Quit whenever possible; force quitting may cause data loss or system instability.

## Building from source

Peek follows the standard PC/GEOS SDK directory structure. Merge the `Appl/Peek` and `Installed/Appl/Peek` directories into a configured PC/GEOS source checkout, using matching SDK tools and library definitions.

```sh
cd Installed/Appl/Peek
mkmf
pmake depend
pmake full
```

The build produces the normal and error-checking geodes. The full source checkout is required for the internal GEOS definitions used by Peek.

## German version

A German translation of Peek 0.10.6.1 lives in `Appl/Peek-DE` (with
`Installed/Appl/Peek-DE`), next to the unchanged English sources. All
user-visible texts are translated, with real umlauts and German hotkeys;
there are no functional changes, and the geode name and token are the
same, so only one Peek build may be installed in `WORLD` at a time.
See [README-DE.md](README-DE.md) for building and installation notes
in German.

## Licence

Peek's source code and test tools are released under the [Apache License, Version 2.0](Appl/Peek/LICENSE). External PC/GEOS components, SDK tools and libraries remain subject to their respective licences.
