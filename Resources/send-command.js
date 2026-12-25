// Kullanım: osascript -l JavaScript send-command.js <uygulama kimliği> <komut numarası>
// Komutu yalnızca adada görünen oynatıcı hâlâ etkinse gönderir; başka bir uygulamaya gitmez.
ObjC.import('Foundation');
function run([app, command]) {
    $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
    const Request = $.NSClassFromString('MRNowPlayingRequest');
    const player = Request.localNowPlayingPlayerPath;
    if (player.isNil() || player.client.isNil() || ObjC.unwrap(player.client.bundleIdentifier) !== app) return 'skipped';
    Request.alloc.initWithPlayerPath(player).sendCommandOptionsQueueCompletion(Number(command), $(), $(), $());
    $.NSThread.sleepForTimeInterval(0.3);   // komut yola çıkmadan süreç kapanmasın
    return 'sent';
}
