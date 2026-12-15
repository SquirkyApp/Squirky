// Generate one action per key in Stream Deck's native sidebar.
const fs = require('node:fs');
const path = require('node:path');
const id = 'org.squirky.app';
const actions = [
    ['workspace-ai-dev', 'Preview AI Dev', 'AI Dev', 'M9 6L3 12L9 18M15 6L21 12L15 18M14 3L10 21'],
    ['workspace-research', 'Preview Research', 'Research', 'M17 10A7 7 0 1 1 3 10A7 7 0 1 1 17 10M15 15L21 21'],
    ['workspace-meetings', 'Preview Meetings', 'Meetings', 'M3 5H15V19H3ZM15 10L21 6V18L15 14'],
    ['next-ai', 'Next AI Tool', 'Next AI', 'M12 3H21V12M21 3L10 14M8 5H3V21H19V16'],
    ['open-xcode', 'Open Xcode', 'Xcode', 'M3 7H21V20H3ZM12 7V3M8 12V14M16 12V14M8 17H16'],
    ['palette', 'Command Palette', 'Search', 'M4 5L11 12L4 19M12 19H21'],
    ['automations', 'Automations', 'Rules', 'M3 5H21M3 12H21M3 19H21M8 3V7M16 10V14M10 17V21'],
    ['preferences', 'Squirky Settings', 'Settings', 'M12 3L20 7V17L12 21L4 17V7ZM15 12A3 3 0 1 1 9 12A3 3 0 1 1 15 12'],
    ['region', 'Capture Region', 'Region', 'M3 9V3H9M15 3H21V9M21 15V21H15M9 21H3V15M9 12H15M12 9V15'],
    ['window', 'Capture Window', 'Window', 'M2 4H22V20H2ZM2 9H22M6 6.5H7'],
    ['text', 'Copy Screen Text', 'OCR', 'M3 9V3H8M16 3H21V9M3 15V21H8M16 21H21V15M8 8H16M12 8V16'],
    ['library', 'Screenshot Library', 'Library', 'M3 4H21V20H3ZM3 17L9 11L13 15L16 12L21 17M16 8H17'],
    ['color', 'Pick Screen Color', 'Color', 'M3 21L5 15L16 4L20 8L9 19ZM11 7L17 13'],
    ['measure', 'Screen Ruler', 'Ruler', 'M2 7H22V17H2ZM6 7V12M10 7V10M14 7V12M18 7V10'],
    ['pointer', 'Spotlight Pointer', 'Pointer', 'M5 3L20 13L13 14L10 21ZM17 3V6M21 7H19'],
    ['snap', 'Quick Snapper', 'Snap', 'M3 3H21V21H3ZM12 3V21M12 12H21M6 7L9 10M9 7V10H6'],
    ['layouts', 'Display Layouts', 'Layouts', 'M2 4H22V20H2ZM9 4V20M9 12H22'],
    ['tabs', 'Zone Tabs', 'Tabs', 'M2 5H10V9H22V20H2ZM14 5H21'],
    ['audio', 'Audio and Display', 'Audio', 'M2 9H6L12 4V20L6 15H2ZM16 8Q20 12 16 16M19 5Q25 12 19 19'],
    ['connections', 'Monitor Connections', 'Docks', 'M2 4H22V17H2ZM12 17V21M7 21H17M6 13H10'],
    ['ai-codex', 'Open Codex', 'Codex', 'M3 5H21V19H3ZM6 9L9 12L6 15M12 15H17'],
    ['ai-claude', 'Open Claude', 'Claude', 'M3 4H21V17H10L5 21V17H3ZM7 9H17M7 13H13'],
    ['ai-antigravity', 'Open Antigravity', 'Antigravity', 'M3 19L12 4L21 19L12 15Z'],
    ['projects', 'Project Launcher', 'Projects', 'M2 5H10L13 8H22V20H2ZM2 11H22']
];
const root = path.join(process.argv[2], id + '.sdPlugin');
fs.mkdirSync(root);
fs.mkdirSync(path.join(root,'images'));
fs.copyFileSync(path.join(__dirname,'plugin.js'),path.join(root,'plugin.js'));
const colors = ['#80dbfa', '#cbb9ff', '#6ce1c8', '#ffd18f', '#95baff', '#f3b3da'];
function icon(name, glyph, size, y, color) {
    const bg = size === 72 ? '<rect width="72" height="72" rx="14" fill="#11192d"/>' : '';
    const svg = '<svg xmlns="http://www.w3.org/2000/svg" width="' + size + '" height="' + size +
        '" viewBox="0 0 ' + size + ' ' + size + '">' + bg + '<path transform="translate(' +
        (size / 2 - 12 * y) + ' ' + (size === 72 ? 5 : 2) + ') scale(' + y + ')" d="' + glyph +
        '" stroke="' + color + '" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" fill="none"/></svg>';
    fs.writeFileSync(path.join(root, name + '.svg'), svg);
    return name;
}
require('node:child_process').execFileSync('/usr/bin/swift', [path.join(__dirname, 'icon.swift'), path.join(root, 'images/plugin')]);
const manifest = {
    $schema: 'https://schemas.elgato.com/streamdeck/plugins/manifest.json',
    UUID: id, Version: '1.0.0.0', SDKVersion: 2, Name: 'Squirky', Author: 'Squirky',
    Description: 'Preview workspaces, switch AI tools and open Squirky controls on your Mac.',
    Category: 'Squirky', CategoryIcon: icon('images/category', actions[16][3], 28, 1, '#ffffff'),
    Icon: 'images/plugin',
    OS: [{Platform:'mac', MinimumVersion:'13'}], Software:{MinimumVersion:'7.1'},
    Nodejs: {Version:'24'}, CodePath:'plugin.js',
    Actions: actions.map(([key, Name, Title, glyph], i) => ({
        UUID: id + '.' + key, Name, Controllers: ['Keypad'], SupportedInMultiActions: false,
        Icon: icon('images/' + key, glyph, 20, 2/3, '#ffffff'),
        States: [{Title, TitleAlignment:'bottom', FontSize:11,
            Image: icon('images/key-' + key, glyph, 72, 1.7, colors[Math.floor(i / 4)])}]
    }))
};
fs.writeFileSync(path.join(root,'manifest.json'), JSON.stringify(manifest, null, 2));
console.log(root);
