import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs

// =============================================================================
// TreeLauncher — the launcher as a radix trie.  SUPER + SHIFT + R
// =============================================================================
// A ring on the left edge is the empty query. Branches fan out of it, one per
// distinct next letter; each branch is labelled with the letters IT consumes,
// so following "b" -> "rave" spells the thing you are reaching for. Branches
// that end in one app are drawn as that app. Branches that still hold several
// are drawn as a node with a count and two of its icons, and open when you
// type far enough to pick them.
//
// Typing does not filter a list: it walks the trunk. The letters you have
// typed are drawn along the trunk with a dot each, and the tree to the right
// of them is everything still reachable.
//
// WHY THIS IS NOT ui/Panel.qml
//   Panel's whole shape is a Card: a fixed-width rounded surface, inset by
//   screenMargin, with a ground colour, a border and a shadow. This draws on
//   the bare output, edge to edge, with nothing behind it but a scrim. Bending
//   Panel into that would mean a "no really, no card" flag on the component
//   that ten other panels depend on, to save the ~50 lines of layer-shell
//   boilerplate below. The boilerplate is copied from Panel deliberately and
//   kept minimal; if you change focus or grab behaviour there, look here too.
//
// WHY THE LAYOUT IS BUILT IN JS INTO FLAT ARRAYS
//   A recursive QML delegate tree would rebuild and re-measure itself on every
//   keystroke, and the edges need to know both endpoints' final positions --
//   which a delegate cannot see until after its parent has laid out. So the
//   whole thing is computed in one pass into `layout` (rows, stems, edges)
//   and drawn by three flat Repeaters. One binding re-runs per keystroke.
//
// MATCHING
//   services/AppSearch.qml, the same ranking and the same recent list as the
//   grid launcher on modules/launcher. AppSearch.suffix() decides which part
//   of an entry a branch is keyed on, so a keyword hit ("br" finding Chrome
//   through "browser") hangs off the trunk at "owser" rather than vanishing.
// =============================================================================

Scope {
    id: root

    // --- the bit Shell.register and the IPC handler talk to ------------------
    property bool open: false
    // Shell.open/toggle write these on every panel it knows about.
    property bool peek: false
    property real hangX: -1

    function show() { root.open = true; }
    function hide() { root.open = false; }
    function toggle() { root.open = !root.open; }

    Component.onCompleted: Shell.register("tree", root);
    Component.onDestruction: Shell.unregister("tree");

    // --- state --------------------------------------------------------------
    property string query: ""
    // Desktop-entry id of the app the tree is pointing at. An id rather than
    // an index: the row under the cursor must survive the tree being rebuilt
    // under it, and after a keystroke index 3 is a different app.
    property string selectedId: ""

    readonly property var results: root.open ? AppSearch.search(root.query, 0) : []

    // The height of the surface the tree is drawn on, written by the window
    // below. The layout needs it: how many branches are worth drawing is a
    // question about the output, and a tree built taller than the screen can
    // only ever be scrolled, never read.
    property real viewHeight: 1000

    readonly property var selected: {
        for (const e of root.results) if (e.id === root.selectedId) return e;
        return root.results.length > 0 ? root.results[0] : null;
    }

    // Keep the pointer on something real as the tree changes under it.
    onResultsChanged: if (root.selected) root.selectedId = root.selected.id

    onOpenChanged: {
        if (root.open) {
            root.query = "";
            root.selectedId = "";
            lifetime.stop();
            loader.activeAsync = true;
        } else {
            root.peek = false;
            lifetime.restart();
        }
    }

    function launch(entry) {
        if (!entry) return;
        root.hide();
        AppSearch.launch(entry);
    }

    // Esc clears a query before it closes, so a mistyped branch costs one key
    // rather than a reopen.
    function clearOrClose() {
        if (root.query !== "") root.query = "";
        else root.hide();
    }

    // Step through the visible app rows in the order they are drawn.
    function step(delta) {
        const apps = root.layout.order;
        if (apps.length === 0) return;
        let i = apps.indexOf(root.selectedId);
        if (i === -1) i = 0;
        else i = Math.max(0, Math.min(apps.length - 1, i + delta));
        root.selectedId = apps[i];
    }

    // =========================================================================
    // Layout
    // =========================================================================
    // Geometry, in logical pixels. The tree is drawn from the left edge, so
    // these are absolute rather than proportional: a 4K output should get a
    // bigger tree, not the same tree stretched.
    readonly property real rootX: 130
    readonly property real charStep: 26       // one typed letter along the trunk
    readonly property real colStep: 220       // one level of the tree
    readonly property real rowHeight: 46
    readonly property real selectedRowHeight: 106
    // Above this many reachable apps the tree stops opening every branch and
    // opens only the one under the cursor -- otherwise an empty query draws
    // three hundred rows nobody can read. Both states are wanted: a narrow
    // query should show its whole shape at once.
    readonly property int expandBudget: 16
    // Room left for the hint line and the bar.
    readonly property real rowBudget: root.viewHeight - 170

    // Builds the char trie, decides what opens, and places everything.
    //
    // Two passes over the visible nodes, not one, because the column every app
    // row sits in is `trunkX + depth_of_the_deepest_visible_branch * colStep`
    // and nothing knows that depth until the first pass has finished. Pass one
    // builds a display tree and assigns y; pass two assigns x and emits the
    // edges. Both are over the ~40 nodes actually drawn, not over the trie.
    //
    // Returns { trunkX, leafX, rows, stems, edges, order, height }:
    //   rows   app rows and collapsed group nodes, in draw order
    //   stems  interior junctions (the dot a branch splits at)
    //   edges  { x1, y1, x2, y2, label, lit } — every line drawn
    //   order  entry ids of the app rows, top to bottom, for the arrow keys
    readonly property var layout: {
        const q = root.query.toLowerCase();
        const entries = root.results;
        const selId = root.selected ? root.selected.id : "";

        // --- char trie ------------------------------------------------------
        const node = () => ({ kids: {}, keys: [], apps: [], leaves: [] });
        const trie = node();
        for (const e of entries) {
            const key = AppSearch.suffix(e, q);
            let n = trie;
            n.apps.push(e);
            for (let i = 0; i < key.length; i++) {
                const c = key.charAt(i);
                if (!n.kids[c]) { n.kids[c] = node(); n.keys.push(c); }
                n = n.kids[c];
                n.apps.push(e);
            }
            n.leaves.push(e);
        }

        // Follow a single-child, no-app chain down, gathering its letters, so
        // b-l-u-e-t-o-o-t-h is one branch labelled "luetooth" rather than nine
        // nodes holding one letter each.
        const compress = (n, label) => {
            while (n.keys.length === 1 && n.leaves.length === 0) {
                const c = n.keys[0];
                label += c;
                n = n.kids[c];
            }
            return { n: n, label: label };
        };

        const holds = (n, id) => n.apps.some(e => e.id === id);
        // Few enough to read at once: open every branch. Otherwise only the
        // branch the cursor is in opens, and the rest stay as counts -- an
        // empty query reaches every app installed, and three hundred rows is
        // not a tree, it is a wall.
        const openAll = trie.apps.length <= root.expandBudget;

        const order = [];
        let y = 0;
        let maxDepth = 1;

        // How many branches may leave the trunk at all. An empty query reaches
        // every app installed, which is one branch per letter plus whichever
        // one is open -- taller than any screen, so the top of the tree sat at
        // the middle of the output and the rest of it fell off the bottom. A
        // window of branches around the selected one fits, and slides as the
        // selection moves, so the tree is always centred and always whole.
        // Six rows are held back: the branch that opens spends its one row on
        // however many apps are under it, and the selected row is taller than
        // the rest. That is a guess, not a guarantee -- a branch holding
        // twenty apps still overflows -- which is why the view clamps on top
        // of this rather than trusting it.
        const maxTrunk = Math.max(4, Math.floor(root.rowBudget / root.rowHeight) - 6);

        // --- pass 1: shape and y ---------------------------------------------
        const build = (n, depth, onPath) => {
            const out = [];

            let keys = n.keys.slice().sort();
            if (depth === 0 && keys.length > maxTrunk) {
                let at = 0;
                for (let i = 0; i < keys.length; i++) {
                    if (holds(compress(n.kids[keys[i]], keys[i]).n, selId)) { at = i; break; }
                }
                const from = Math.max(0, Math.min(keys.length - maxTrunk,
                                                  at - Math.floor(maxTrunk / 2)));
                keys = keys.slice(from, from + maxTrunk);
            }

            const app = (e, label, d) => {
                const sel = e.id === selId;
                const h = sel ? root.selectedRowHeight : root.rowHeight;
                const row = { kind: "app", app: e, label: label, depth: d,
                              y: y + h / 2, lit: sel, selected: sel };
                y += h;
                maxDepth = Math.max(maxDepth, d);
                order.push(e.id);
                return row;
            };

            // A node can be an app AND a branch ("Code" beside "Code - OSS").
            // Its own apps come first, then the branches under it.
            for (const e of n.leaves) out.push(app(e, "", depth));

            for (const c of keys) {
                const branch = compress(n.kids[c], c);
                const b = branch.n;
                const lit = holds(b, selId);
                const label = branch.label.replace(/ /g, "·");

                if (b.apps.length === 1 && b.leaves.length === 1) {
                    out.push(app(b.leaves[0], label, depth + 1));
                } else if (openAll || (onPath && lit)) {
                    const kids = build(b, depth + 1, onPath && lit);
                    out.push({ kind: "stem", label: label, depth: depth + 1,
                               y: (kids[0].y + kids[kids.length - 1].y) / 2,
                               lit: lit, children: kids });
                } else {
                    out.push({ kind: "group", apps: b.apps, label: label,
                               depth: depth + 1, y: y + root.rowHeight / 2,
                               lit: lit, selected: false });
                    y += root.rowHeight;
                    maxDepth = Math.max(maxDepth, depth + 1);
                }
            }
            return out;
        };

        const top = build(trie, 0, true);

        // --- pass 2: x and edges ---------------------------------------------
        // Every app row and every collapsed group is pinned to one column, the
        // way a table aligns. The shape is carried by the curves and the edge
        // labels, not by ragged icon positions.
        const trunkX = root.rootX + q.length * root.charStep;
        const leafX = trunkX + maxDepth * root.colStep;

        const rows = [], stems = [], edges = [];

        // The root ring sits level with whatever is selected, and the view
        // slides the whole tree so that line lands in the middle of the
        // screen. Anchoring on the selection rather than the middle of the
        // tree is what keeps the thing you are aiming at still while branches
        // above it appear and disappear.
        // Scanned over the display tree, which is nested: the selected row is
        // usually several branches down, and `rows` is not filled until
        // place() below has run.
        const findSelected = (nodes) => {
            for (const d of nodes) {
                if (d.selected) return d.y;
                if (d.kind === "stem") {
                    const hit = findSelected(d.children);
                    if (hit !== -1) return hit;
                }
            }
            return -1;
        };
        const hit = findSelected(top);
        const anchorY = hit !== -1 ? hit : y / 2;

        const place = (nodes, px, py) => {
            for (const d of nodes) {
                d.x = d.kind === "stem" ? trunkX + d.depth * root.colStep : leafX;
                edges.push({ x1: px, y1: py, x2: d.x, y2: d.y,
                             label: d.label, lit: d.lit });
                if (d.kind === "stem") {
                    stems.push(d);
                    place(d.children, d.x, d.y);
                } else {
                    rows.push(d);
                }
            }
        };

        place(top, trunkX, anchorY);

        return {
            trunkX: trunkX,
            leafX: leafX,
            anchorY: anchorY,
            rows: rows,
            stems: stems,
            edges: edges,
            order: order,
            height: y
        };
    }

    // =========================================================================
    // Window
    // =========================================================================
    Timer {
        id: lifetime

        interval: Appearance.durationSlow + 80
        onTriggered: if (!root.open) loader.activeAsync = false
    }

    LazyLoader {
        id: loader

        activeAsync: false

        PanelWindow {
            id: window

            screen: Hypr.activeScreen
            visible: true
            color: "transparent"

            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "qs-tree"
            WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore

            HyprlandFocusGrab {
                active: root.open
                windows: [window]
                onCleared: root.hide()
            }

            onVisibleChanged: if (visible) keys.forceActiveFocus()

            Rectangle {
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.5)
                opacity: root.open ? 1 : 0

                Behavior on opacity {
                    enabled: !Appearance.motionless
                    NumberAnimation {
                        duration: Appearance.durationNormal
                        easing.type: Appearance.easeStandard
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: root.hide()
                }
            }

            FocusScope {
                id: keys

                anchors.fill: parent
                focus: true

                // A Binding, not onHeightChanged: the surface is usually its
                // full size by the time this exists, so the change signal
                // never fires and the layout would keep the 1000 px default.
                Binding {
                    target: root
                    property: "viewHeight"
                    value: keys.height
                }
                opacity: root.open ? 1 : 0

                Behavior on opacity {
                    enabled: !Appearance.motionless
                    NumberAnimation {
                        duration: root.open ? Appearance.durationSlow : Appearance.durationNormal
                        easing.type: root.open ? Appearance.easeEnter : Appearance.easeExit
                    }
                }

                // Off-screen and one pixel wide: it exists for the editing
                // behaviour (backspace, repeat, IME, paste), not to be looked
                // at. The query is drawn along the trunk instead.
                TextInput {
                    id: input

                    x: -4000
                    width: 1
                    focus: true
                    text: root.query
                    onTextChanged: root.query = text

                    // `text: root.query` is a binding, and the first keystroke
                    // breaks it by assigning to text. After that nothing
                    // carries a query change the other way, so Esc-to-clear
                    // emptied root.query and left the letters sitting in the
                    // input -- the tree reset and the next keystroke brought
                    // the old query back. This puts the return leg back,
                    // guarded so the two do not chase each other.
                    Connections {
                        target: root
                        function onQueryChanged() {
                            if (input.text !== root.query) input.text = root.query;
                        }
                    }

                    Keys.onDownPressed: root.step(1)
                    Keys.onUpPressed: root.step(-1)
                    Keys.onTabPressed: root.step(1)
                    Keys.onBacktabPressed: root.step(-1)
                    Keys.onReturnPressed: root.launch(root.selected)
                    Keys.onEnterPressed: root.launch(root.selected)
                    Keys.onEscapePressed: root.clearOrClose()
                }

                TreeCanvas {
                    anchors.fill: parent
                    launcher: root
                }
            }
        }
    }
}
