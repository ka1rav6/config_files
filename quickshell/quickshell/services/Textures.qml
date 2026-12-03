pragma Singleton

import QtQuick
import Quickshell
import qs

// =============================================================================
// Textures — the surface patterns a Card can carry.
// =============================================================================
// Each texture is one small seamless SVG tile, built here as a string and drawn
// in the theme's text colour, so every texture follows every theme, light or
// dark, with no image files to keep in step.
//
// ADDING ONE
//   Add a line to `list`: an id, a label, the tile size, and the SVG body.
//   Draw with stroke (the tile sets stroke to the theme colour, fill to none);
//   use fill="currentColor" for solid shapes. Settings picks it up by itself.
//
// Settings.appearance.texture is the chosen id ("none" draws nothing and builds
// nothing); textureStrength is how visible it is. ui/TextureFill.qml draws it.
// =============================================================================
Singleton {
    id: root

    readonly property string current: Settings.appearance.texture
    readonly property bool active: root.current !== "none" && root.find(root.current) !== null
        && Settings.appearance.textureStrength > 0
    // Full strength is still a texture, not a pattern fighting the text.
    readonly property real opacity: Settings.appearance.textureStrength * 0.36

    // Seeded, so grain is the same grain on every start.
    function scatter(seed, count, size, draw) {
        let s = seed, out = "";
        const next = () => (s = (s * 16807) % 2147483647) / 2147483647;
        for (let i = 0; i < count; i++)
            out += draw(Math.floor(next() * size), Math.floor(next() * size), next(), next());
        return out;
    }

    readonly property var list: [
        { id: "grain", label: "Grain", w: 160, h: 160, body:
            "<path stroke-opacity='.75' d='" + root.scatter(7, 1500, 160, (x, y) => "M" + x + " " + y + ".5h1") + "'/>" },
        { id: "paper", label: "Paper", w: 200, h: 200, body:
            "<path stroke-opacity='.5' d='" + root.scatter(21, 420, 190, (x, y, a, b) =>
                "M" + (x + 5) + " " + (y + 5) + "l" + (a * 8 - 4).toFixed(1) + " " + (b * 4 - 2).toFixed(1)) + "'/>" },
        { id: "linen", label: "Linen", w: 8, h: 8, body:
            "<path stroke-opacity='.6' d='M0 .5h5M3 4.5h5M.5 2v5M4.5 0v3M6.5 5v3'/>" },
        { id: "canvas", label: "Canvas", w: 8, h: 8, body:
            "<path d='M0 1h4M4 5h4' stroke-width='2' stroke-opacity='.55'/><path d='M6 0v4M2 4v4' stroke-width='2' stroke-opacity='.3'/>" },
        { id: "carbon", label: "Carbon fibre", w: 8, h: 8, body:
            "<path fill='currentColor' stroke='none' fill-opacity='.5' d='M0 0h4v4H0zM4 4h4v4H4z'/><path stroke-opacity='.6' d='M0 1.5h4M4 5.5h4'/>" },
        { id: "dots", label: "Dots", w: 14, h: 14, body:
            "<circle cx='7' cy='7' r='1.3' fill='currentColor' stroke='none'/>" },
        { id: "halftone", label: "Halftone", w: 12, h: 12, body:
            "<g fill='currentColor' stroke='none'><circle cx='3' cy='3' r='2'/><circle cx='9' cy='9' r='1.1'/></g>" },
        { id: "grid", label: "Grid", w: 22, h: 22, body: "<path d='M0 .5h22M.5 0v22'/>" },
        { id: "blueprint", label: "Blueprint", w: 60, h: 60, body:
            "<path stroke-opacity='.4' d='M0 12.5h60M0 24.5h60M0 36.5h60M0 48.5h60M12.5 0v60M24.5 0v60M36.5 0v60M48.5 0v60'/><path d='M0 .5h60M.5 0v60'/>" },
        { id: "scanlines", label: "Scanlines", w: 4, h: 4, body: "<path d='M0 .5h4'/>" },
        { id: "pinstripe", label: "Pinstripe", w: 10, h: 10, body: "<path d='M.5 0v10'/>" },
        { id: "diagonal", label: "Diagonal", w: 12, h: 12, body: "<path d='M-3 3L3 -3M0 12L12 0M9 15L15 9'/>" },
        { id: "crosshatch", label: "Crosshatch", w: 14, h: 14, body: "<path d='M0 14L14 0M0 0L14 14'/>" },
        { id: "checker", label: "Checker", w: 20, h: 20, body:
            "<path fill='currentColor' stroke='none' fill-opacity='.6' d='M0 0h10v10H0zM10 10h10v10H10z'/>" },
        { id: "chevron", label: "Chevron", w: 24, h: 12, body: "<path d='M0 12L12 0L24 12M0 24L12 12L24 24M0 0L12 -12L24 0'/>" },
        { id: "herringbone", label: "Herringbone", w: 24, h: 24, body:
            "<path d='M0 0L12 12M0 12L12 24M12 12L24 0M12 24L24 12M0 24L0 24M12 0V24M0 0V24'/>" },
        { id: "brick", label: "Brick", w: 36, h: 24, body: "<path d='M0 .5h36M0 12.5h36M.5 0v12M18.5 12v12'/>" },
        { id: "hex", label: "Hexagons", w: 28, h: 48, body:
            "<path d='M14 0V8L28 16V32L14 40V48M14 8L0 16V32L14 40'/>" },
        { id: "triangles", label: "Triangles", w: 28, h: 24, body: "<path d='M0 .5h28M0 24L14 0L28 24'/>" },
        { id: "diamonds", label: "Diamonds", w: 20, h: 32, body: "<path d='M10 0L20 16L10 32L0 16Z'/>" },
        { id: "scales", label: "Scales", w: 28, h: 14, body:
            "<path d='M0 0A14 14 0 0 0 28 0M-14 -7A14 14 0 0 0 14 -7M14 -7A14 14 0 0 0 42 -7M-14 7A14 14 0 0 0 14 7M14 7A14 14 0 0 0 42 7'/>" },
        { id: "waves", label: "Waves", w: 40, h: 14, body: "<path d='M0 7Q10 -3 20 7T40 7'/>" },
        { id: "rings", label: "Rings", w: 40, h: 40, body:
            "<circle cx='20' cy='20' r='6'/><circle cx='20' cy='20' r='13'/><circle cx='20' cy='20' r='19.5'/>" },
        { id: "plus", label: "Plus", w: 22, h: 22, body: "<path d='M11 8v6M8 11h6'/>" },
        { id: "circuit", label: "Circuit", w: 64, h: 64, body:
            "<path d='M0 16.5h20l8 8v20M64 16.5H44M28 44.5l-8 8H0M64 52.5H48M44.5 0v16M44.5 64V40'/><g fill='currentColor' stroke='none'><circle cx='28' cy='45' r='2'/><circle cx='44' cy='17' r='2'/><circle cx='44' cy='39' r='2'/><circle cx='48' cy='52' r='2'/></g>" },
        { id: "stars", label: "Starfield", w: 180, h: 180, body:
            "<g fill='currentColor' stroke='none'>" + root.scatter(99, 70, 176, (x, y, a, b) =>
                "<circle cx='" + (x + 2) + "' cy='" + (y + 2) + "' r='" + (0.4 + a * a * 1.1).toFixed(2) + "' fill-opacity='" + (0.35 + b * 0.65).toFixed(2) + "'/>") + "</g>" },
        { id: "confetti", label: "Confetti", w: 120, h: 120, body:
            "<path stroke-width='1.6' d='" + root.scatter(43, 46, 112, (x, y, a, b) =>
                "M" + (x + 4) + " " + (y + 4) + "l" + (a * 8 - 4).toFixed(1) + " " + (b * 8 - 4).toFixed(1)) + "'/>" },
        { id: "rain", label: "Rain", w: 120, h: 120, body:
            "<path stroke-opacity='.8' d='" + root.scatter(58, 40, 106, (x, y, a) =>
                "M" + (x + 8) + " " + y + "l-3 " + (6 + a * 7).toFixed(1)) + "'/>" }
    ]

    function find(id) {
        for (const t of root.list)
            if (t.id === id) return t;
        return null;
    }

    function source(id, colour) {
        const t = root.find(id);
        if (!t) return "";
        const c = String(Qt.rgba(colour.r, colour.g, colour.b, 1));
        return "data:image/svg+xml;utf8," + encodeURIComponent(
            "<svg xmlns='http://www.w3.org/2000/svg' width='" + t.w + "' height='" + t.h
            + "' viewBox='0 0 " + t.w + " " + t.h + "' fill='none' stroke='" + c + "' color='" + c
            + "' stroke-width='1'>" + t.body.replace(/currentColor/g, c) + "</svg>");
    }
}
