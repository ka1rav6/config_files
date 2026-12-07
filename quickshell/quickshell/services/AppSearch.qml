pragma Singleton

import QtQuick
import Quickshell
import qs

// =============================================================================
// AppSearch — desktop-entry matching and launch history, in one place.
// =============================================================================
// Lifted verbatim out of modules/launcher/Launcher.qml when the tree launcher
// (modules/treelauncher) arrived and needed the same answers. Two launchers
// with two copies of the ranking would drift, and the recent list would split
// in half: launching Firefox from one would not float it to the top in the
// other, which is exactly the kind of "why did it forget" bug nobody traces
// back to a duplicated sort.
//
// MATCHING
//   Three tiers, in order, so the thing you meant is first:
//     1. name starts with the query          ("fi" -> Firefox before Nautilus)
//     2. name contains the query
//     3. keywords / generic name / exec contain it  ("browser" -> Chrome)
//   Within a tier, entries you have launched recently sort first.
//
//   Deliberately NOT fuzzy subsequence matching. Fuzzy matching is
//   impressive in a demo and infuriating in practice: it surfaces a dozen
//   plausible-looking wrong answers for a three-letter query, and for a
//   launcher you use a hundred times a day, predictable beats clever.
//
// COST
//   DesktopEntries is Quickshell's own cache of the system .desktop files --
//   parsed once, watched for changes. search() is a plain function, so it runs
//   when a caller's binding re-evaluates (a keystroke) and at no other time.
//   Nothing here holds a window, a timer or a subscription.
// =============================================================================

Singleton {
    id: root

    // Desktop-entry ids, most recently launched first. Mirrored into Settings
    // so the ordering survives a restart.
    property var recent: Settings.launcher.recent || []

    function remember(id) {
        const next = [id];
        for (const entry of root.recent) {
            if (entry !== id) next.push(entry);
            if (next.length >= 20) break;
        }
        root.recent = next;
        Settings.launcher.recent = next;
    }

    // execute() runs the entry the way the desktop file asks -- honouring
    // Terminal=true, the working directory and the field codes. Building a
    // command line by hand from execString gets %U and %F wrong.
    function launch(entry) {
        if (!entry) return;
        root.remember(entry.id);
        entry.execute();
    }

    // `limit` of 0 means every match: the tree launcher builds a trie over the
    // whole result set and does its own thinning by collapsing branches, so a
    // slice here would silently amputate the tree instead.
    function search(query, limit) {
        const all = DesktopEntries.applications.values.filter(e => !e.noDisplay);
        const q = (query || "").trim().toLowerCase();
        const cut = (list) => limit > 0 ? list.slice(0, limit) : list;

        if (q === "") {
            // No query: most recently used first, then everything else
            // alphabetically. That makes an empty launcher immediately useful
            // rather than an alphabetical wall.
            const byId = {};
            for (const e of all) byId[e.id] = e;
            const out = [];
            for (const id of root.recent) {
                if (byId[id]) { out.push(byId[id]); delete byId[id]; }
            }
            const rest = Object.keys(byId).map(k => byId[k]);
            rest.sort((a, b) => a.name.localeCompare(b.name));
            return cut(out.concat(rest));
        }

        const starts = [], contains = [], loose = [];
        for (const e of all) {
            const name = (e.name || "").toLowerCase();
            if (name.startsWith(q)) { starts.push(e); continue; }
            if (name.indexOf(q) !== -1) { contains.push(e); continue; }
            const extra = ((e.genericName || "") + " " + (e.comment || "") + " "
                        + (e.keywords || []).join(" ") + " " + (e.execString || "")).toLowerCase();
            if (extra.indexOf(q) !== -1) loose.push(e);
        }

        const rank = (e) => {
            const i = root.recent.indexOf(e.id);
            return i === -1 ? 999 : i;
        };
        const sort = (list) => list.sort((a, b) => {
            const d = rank(a) - rank(b);
            return d !== 0 ? d : a.name.localeCompare(b.name);
        });

        return cut(sort(starts).concat(sort(contains), sort(loose)));
    }

    // What the tree launcher hangs an entry off the trunk by: the text left
    // over AFTER the part of this entry that the query matched.
    //
    // Keying on the whole name instead would be wrong for the two lower tiers.
    // "b" matches Qt D-Bus Viewer on `contains`, and under a name key that
    // entry would hang off "q", nowhere near the "b" the user is typing. Here
    // it hangs off the trunk as "us·viewer" -- which, read along the branch,
    // is the match that put it there. Same for a keyword hit: "br" finds
    // Chrome through "browser", and the branch is labelled "owser".
    function suffix(entry, query) {
        const name = (entry.name || "").toLowerCase();
        const q = (query || "").trim().toLowerCase();
        if (q === "") return name;

        const inName = name.indexOf(q);
        if (inName !== -1) return name.slice(inName + q.length);

        const extra = ((entry.genericName || "") + " " + (entry.comment || "") + " "
                    + (entry.keywords || []).join(" ") + " " + (entry.execString || "")).toLowerCase();
        const inExtra = extra.indexOf(q);
        // The fallback cannot normally be reached: search() only returns
        // entries that matched one of the two texts above.
        if (inExtra === -1) return name;

        // Only to the end of the WORD that matched. `extra` is every keyword,
        // the comment and the exec line run together, so the rest of it is
        // most of a sentence -- as a branch label that is unreadable, and as a
        // trie key it is a hundred nodes deep for one app. "br" finding Chrome
        // through "browser" should label the branch "owser" and stop.
        const rest = extra.slice(inExtra + q.length);
        const wordEnd = rest.search(/[\s,;]/);
        const word = wordEnd === -1 ? rest : rest.slice(0, wordEnd);
        // An exec line is one "word" and can be an absolute path, so the word
        // boundary alone is not enough. Branches that collide at 20 characters
        // simply share a branch and show as a count, which is what a branch
        // holding two things is supposed to look like.
        return word.slice(0, 20);
    }
}
