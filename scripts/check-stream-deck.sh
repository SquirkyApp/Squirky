#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
plugin=$(node stream-deck/build.js "$work")
node - "$plugin" <<'JS' > "$work/links"
const assert = require('node:assert/strict'), fs = require('node:fs');
const dir = process.argv[2], {connect} = require(dir + '/plugin.js'), manifest = require(dir + '/manifest.json');
const launches = [], events = [];
class Stub {
    constructor(url) { assert.equal(url, 'ws://127.0.0.1:2310'); this.readyState = 1; }
    send(data) { events.push(JSON.parse(data)); }
}
const args = ['-pluginUUID','plugin','-registerEvent','registerPlugin','-port','2310'];
assert.throws(() => connect([], Stub));
const ws = connect(args, Stub, (exe, args, options, done) => {
    assert.equal(exe, '/usr/bin/open');
    assert.deepEqual(args.slice(0,2), ['-b', 'org.squirky.app']);
    assert.equal(args.length, 3);
    launches.push(args[2]);
    done(launches.length === 1 ? Error('Simulated missing app') : null);
});
ws.onopen();
assert.deepEqual(events.shift(), {uuid:'plugin', event:'registerPlugin'});
const key = (event,action) => ws.onmessage({data:JSON.stringify({event,action,context:'key'})});
ws.onmessage({data:'{'});
key('keyDown',manifest.UUID+'.unsupported');
key('keyDown',manifest.UUID+'.region?arbitrary');
key('keyUp',manifest.Actions[0].UUID);
assert.equal(launches.length,0);
for(const action of manifest.Actions) {
    assert.ok(action.States[0].Title);
    for(const icon of [action.Icon,action.States[0].Image]) assert.ok(fs.existsSync(dir+'/'+icon+'.svg'));
    key('keyDown',action.UUID);
    const link = launches.at(-1);
    assert.equal(link, 'squirky://action/' + action.UUID.slice(manifest.UUID.length+1));
    console.log(link);
}
assert.equal(new Set(launches).size,24);
assert.equal(launches.length,24);
assert.deepEqual(events,[{event:'showAlert',context:'key'}]);
JS
cat > "$work/main.swift" <<'SWIFT'
import Foundation
while let link = readLine() {
    let key = DeskActionRoute.resolve(link, presets: DeskWorkspacePreset.allCases.map(\.rawValue))
    precondition(key == String(link.dropFirst("squirky://action/".count)), "Unsupported Stream Deck action " + link)
}
SWIFT
xcrun swiftc Squirky/ActionRules.swift Squirky/WorkspacePlan.swift "$work/main.swift" -o "$work/check"
"$work/check" < "$work/links"
echo "PASS: Stream Deck registration, 24 key routes through the Swift resolver, invalid actions and failed launch"
