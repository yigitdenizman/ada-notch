// Kullanım: osascript -l JavaScript send-command.js <uygulama kimliği> <komut numarası> [saniye]
// Saniye yalnızca "şu konuma git" komutu (24) için verilir.
// macOS komutları adresi ne olursa olsun "etkin" oynatıcıya yolluyor. Aynı anda birden fazla uygulama çalarken
// seçilen uygulama bir anlığına etkin yapılır, komut gönderilir ve seçim macOS'a geri bırakılır.
ObjC.import('Foundation');
function run([app, command, position]) {
    $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
    ObjC.bindFunction('MRMediaRemoteSetOverriddenNowPlayingApplication', ['void', ['id']]);
    ObjC.bindFunction('MRMediaRemoteSendCommand', ['bool', ['int', 'id']]);
    const nap = seconds => $.NSThread.sleepForTimeInterval(seconds);
    const isActive = () => {
        const path = $.NSClassFromString('MRNowPlayingRequest').localNowPlayingPlayerPath;
        return !path.isNil() && !path.client.isNil() && ObjC.unwrap(path.client.bundleIdentifier) === app;
    };
    const override = !isActive();
    try {
        if (override) {
            $.MRMediaRemoteSetOverriddenNowPlayingApplication(app);
            for (let i = 0; i < 25 && !isActive(); i++) nap(0.02);
        }
        if (!isActive()) return 'skipped';   // yanlış oynatıcıya göndermektense hiç gönderme
        const options = $.NSMutableDictionary.dictionary;
        if (position !== undefined) options.setObjectForKey($(Number(position)), $('kMRMediaRemoteOptionPlaybackPosition'));
        $.MRMediaRemoteSendCommand(Number(command), options);
        nap(0.2);   // komut yola çıkmadan seçim geri bırakılmasın
        return 'sent';
    } finally {
        if (override) {
            $.MRMediaRemoteSetOverriddenNowPlayingApplication($());
            nap(0.05);
        }
    }
}
