// macOS'un "şu an çalan" bilgisini izler, değişince stdout'a tek satır JSON yazar.
// Ayrı süreçte çalışır, çünkü macOS bu bilgiyi yalnızca kendi araçlarına (osascript gibi) veriyor.
ObjC.import('Foundation');
ObjC.bindFunction('getppid', ['int', []]);
$.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
const cls = name => $.NSClassFromString(name);

const request = cls('MRPlaybackQueueRequest').defaultPlaybackQueueRequest;
request.setIncludeMetadata(true);
request.setArtworkWidth(240);
request.setArtworkHeight(240);
const config = cls('MRNowPlayingControllerConfiguration').alloc.initWithDestination(cls('MRDestination').localDestination);
config.setRequestPlaybackQueue(true);
config.setRequestPlaybackState(true);
config.setPlaybackQueueRequest(request);
const controller = cls('MRNowPlayingController').alloc.initWithConfiguration(config);
controller.beginLoadingUpdates;

const stdout = $.NSFileHandle.fileHandleWithStandardOutput;
const text = value => value.isNil() ? '' : String(ObjC.unwrap(value));
const number = value => value.isNil() ? 0 : Number(ObjC.unwrap(value));

function read() {
    const response = controller.response;
    if (response.isNil() || response.playbackQueue.isNil()) return [{}, null];
    const items = response.playbackQueue.contentItems;
    if (items.isNil() || Number(items.count) === 0) return [{}, null];
    const item = items.objectAtIndex(0), info = item.nowPlayingInfo;
    const field = name => info.objectForKey('kMRMediaRemoteNowPlayingInfo' + name);
    const title = text(field('Title'));
    if (!title) return [{}, null];
    const stamp = field('Timestamp');
    const art = item.artwork.isNil() || item.artwork.imageData.isNil() ? null : item.artwork.imageData;
    return [{
        app: response.playerPath.isNil() || response.playerPath.client.isNil() ? '' : text(response.playerPath.client.bundleIdentifier),
        title, artist: text(field('Artist')), duration: number(field('Duration')), elapsed: number(field('ElapsedTime')),
        timestamp: stamp.isNil() ? 0 : Number(stamp.timeIntervalSince1970), playing: Number(response.playbackState) === 1
    }, art];
}

let lastLine = '', lastArt = '';
while ($.getppid() !== 1) {   // Ada kapanınca bu süreç de biter
    try {
        const [state, art] = read();
        const line = JSON.stringify(state);
        const artKey = art ? state.title + state.artist + Number(art.length) : '';
        if (line !== lastLine || artKey !== lastArt) {
            if (artKey !== lastArt) state.artwork = art ? ObjC.unwrap(art.base64EncodedStringWithOptions(0)) : '';
            lastLine = line;
            lastArt = artKey;
            stdout.writeData($(JSON.stringify(state) + '\n').dataUsingEncoding($.NSUTF8StringEncoding));
        }
    } catch (error) { /* şarkı tam değişirken okunmuş olabilir; bir sonraki turda düzelir */ }
    $.NSThread.sleepForTimeInterval(0.3);
}
