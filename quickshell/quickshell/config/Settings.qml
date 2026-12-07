pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// =============================================================================
// Settings — the single source of truth for every user-facing desktop option.
// =============================================================================
// Backed by ~/.config/quickshell/settings.json via FileView + JsonAdapter.
//
// HOW IT WORKS
//   Every `property` declared inside the JsonAdapter below is one key in that
//   JSON file. Quickshell keeps the two in sync automatically, in both
//   directions:
//
//     QML writes a property  -> adapterUpdated fires -> writeAdapter() saves
//     the file changes on disk -> fileChanged fires  -> reload() re-reads
//
//   The second direction is what keeps requirement "retain CLI power" honest:
//   editing settings.json in Neovim, or poking it from a shell script, updates
//   the running desktop live. The GUI is a front-end to this file, never the
//   only way in.
//
// WHY A NESTED JsonObject PER DOMAIN
//   Flat keys (`dockEnabled`, `dockSize`, `dockPosition`, ...) are what Lucid
//   does and its Prefs.qml is 36 KB of them. Grouping into JsonObject sections
//   keeps the file readable by hand, keeps names short, and means a whole
//   section can be reset by reassigning one object.
//
// WHY THE DEBOUNCE
//   Dragging a slider fires the property change on every frame. Without the
//   timer that would be ~120 file writes a second. The timer collapses a burst
//   into one write, 400 ms after the last change.
//
// ADDING A SETTING
//   Add the property to the right JsonObject with a sensible default. That is
//   all — the JSON key, the persistence and the live reload come for free. Do
//   NOT add a matching entry anywhere else; nothing needs to be kept in step.
//
// RESETTING
//   Delete ~/.config/quickshell/settings.json and reload the shell. Every
//   default below is re-applied and the file is written fresh.
// -----------------------------------------------------------------------------

Singleton {
    id: root

    // Convenience aliases so consumers read `Settings.features.dock` rather
    // than `Settings.adapter.features.dock`. Purely ergonomic.
    readonly property alias features: adapter.features
    readonly property alias appearance: adapter.appearance
    readonly property alias desktop: adapter.desktop
    readonly property alias dock: adapter.dock
    readonly property alias launcher: adapter.launcher
    readonly property alias osd: adapter.osd
    // `emoji` was the one section declared in the adapter below WITHOUT an
    // alias here, so `Settings.emoji` was undefined and every read of
    // `Settings.emoji.favourites` threw. There was no load-time error: the
    // picker rendered, favourites and recents silently never worked, and the
    // log filled with ~111 TypeErrors per open (isFavourite() runs per cell).
    //
    // ANY new JsonObject section MUST get a line here too. modules/settings
    // has no way to reach `adapter` otherwise -- it is an id inside the
    // FileView, not a property of this singleton.
    readonly property alias emoji: adapter.emoji
    readonly property alias visualizer: adapter.visualizer
    readonly property alias equalizer: adapter.equalizer
    readonly property alias wallpaper: adapter.wallpaper
    readonly property alias performance: adapter.performance
    readonly property alias cursor: adapter.cursor
    readonly property alias bar: adapter.bar

    // Every desktop visualizer style, in display order. One list, read by the
    // Super+D Media page, Settings > Visualizer and `visualizer next`.
    readonly property var visualizerStyles: [
        { id: "mirror", label: "Waveform" },
        { id: "bars",   label: "Bars" },
        { id: "center", label: "Center" },
        { id: "peaks",  label: "Peaks" },
        { id: "dots",   label: "Dots" },
        { id: "line",   label: "Lollipop" },
        { id: "ring",   label: "Ring" }
    ]
    // Window decoration and window-behaviour policy. `windows` is read by BOTH
    // halves of the desktop: modules/windowcontrols draws from it, and
    // services/WindowPolicy.qml pushes the two drag values into the
    // compositor's Lua state (see the header there for why a push rather than
    // a read).
    readonly property alias windows: adapter.windows
    readonly property alias lid: adapter.lid
    readonly property alias commands: adapter.commands

    // False until the first read finishes. UI that would otherwise flash its
    // defaults for a frame before the real values land should gate on this.
    readonly property bool loaded: file.loaded

    // ---------------------------------------------------------------------
    // Persistence
    // ---------------------------------------------------------------------

    FileView {
        id: file

        path: Quickshell.env("HOME") + "/.config/quickshell/settings.json"

        // Read the file during startup rather than asynchronously afterwards.
        // Without this the shell paints one frame at default values before the
        // saved ones arrive, which reads as a flicker on every login.
        preload: true

        // A missing settings.json is the normal first-run state, not a fault.
        // Without this every fresh install logs a scary read failure before
        // seeding the file a millisecond later.
        printErrors: false

        // First run, or the file was deleted to reset the desktop: write the
        // defaults out so the file exists to be edited by hand afterwards.
        // Every property in the adapter below already holds its default at
        // this point, so this is a straight dump rather than a merge.
        //
        // Only seed on "not found". A file that exists but failed to parse is
        // a different problem -- overwriting it would destroy settings the
        // user could otherwise recover by fixing a stray comma.
        onLoadFailed: function(error) {
            if (error === FileViewError.FileNotFound) {
                console.log("[settings] no settings.json, writing defaults");
                file.writeAdapter();
            } else {
                console.warn("[settings] could not read settings.json:",
                             FileViewError.toString(error),
                             "- running on defaults, file left untouched");
            }
        }

        // atomicWrites writes to a temporary file and renames over the target.
        // A crash or a full disk mid-write then leaves the old settings intact
        // instead of a truncated file the next login cannot parse.
        atomicWrites: true

        // Pick up edits made outside the GUI — `nvim settings.json`, a script,
        // a `just` recipe. This is the CLI half of the contract.
        watchChanges: true
        onFileChanged: file.reload()

        // Save whenever anything in the adapter changes, debounced below.
        onAdapterUpdated: writeDebounce.restart()

        adapter: JsonAdapter {
            id: adapter

            // =============================================================
            // features — the master switches (requirement: every major
            // component independently toggleable, and turning one off must
            // never break another).
            //
            // These are read by shell.qml, which wraps each component in a
            // Loader. `false` here means the component is never constructed:
            // no window, no timers, no service subscriptions, no cost.
            // =============================================================
            property JsonObject features: JsonObject {
                property bool dock: true
                property bool launcher: true
                // The tree launcher (modules/treelauncher), SUPER + SHIFT + R.
                // Separate from `launcher`: they are two different ways into
                // the same app list and either is useful without the other.
                property bool treeLauncher: true
                property bool overview: true      // workspace carousel, SUPER + SPACE
                property bool emoji: true         // emoji picker, SUPER + F2
                property bool osd: true
                property bool dashboard: true
                property bool widgets: true
                property bool controlCenter: true
                // The Wi-Fi radar (modules/network). Its own flag rather than
                // riding on controlCenter: it is a separate window, and the
                // Control Center's plain list still works with it off.
                property bool networkRadar: true
                // The left drawer (modules/drawer), on SUPER + D. Off sends
                // SUPER + D back to the dashboard.
                property bool drawer: true
                // Hovering the left / right screen edge peeks the drawer /
                // the Control Center (ui/EdgeTrigger.qml). Off leaves both on
                // their keys only.
                property bool edgePeek: true
                property bool settings: true

                // The Command Center (SUPER + SHIFT + K): a front-end for
                // ~/Justfile and the system CLI. Off means the panel is never
                // constructed, the keybind and the waybar button become
                // no-ops, and every command it fronts is still one `just`
                // away -- which is exactly why it shells out to `just` rather
                // than reimplementing anything.
                property bool commandCenter: true
                // OFF. hyprlock is the locker.
                //
                // This was on for one afternoon and the session died while
                // locked, which under ext-session-lock means the compositor
                // correctly keeps the screen locked and you need a TTY to get
                // back in. Two separate causes were found (see
                // modules/lock/Lock.qml), one of which is a collision with
                // hypridle that cannot be fixed from this file. Do not turn
                // this on without reading that header.
                property bool lockScreen: false
                property bool wallpaperManager: true
                property bool music: true
                property bool musicVisualizer: true
                property bool calendar: true
                // ON, and unlike every other flag here this one has a
                // consequence outside this process: Quickshell IS the
                // notification daemon now, and mako is no longer started in
                // ~/.config/hypr/autostart.lua. Setting this to false leaves
                // the machine with NO notification daemon at all until
                // `spawn("mako")` goes back there. See
                // services/Notifications.qml for the whole story.
                property bool notifications: true
            }

            // =============================================================
            // appearance — the design tokens. Appearance.qml derives every
            // measurement in the shell from these, so changing one value here
            // re-proportions the whole desktop rather than one widget.
            // =============================================================
            property JsonObject appearance: JsonObject {
                // Corner radius of a standard card, in logical px. Smaller
                // elements scale down from this in Appearance.qml.
                property int radius: 16

                // Base spacing unit. Padding and gaps are multiples of it.
                property int spacing: 12

                // Panel background opacity, 0..1. Anything below 1 only looks
                // right with the matching blur layer rule in
                // ~/.config/hypr/rules.lua — see the note there.
                property real opacity: 0.82

                // Whether to ask Hyprland to blur behind shell surfaces.
                // Blur is the compositor's most expensive effect, so this is
                // a real performance switch, not just a cosmetic one.
                property bool blur: true

                // Drop shadows under floating surfaces.
                property bool shadows: true

                // Pattern drawn on every card, by id from services/Textures.qml.
                // "none" draws nothing. Strength is 0..1.
                property string texture: "none"
                property real textureStrength: 0.4

                // Global animation speed multiplier. 0 disables motion
                // entirely (accessibility: prefers-reduced-motion), 1 is the
                // designed speed, 2 is half speed.
                property real motion: 1.0

                // Panels that hang from the bar (the clock's dashboard, the
                // notification center, the hover dropdowns) slide down out of
                // it when they open and back up when they close. Off = they
                // fade and scale in place, as before.
                property bool slideDropdowns: true

                // UI typeface. Inter is installed and is what the design was
                // drawn against; JetBrainsMono Nerd Font supplies the glyphs.
                property string font: "Inter"
                property string fontMono: "JetBrainsMono Nerd Font"

                // Type scale multiplier, for readability rather than zoom.
                property real fontScale: 1.0

                // "comfortable" | "compact". Compact tightens padding without
                // changing type size, for the external monitor.
                property string density: "comfortable"

                // Whether nvim follows a theme switch.
                //
                // THE ONLY SETTING IN THIS FILE THAT THE SHELL DOES NOT READ.
                // ~/.config/nvim/lua/config/theme.lua reads this key directly
                // and watches the file, so flipping it repaints every running
                // editor. The shell just owns the switch, because the settings
                // panel is where the rest of the theming lives.
                //
                // Off means stock tokyonight, which is what nvim looked like
                // before theme-switch gained an nvim target -- the undo, not a
                // second style.
                property bool nvimTheme: true
            }

            // =============================================================
            // desktop — what is drawn on the wallpaper itself, under every
            // window. Per-widget enablement lives here; per-widget geometry
            // lives in `widgetLayout`, keyed by widget id.
            // =============================================================
            property JsonObject desktop: JsonObject {
                // MIGRATION SOURCE ONLY, since the widget picker. These seven
                // were "one of each widget, on or off". The desktop is now a
                // list of placed widgets (`placed`, below), any number of
                // each, each with a style. On the first start after the
                // change, modules/widgets/Widgets.qml turns whichever of these
                // were on into `placed` entries -- reusing these same names as
                // their ids, so every widget keeps its saved position -- and
                // never reads them again. Kept so that migration has something
                // to read, and so an older checkout of the shell still starts.
                property bool clock: true
                property bool calendar: false
                property bool media: true
                property bool cpu: false
                property bool ram: false
                property bool battery: false
                property bool network: false

                // The audio visualizer is not a card on the desktop but its
                // own layer along the bottom edge, so it keeps its switch.
                property bool visualizer: true

                // The widgets on the desktop, in drawing order:
                //   [{ uid, type, variant }, ...]
                // `uid` keys widgetLayout and widgetScale. Null means "never
                // migrated" -- see the note above; an empty list means the
                // desktop was deliberately cleared. Written by the widget
                // picker (SUPER + SHIFT + G).
                property var placed: null

                // uid -> size multiplier (1 = the style's natural size). Kept
                // apart from `placed` on purpose: dragging the size slider
                // writes this map, and rewriting `placed` would rebuild every
                // widget on the desktop on every tick of the slider.
                property var widgetScale: ({})

                // Hide every desktop widget while a window is fullscreen, so a
                // video or a game never has a clock floating over it.
                property bool hideOnFullscreen: true

                // Snap widgets to a grid while dragging them.
                property bool snapToGrid: true
                property int gridSize: 8

                // id -> { x, y, w, h, monitor }. Written by the widget editor.
                // A var rather than typed properties because the set of
                // widgets is open-ended.
                property var widgetLayout: ({})
            }

            // =============================================================
            // emoji — the picker's memory. Favourites are pinned by hand
            // (right-click in the grid); recents fill themselves in.
            // =============================================================
            property JsonObject emoji: JsonObject {
                property list<string> favourites: []
                property list<string> recent: []
            }

            // =============================================================
            // dock
            // =============================================================
            property JsonObject dock: JsonObject {
                property string position: "bottom"   // bottom | left | right

                // Window classes the dock never shows, matched as substrings.
                // The scratchpads live here: they have their own keys and their
                // own special workspaces, so a dock tile would be a second,
                // worse way to reach something that is already one press away.
                property list<string> exclude: [
                    "com.scratchpad.kitty",
                    "com.yazi.kitty",
                    "hyprtodo",
                    "cinhimbnkkaeohfgghhklpknlkffjgod",   // YouTube Music PWA
                    "hnpfjngllnobngcgfapefoaidbinmjnm"    // WhatsApp Web PWA
                ]
                property int iconSize: 44
                property int spacing: 8

                // "always" | "auto" | "never" | "reserve".
                //
                //   auto     floats over your windows, slides away when unused,
                //            and comes back when the pointer reaches the bottom
                //            edge. While away it takes input on a 3 px strip and
                //            nothing else, so the rest of the screen is yours.
                //            The default, and the one that costs no screen.
                //
                //   always   floats over your windows and stays up. The dock's
                //            own rectangle permanently eats clicks aimed at
                //            whatever is underneath it. Fine on a big monitor,
                //            irritating on the laptop panel.
                //
                //   never    not drawn, takes no input at all.
                //
                //   reserve  the dock gets a permanent exclusive zone, so
                //            Hyprland tiles every window ABOVE it and nothing is
                //            ever underneath it to be blocked. Zero overlap and
                //            zero motion, at the cost of that strip of height
                //            forever. Flip to this if you would rather spend the
                //            pixels than think about the dock at all.
                //
                // See the header of modules/dock/Dock.qml for why "auto" is the
                // default rather than "reserve".
                property string visibility: "auto"

                // Icon magnification on hover. Disable on battery if it ever
                // costs measurably; it is a transform, so it should not.
                property bool magnify: true
                property real magnifyScale: 1.35

                // Show windows from every workspace, or only the current one.
                property bool allWorkspaces: false

                // Desktop-entry ids, in order. Empty = pinned section hidden.
                //
                // NOTE: these are entry ids, WITHOUT the ".desktop" suffix --
                // DesktopEntries.byId("google-chrome.desktop") returns null
                // while byId("google-chrome") works. The dock accepts either
                // form (see Dock.lookup) because the suffix is what everyone
                // types, but the canonical form is the bare id.
                property var pinned: ["kitty", "google-chrome", "brave-browser", "code", "org.gnome.Nautilus"]
            }

            // =============================================================
            // launcher
            // =============================================================
            property JsonObject launcher: JsonObject {
                property int width: 640
                property int maxResults: 8
                property bool searchFiles: false     // needs fd; off by default
                property bool showPowerActions: true
                property bool showSettings: true
                property bool showClipboard: true

                // Desktop-entry ids, most recently launched first. Persisted so
                // the ordering survives a restart -- a launcher that forgets
                // what you use is barely better than an alphabetical list.
                property var recent: []
            }

            // =============================================================
            // osd — the volume / brightness / mic / media indicator
            // =============================================================
            property JsonObject osd: JsonObject {
                property string position: "bottom"   // top | bottom | left | right
                property int timeout: 1600           // ms on screen after the last change
                property bool showMedia: true
                property bool showVolume: true
                property bool showBrightness: true
                property bool showMic: true
            }

            // =============================================================
            // equalizer — the system-wide 10-band EQ (services/Equalizer.qml),
            // set from the drawer's Media page. Off by default: when it is
            // off, no filter process exists at all.
            //   gains   dB per band, 31 Hz .. 16 kHz, each -12 .. +12
            //   preset  the preset last applied, or "Custom" after a band
            //           was moved by hand
            // =============================================================
            property JsonObject equalizer: JsonObject {
                property bool enabled: false
                property string preset: "Flat"
                property var gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
            }

            // =============================================================
            // visualizer — the audio-reactive bars.
            //
            // See services/Cava.qml for how these are enforced. The important
            // one is `gateOnPlayback`: with it on, no cava process exists at
            // all while the machine is silent.
            // =============================================================
            property JsonObject visualizer: JsonObject {
                // Band count. Higher is smoother-looking and linearly more
                // expensive in both cava and the renderer. 48 was chosen by
                // measurement; see the benchmark note in services/Cava.qml.
                // 160 for the mirror style: it is a waveform, and a waveform
                // needs enough columns to read as one rather than as a row of
                // blocks. The Canvas renderer makes the count cheap -- see the
                // benchmark note in modules/visualizer/Visualizer.qml.
                // 160 thin columns: enough to read as a waveform rather than
                // as a row of blocks. Affordable because the renderer draws
                // them as one path of roundedRects -- see the benchmark note in
                // modules/visualizer/Visualizer.qml.
                property int bands: 160

                // 45 rather than 60. Measured on this machine across both
                // monitors: 60 Hz costs 3.9 % CPU, 30 Hz costs 2.3 %, and with
                // the fall-smoothing below already applied the difference
                // between 45 and 60 is not visible. Dropped to 30 on battery by
                // config/Performance.qml.
                // 60 again. The Canvas renderer was the bottleneck, not the
                // frame rate -- once the mirror path stopped drawing hand-rolled
                // bezier curves (see modules/visualizer/Visualizer.qml) 60 fps
                // became affordable, and 45 was visibly choppy on a 120 Hz
                // panel. config/Performance.qml still drops it to 30 on battery.
                property int framerate: 60
                // Gain trim applied AFTER the perceptual curve in
                // services/Cava.qml. 1.0 is the calibrated default; raise it
                // for quiet material.
                property real sensitivity: 1.0
                property real smoothing: 0.78        // fall rate; 0 = instant drop
                property real noiseReduction: 60     // cava's own smoothing, 0..100

                // Total band height. For "mirror" this is the full span, half
                // above the centre line and half below.
                property int height: 150
                property real barOpacity: 0.55
                property int barWidth: 0             // 0 = derive from bands + width
                // Thin bars with a wide gap is what makes it read as a
                // waveform rather than a bar chart. With barWidth 0 the width
                // is derived from the output, so this gap is what actually
                // controls the thinness.
                property int barGap: 5
                property int radius: 3               // rounded bar tops

                // Only run cava while audio is actually playing. This is the
                // single biggest battery win in the whole shell.
                property bool gateOnPlayback: true

                // Only draw while at least one monitor is actually showing its
                // wallpaper. The visualizer lives below every window, so on a
                // workspace with one tiled window on it nothing is visible and
                // the work is wasted -- this is what keeps it at 0.12 % most of
                // the time. Turn it off only if you would rather it kept
                // running behind windows.
                property bool onlyWhenVisible: true

                // Seconds of silence before the cava process is stopped.
                property int idleTimeout: 5

                // "mirror" is a waveform about a centre line, thin rounded
                // pills growing up and down, with a dashed line left at rest.
                // "bars" is the classic spectrum growing out of the bottom edge.
                property string style: "mirror"

                // How far the band floats above the bottom edge, for "mirror".
                // Ignored by "bars", which must touch the edge it grows from.
                property int offset: 280

                // Radius of the circle the "ring" style stands its bars on.
                property int ringRadius: 220
            }

            // =============================================================
            // cursor — theme, size, and the pointer effects.
            //
            // The theme is applied live with `hyprctl setcursor` and gsettings
            // (services/CursorTheme.qml), and written to
            // ~/.config/hypr/cursor.lua so the next login starts with it.
            // The effects (modules/cursorfx) need the pointer position, which
            // comes from the qs-pointer Hyprland plugin (services/Pointer.qml);
            // without the plugin they simply stay off.
            // =============================================================
            property JsonObject bar: JsonObject {
                // Hovering the bar's media pill, clock or bell drops its panel
                // (services/BarHover.qml). Needs the qs-pointer plugin.
                property bool hover: true

                // Where the pills are, in logical px. These must match
                // ~/.config/waybar: margin-top + the pill inset (top), the bar
                // height (height), margin-right (right), and the fixed pill
                // widths set by min-width + padding in style.css.
                property int top: 8
                property int height: 38
                property int right: 14
                property int gap: 6
                property int mediaWidth: 170
                property int clockWidth: 170
                property int bellWidth: 50
            }

            property JsonObject cursor: JsonObject {
                // Directory name under an icons dir; "" = leave the login
                // default (XCURSOR_THEME in autostart.lua) alone.
                property string theme: ""
                // What the Circle toggle goes back to (the theme in use when
                // it was switched on).
                property string normalTheme: ""
                property int size: 24
                // Fluent and Circle: how fast it morphs / pulses -- "fast",
                // "normal" or "slow" -- and whether it reacts to a click.
                property string speed: "normal"
                property bool press: true
                // Hide the pointer after this many idle seconds; 0 = never.
                property int hideAfter: 0

                // "off" | "comet" | "dots" | "sparks"
                property string trail: "off"
                // 0..1, how long the trail hangs behind the pointer.
                property real trailLength: 0.5
                // "off" | "ripple" | "pop" | "burst"
                property string click: "off"
                // Ring visualizer round the pointer while music plays.
                property bool ring: false
                // "bars" | "dots" | "wave"
                property string ringStyle: "bars"
                property int ringRadius: 26
                // "accent" | "text" | "white" -- what colour the effects use.
                property string color: "accent"
            }

            // =============================================================
            // wallpaper
            //
            // hyprpaper remains the daemon that draws it and
            // ~/.config/hypr/wallpaper.conf remains the single source of truth
            // for the path. This section only records preferences about how
            // the picker behaves.
            // =============================================================
            property JsonObject wallpaper: JsonObject {
                property string directory: Quickshell.env("HOME") + "/media/pictures/wallpapers"
                property bool perMonitor: false
                property bool random: false
                property int randomInterval: 30      // minutes, 0 = off

                // Derive the desktop accent colours from the wallpaper and
                // feed them through theme-switch. See services/Theme.qml.
                property bool deriveAccents: false
            }

            // =============================================================
            // performance — the profile, plus the automatic behaviours it
            // implies. Performance.qml turns these into the live switches the
            // rest of the shell reads.
            // =============================================================
            property JsonObject performance: JsonObject {
                // "saver" | "balanced" | "visual"
                property string profile: "balanced"

                // Drop to the saver profile automatically when the laptop is
                // unplugged. Overridden by an explicit profile change.
                property bool autoSaverOnBattery: true

                // Keep the audio visualizer running on battery, at the reduced
                // frame rate and band count rather than not at all. Choosing
                // the saver profile by hand still switches it off.
                property bool visualizerOnBattery: true

                // Suspend expensive shell effects while a window is
                // fullscreen. Distinct from desktop.hideOnFullscreen: this one
                // stops work, that one only hides pixels.
                property bool gameMode: true

                // In Battery Saver, stop every animation: the shell's own
                // (motion goes to 0, not just slower) and Hyprland's window
                // and workspace animations. Cursor effects also stop.
                property bool saverStopsAnimations: true
            }

            // =============================================================
            // windows — per-window decoration, and the mouse policy for
            // turning a tiled window into a floating one.
            //
            // TWO CONSUMERS, TWO DIFFERENT ROUTES. This matters:
            //
            //   The `controls*` keys are read directly by
            //   modules/windowcontrols/WindowControls.qml, in this process.
            //   Nothing else needs to know about them.
            //
            //   `dragToFloat` and `floatScale` are consumed by a KEYBIND, in
            //   the compositor's Lua state (~/.config/hypr/windows.lua). A
            //   mouse-press handler cannot afford to read a JSON file, so
            //   services/WindowPolicy.qml PUSHES these two into that Lua state
            //   with `hyprctl eval` whenever they change. settings.json stays
            //   the single source of truth; windows.lua carries matching
            //   defaults so the gesture keeps working with this shell dead.
            // =============================================================
            property JsonObject windows: JsonObject {
                // The macOS-style control cluster on the active window.
                //
                // Hyprland has no server-side titlebars, so this is a
                // layer-shell overlay rather than a decoration -- see the
                // header of modules/windowcontrols/WindowControls.qml for what
                // that does and does not buy. `false` here means the whole
                // component is never constructed: no surface, no timer, no
                // subscription.
                property bool controls: true

                // Show the cluster on floating windows as well as tiled ones.
                // Off is a reasonable taste: a floating window is usually
                // something you summoned and will dismiss with the same key.
                property bool controlsOnFloating: true

                // Which corner. Only "top-right" is implemented -- the whole
                // point of the feature is that the controls are NOT on the
                // macOS left -- but the key exists so the choice is recorded
                // in the file rather than buried in QML.
                property string controlsPosition: "top-right"

                // Diameter of one dot, logical px. 12 matches macOS closely at
                // this scale; below ~9 they stop being clickable.
                property int controlsSize: 12

                // Distance from the window's top-right corner, logical px.
                // Raise it if an application's own close button sits there.
                property int controlsInset: 8

                // Window classes the cluster never appears on, matched as
                // substrings of the app_id.
                //
                // The scratchpads are here because they are summoned panels
                // with their own toggle key -- a close button on the SUPER+`
                // terminal would kill the pre-spawned instance that exists to
                // make that key instant. hyprland-share-picker is here because
                // it is a PERMISSION PROMPT: overlaying anything clickable on
                // a "which window am I about to share" dialog is exactly the
                // wrong place to be approximate.
                property list<string> controlsExclude: [
                    "com.scratchpad.kitty",
                    "com.yazi.kitty",
                    "hyprtodo",
                    "hyprland-share-picker"
                ]

                // SUPER + left-drag on a TILED window pops it out to floating
                // and hands it straight to the pointer. Off restores the plain
                // Hyprland behaviour (drag-to-swap-tiles) on that gesture.
                //
                // Either way SUPER + SHIFT + left-drag stays the tile swap and
                // SUPER + right-drag stays the resize, so nothing is lost.
                property bool dragToFloat: true

                // Target size of a popped-out window, as a fraction of its
                // monitor's logical size. It is never enlarged -- a window
                // already smaller than this keeps its size -- so this is a
                // ceiling, not a target.
                property real floatScale: 0.55
            }

            // =============================================================
            // lid — what closing the laptop lid does.
            //
            // Read by ~/.config/hypr/scripts/lid.sh with jq, on each lid
            // event. No push and no reload: the keybind that fires the script
            // is registered once by ~/.config/hypr/lid.lua and the POLICY is
            // decided per event, so toggling any of these takes effect on the
            // very next lid close.
            //
            // logind is deliberately NOT part of this. Its three
            // HandleLidSwitch* keys are all `ignore` in
            // /etc/systemd/logind.conf.d/10-lid-ignore.conf, which is what
            // stops it suspending the machine out from under a build -- and
            // that is also why the lid currently does nothing at all. The
            // display and camera policy that `ignore` leaves undone is what
            // lives here.
            // =============================================================
            property JsonObject lid: JsonObject {
                // Master switch. Off means the script returns immediately and
                // the lid goes back to doing nothing, exactly as today.
                property bool enabled: true

                // Lid closed WITH an external monitor attached: keep the
                // session running on the external. This is the case the whole
                // feature exists for, so turning it off is only useful for
                // proving what the script is responsible for.
                property bool keepSessionOnExternal: true

                // Stop the internal panel rendering when the lid is shut.
                //
                // The MECHANISM is chosen by the script, not here, because the
                // safe one differs per case: with an external monitor present
                // the internal output is disabled outright; with no external
                // it is only DPMS-blanked, because disabling the last
                // remaining output is how you lose a session. See lid.sh.
                property bool disableInternal: true

                // Lid closed with NO external monitor: lock the session, the
                // way a closed laptop should be. Goes through
                // ~/.local/bin/lock-session like every other lock path, so it
                // cannot stack a second locker on a live one.
                property bool lockOnClose: true

                // Deauthorize the internal camera's USB device while the lid
                // is shut, and authorize it again when the lid opens. Needs
                // the one-time root helper installed -- see
                // ~/.config/hypr/scripts/install-camera-guard.sh. Without it
                // this is a no-op that logs and carries on.
                property bool disableCamera: true
            }

            // =============================================================
            // commands — the Command Center's own state.  SUPER + SHIFT + K
            //
            // Read by modules/commandcenter/CommandRunner.qml. None of it is
            // a setting in the Settings-window sense: it is what the user has
            // arranged, and it is here rather than in a file of its own for
            // the same reason the dock's pins are -- one watched, atomically
            // written, hand-editable JSON document per desktop, not one per
            // component.
            //
            // Everything here is a list of command or category IDs from
            // modules/commandcenter/CommandRegistry.qml, and every read of it
            // is reconciled against that registry. An ID that no longer
            // exists is skipped rather than rendered as a dead row, so
            // renaming a command cannot corrupt this and editing it by hand
            // cannot either.
            // =============================================================
            property JsonObject commands: JsonObject {
                // Quick Actions, in the order they are shown. Hand-ordered by
                // drag-and-drop, so the order is data, not a sort.
                //
                // The default is the eight things most likely to be wanted
                // from a cold start of a desktop that has never had this
                // panel: the theme, the two cheap toggles, the two reloads,
                // the phone, and the way out to Wi-Fi.
                // Night light is deliberately NOT one of these, despite being
                // the obvious candidate: this machine's compositor runs with
                // AQ_NO_ATOMIC=1 (legacy DRM), which cannot apply gamma at
                // all, so the tile would sit in a prime slot permanently
                // greyed out. It is still in the registry under Appearance,
                // where its status row explains why -- which is more useful
                // than hiding it, and it starts working the day that changes.
                property var favourites: [
                    "theme",
                    "theme-auto",
                    "dnd",
                    "open-controlcenter",
                    "hypr-reload",
                    "qs-reload",
                    "phone-ring",
                    "wallpaper-random"
                ]

                // Most recently run, most recent first. Also the ranking
                // search uses within a match tier.
                property var recent: []

                // Category card order on the home page. Empty means registry
                // order; drag-and-drop writes the ids here.
                property var order: []

                // Show the equivalent terminal command under each row.
                //
                // OFF by default. It was on, and a fourth line of text per row
                // is what turned the list into a wall -- see the density note
                // at the top of modules/commandcenter/CmdRow.qml. The command
                // is still in the confirmation sheet and the output view,
                // which is where it is actually wanted, and the eye button in
                // the panel header turns it back on for when you are learning
                // which recipe a row fronts.
                property bool showCli: false
            }
        }
    }

    // Collapse a burst of property changes into one write. 400 ms is long
    // enough to cover a slider drag and short enough that a settings change
    // followed immediately by a crash is not lost.
    Timer {
        id: writeDebounce

        interval: 400
        onTriggered: file.writeAdapter()
    }

    // ---------------------------------------------------------------------
    // Helpers
    // ---------------------------------------------------------------------

    // Force an immediate save, skipping the debounce. Call before anything
    // that ends the process -- logout, shell restart -- so a change made in
    // the last 400 ms still lands.
    function flush() {
        writeDebounce.stop();
        file.writeAdapter();
    }

    // Read one widget's saved geometry, falling back to the supplied default.
    // Returns a copy, so a caller mutating the result cannot corrupt the
    // stored layout in place (a var property does not notice in-place edits,
    // which would silently desync the file from the UI).
    function widgetGeometry(id, fallback) {
        const layout = adapter.desktop.widgetLayout;
        if (layout && layout[id])
            return JSON.parse(JSON.stringify(layout[id]));
        return fallback;
    }

    // Write one widget's geometry back. Rebuilds the whole object because a
    // `var` property only emits its change signal on assignment, never on an
    // in-place mutation -- the same reason Lucid's Cava rebuilds its demands
    // map rather than editing it.
    function setWidgetGeometry(id, geometry) {
        const next = {};
        const layout = adapter.desktop.widgetLayout || {};
        for (const key in layout) next[key] = layout[key];
        next[id] = geometry;
        adapter.desktop.widgetLayout = next;
    }
}
