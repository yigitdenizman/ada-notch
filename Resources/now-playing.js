// Çalan bütün uygulamaları ayrı ayrı izler; birinde bir şey değişince stdout'a tek satır JSON yazar.
// {app, name, title, ...}: güncelleme. {app}: o uygulamada artık çalan bir şey yok.
// Ayrı süreçte çalışır, çünkü macOS bu bilgiyi yalnızca kendi araçlarına (osascript gibi) veriyor.
ObjC.import('Foundation');
ObjC.import('AppKit');
ObjC.bindFunction('getppid', ['int', []]);
$.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
const cls = name => $.NSClassFromString(name);
const text = value => value.isNil() ? '' : String(ObjC.unwrap(value));
const number = value => value.isNil() ? 0 : Number(ObjC.unwrap(value));
const stdout = $.NSFileHandle.fileHandleWithStandardOutput;
const emit = object => stdout.writeData($(JSON.stringify(object) + '\n').dataUsingEncoding($.NSUTF8StringEncoding));

// send-command.js yarıda kesildiyse macOS'taki oynatıcı seçimi takılı kalmış olabilir; sıfırla.
// Seçimi yalnızca onu yapan süreç bırakabildiği için önce etkin olan seçilir, sonra bırakılır.
ObjC.bindFunction('MRMediaRemoteSetOverriddenNowPlayingApplication', ['void', ['id']]);
const active = cls('MRNowPlayingRequest').localNowPlayingPlayerPath;
if (!active.isNil() && !active.client.isNil()) {
    $.MRMediaRemoteSetOverriddenNowPlayingApplication(active.client.bundleIdentifier);
    $.NSThread.sleepForTimeInterval(0.1);
    $.MRMediaRemoteSetOverriddenNowPlayingApplication($());
}

const players = {};   // uygulama kimliği → izleyici

function watch(app, name, background) {
    const request = cls('MRPlaybackQueueRequest').defaultPlaybackQueueRequest;
    request.setIncludeMetadata(true);
    request.setArtworkWidth(240);
    request.setArtworkHeight(240);
    const path = cls('MRPlayerPath').alloc.initWithOriginBundleIdentifierPlayer(cls('MROrigin').localOrigin, app, $());
    const config = cls('MRNowPlayingControllerConfiguration').alloc
        .initWithDestination(cls('MRDestination').alloc.initWithPlayerPath(path));
    config.setRequestPlaybackQueue(true);
    config.setRequestPlaybackState(true);
    config.setRequestSupportedCommands(true);
    config.setPlaybackQueueRequest(request);
    const controller = cls('MRNowPlayingController').alloc.initWithConfiguration(config);
    controller.beginLoadingUpdates;
    players[app] = { controller, name, background, line: '', artKey: '', misses: 0 };
}

function drop(app) {
    players[app].controller.endLoadingUpdates;
    if (players[app].line) emit({ app });
    delete players[app];
}

/// Açılan uygulamaları izlemeye alır, kapananları bırakır.
function refreshApps() {
    const running = {}, apps = $.NSWorkspace.sharedWorkspace.runningApplications;
    for (let i = 0; i < Number(apps.count); i++) {
        const app = apps.objectAtIndex(i);
        if (Number(app.activationPolicy) === 0 && !app.bundleIdentifier.isNil()) running[text(app.bundleIdentifier)] = text(app.localizedName);
    }
    for (const app in running) if (!players[app]) watch(app, running[app], false);
    // Safari gibi uygulamalar sesi arka plandaki yardımcı süreçten verir; etkin oynatıcı listede yoksa onu da izle.
    const active = cls('MRNowPlayingRequest').localNowPlayingPlayerPath;
    if (!active.isNil() && !active.client.isNil()) {
        const app = text(active.client.bundleIdentifier);
        if (app && !players[app]) watch(app, text(active.client.displayName) || app, true);
    }
    for (const app in players) {
        const player = players[app];
        if (!(app in running) && !(player.background && (player.line || player.misses < 10))) drop(app);
    }
}

/// Oynatıcının kabul ettiği komutlar. Hiç bildirmiyorsa parça değiştirebildiği varsayılır.
function abilities(response) {
    const commands = response.supportedCommands, found = {};
    const count = commands.isNil() ? 0 : Number(commands.count);
    for (let i = 0; i < count; i++) {
        const info = commands.objectAtIndex(i);
        if (info.isEnabled) found[Number(info.command)] = true;
    }
    return { next: !count || !!found[4], previous: !count || !!found[5], seek: !!found[24] };
}

function read(app, player) {
    const response = player.controller.response;
    if (response.isNil() || response.playbackQueue.isNil()) return null;
    const items = response.playbackQueue.contentItems;
    if (items.isNil() || Number(items.count) === 0) return null;
    const item = items.objectAtIndex(0), info = item.nowPlayingInfo;
    const field = name => info.objectForKey('kMRMediaRemoteNowPlayingInfo' + name);
    const title = text(field('Title'));
    if (!title) return null;
    const stamp = field('Timestamp');
    const art = item.artwork.isNil() || item.artwork.imageData.isNil() ? null : item.artwork.imageData;
    return [{
        app, name: player.name, title, artist: text(field('Artist')),
        duration: number(field('Duration')), elapsed: number(field('ElapsedTime')),
        timestamp: stamp.isNil() ? 0 : Number(stamp.timeIntervalSince1970), playing: Number(response.playbackState) === 1,
        ...abilities(response)
    }, art];
}

function poll(app) {
    const player = players[app], result = read(app, player);
    if (!result) {
        // Şarkılar arasında bilgi bir an boşalabilir; hemen "bitti" deme.
        if (++player.misses === 4 && player.line) {
            emit({ app });
            player.line = player.artKey = '';
        }
        return;
    }
    player.misses = 0;
    const [state, art] = result, line = JSON.stringify(state);
    const artKey = art ? state.title + state.artist + Number(art.length) : '';
    if (line === player.line && artKey === player.artKey) return;
    if (artKey !== player.artKey) state.artwork = art ? text(art.base64EncodedStringWithOptions(0)) : '';
    player.line = line;
    player.artKey = artKey;
    emit(state);
}

const step = 0.3;
for (let turn = 0; $.getppid() !== 1; turn++) {   // Ada kapanınca bu süreç de biter
    if (turn % 6 === 0) refreshApps();
    for (const app in players) {
        try { poll(app); } catch (error) { /* şarkı tam değişirken okunmuş olabilir; sonraki turda düzelir */ }
    }
    // Açılan ve kapanan uygulamaların duyulması için bekleme, olay döngüsünde yapılır.
    const start = Date.now();
    $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(step));
    const rest = step - (Date.now() - start) / 1000;
    if (rest > 0.02) $.NSThread.sleepForTimeInterval(rest);
}
