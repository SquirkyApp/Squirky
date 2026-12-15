// Stream Deck supplies Node and the local WebSocket registration arguments.
const {execFile} = require('node:child_process');
const manifest = require('./manifest.json');
const links = new Map(manifest.Actions.map(({UUID}) =>
    [UUID, 'squirky://action/' + UUID.slice(manifest.UUID.length + 1)]));

function connect(argv, Socket = WebSocket, launch = execFile) {
    const arg = name => {
        const i = argv.indexOf('-' + name);
        if (i >= 0) return argv[i + 1];
    };
    const port = Number(arg('port'));
    const uuid = arg('pluginUUID');
    const event = arg('registerEvent');
    if (!Number.isInteger(port) || port <= 0 || port > 65535 || !uuid || event !== 'registerPlugin')
        throw Error('Expected Stream Deck registration arguments');
    const socket = new Socket('ws://127.0.0.1:' + port);
    socket.onopen = () => socket.send(JSON.stringify({event, uuid}));
    socket.onmessage = ({data}) => {
        let msg;
        try { msg = JSON.parse(data); } catch { return; }
        if (msg?.event !== 'keyDown' || !links.has(msg.action) || typeof msg.context !== 'string') return;
        // Never interpolate user settings, key labels or incoming URLs into a command.
        launch('/usr/bin/open', ['-b', 'org.squirky.app', links.get(msg.action)],
            {timeout: 5000}, error => {
                if (error && socket.readyState === 1)
                    socket.send(JSON.stringify({event: 'showAlert', context: msg.context}));
            });
    };
    return socket;
}
module.exports = {connect};
if (require.main === module) connect(process.argv.slice(2));
