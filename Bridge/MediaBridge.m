// 由系统自带的 /usr/bin/perl 加载。macOS 15.4 起只有带苹果标识的进程能读「正在播放」，
// 所以小岛把这段代码放进 perl 里跑，通过 stdin/stdout 一行一条地通信。
#import <Foundation/Foundation.h>
#import <dlfcn.h>

typedef void (*FnClient)(dispatch_queue_t, void (^)(id));
typedef void (*FnClients)(dispatch_queue_t, void (^)(CFArrayRef));
typedef id (*FnOrigin)(void);
typedef void (*FnReg)(dispatch_queue_t);

// 系统私有类，只声明用到的方法
@interface MRPlayerPath : NSObject
- (instancetype)initWithOrigin:(id)o client:(id)c player:(id)p;
@end
@interface MRNowPlayingRequest : NSObject
- (instancetype)initWithPlayerPath:(MRPlayerPath *)p;
- (void)requestNowPlayingInfoOnQueue:(dispatch_queue_t)q completion:(void (^)(id info, NSError *e))c;
- (void)requestIsPlayingOnQueue:(dispatch_queue_t)q completion:(void (^)(BOOL playing, NSError *e))c;
- (void)requestNowPlayingItemArtworkOnQueue:(dispatch_queue_t)q completion:(void (^)(id art, id e))c;
- (void)sendCommand:(unsigned)cmd options:(NSDictionary *)o queue:(dispatch_queue_t)q completion:(void (^)(id r, NSError *e))c;
@end
@interface NSObject (MRClient)
- (NSString *)bundleIdentifier;
- (NSString *)parentApplicationBundleIdentifier;
- (NSData *)imageData;
@end

static FnClient getClient; static FnClients getClients; static FnOrigin getOrigin;
static dispatch_queue_t q;
static NSMutableDictionary<NSString *, NSString *> *lastArt, *wantArt; static NSDictionary *lastPayload; static uint64_t generation;
static NSMutableDictionary<NSString *, MRNowPlayingRequest *> *requests;    // 每个播放器一个，发命令时用

#define K(x) @"kMRMediaRemoteNowPlayingInfo" x

static NSMutableDictionary *record(NSDictionary *info, BOOL playing, NSString *bundle, NSString *parent) {
    NSMutableDictionary *o = [@{@"playing": @(playing), @"bundle": bundle} mutableCopy];
    if (parent.length) o[@"parent"] = parent;
    NSDictionary *map = @{K("Title"): @"title", K("Artist"): @"artist", K("Album"): @"album",
                          K("Duration"): @"duration", K("ElapsedTime"): @"elapsed", K("PlaybackRate"): @"rate"};
    for (NSString *k in map) {
        id v = info[k];
        if ([v isKindOfClass:NSString.class]) o[map[k]] = v;
        else if ([v isKindOfClass:NSNumber.class] && isfinite([v doubleValue])) o[map[k]] = v;
    }
    NSDate *ts = info[K("Timestamp")];
    if ([ts isKindOfClass:NSDate.class]) o[@"timestamp"] = @(ts.timeIntervalSince1970);
    return o;
}

static void output(NSDictionary *arts) {
    if (!lastPayload) return;
    NSMutableDictionary *o = [lastPayload mutableCopy];
    if (arts) o[@"artwork"] = arts;
    NSData *json = [NSJSONSerialization dataWithJSONObject:o options:0 error:nil];
    if (!json) return;
    fwrite(json.bytes, 1, json.length, stdout); fputc('\n', stdout);
    if (fflush(stdout) != 0) exit(0);
}

/// 分播放器读取时，系统只给封面编号，图片要单独取。换歌或换封面时才取一次
static void fetchArt(NSString *b, NSString *key) {
    MRNowPlayingRequest *r = requests[b];
    if ([lastArt[b] isEqual:key] || ![r respondsToSelector:@selector(requestNowPlayingItemArtworkOnQueue:completion:)]) return;
    [r requestNowPlayingItemArtworkOnQueue:q completion:^(id a, id e) {
        if (![wantArt[b] isEqual:key] || [lastArt[b] isEqual:key]) return;       // 等的时候又换了歌，或已经取到
        NSData *d = [a isKindOfClass:NSData.class] ? a : [a respondsToSelector:@selector(imageData)] ? [a imageData] : nil;
        NSString *now = d.length ? key : [@"none|" stringByAppendingString:key];  // 没取到就先清空，下次有变化再试
        if ([lastArt[b] isEqual:now]) return;
        lastArt[b] = now;
        output(@{b: d.length ? [d base64EncodedStringWithOptions:0] : @""});
    }];
}

/// 读出所有播放器各自的内容，有变化才输出一行
static void emit(void) {
    getClient(q, ^(id active) {
        getClients(q, ^(CFArrayRef raw) {
            NSArray *clients = [(__bridge NSArray *)raw copy] ?: @[];
            NSMutableArray *order = [NSMutableArray array]; NSMutableDictionary *infos = [NSMutableDictionary dictionary], *states = [NSMutableDictionary dictionary], *parents = [NSMutableDictionary dictionary];
            dispatch_group_t g = dispatch_group_create();
            for (id c in clients) {
                NSString *b = [c bundleIdentifier];
                if (!b.length || [order containsObject:b]) continue;
                [order addObject:b]; NSString *pb = [c parentApplicationBundleIdentifier]; if (pb) parents[b] = pb;
                MRPlayerPath *path = [[NSClassFromString(@"MRPlayerPath") alloc] initWithOrigin:getOrigin ? getOrigin() : nil client:c player:nil];
                MRNowPlayingRequest *r = [[NSClassFromString(@"MRNowPlayingRequest") alloc] initWithPlayerPath:path];
                requests[b] = r;
                dispatch_group_enter(g); dispatch_group_enter(g);
                [r requestNowPlayingInfoOnQueue:q completion:^(id info, NSError *e) { if ([info isKindOfClass:NSDictionary.class]) infos[b] = [info copy]; dispatch_group_leave(g); }];
                [r requestIsPlayingOnQueue:q completion:^(BOOL p, NSError *e) { states[b] = @(p && !e); dispatch_group_leave(g); }];
            }
            dispatch_group_notify(g, q, ^{
                for (NSString *b in requests.allKeys) if (![order containsObject:b]) { [requests removeObjectForKey:b]; [lastArt removeObjectForKey:b]; [wantArt removeObjectForKey:b]; }
                NSMutableArray *players = [NSMutableArray array];
                for (NSString *b in order) {
                    NSDictionary *info = infos[b];
                    if (![info[K("Title")] isKindOfClass:NSString.class] || ![info[K("Title")] length]) continue;
                    [players addObject:record(info, [states[b] boolValue], b, parents[b])];
                    wantArt[b] = [NSString stringWithFormat:@"%@|%@|%@", info[K("ArtworkIdentifier")] ?: @"", info[K("Title")], info[K("Artist")] ?: @""];
                }
                NSDictionary *o = @{@"active": active ? ([active bundleIdentifier] ?: @"") : @"", @"players": players};
                if (![o isEqual:lastPayload]) { lastPayload = o; output(nil); }
                for (NSDictionary *p in players) fetchArt(p[@"bundle"], wantArt[p[@"bundle"]]);
            });
        });
    });
}

static void schedule(void) {   // 切歌时系统会连发好几条通知，合并成一次
    dispatch_async(q, ^{
        uint64_t g = ++generation;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_MSEC), q, ^{ if (g == generation) emit(); });
    });
}

__attribute__((visibility("default"))) void bridge_run(void) {
    @autoreleasepool {
        signal(SIGPIPE, SIG_DFL);
        void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
        if (!h) exit(2);
        getClient = (FnClient)dlsym(h, "MRMediaRemoteGetNowPlayingClient");
        getClients = (FnClients)dlsym(h, "MRMediaRemoteGetNowPlayingClients");
        getOrigin = (FnOrigin)dlsym(h, "MRMediaRemoteGetLocalOrigin");
        FnReg reg = (FnReg)dlsym(h, "MRMediaRemoteRegisterForNowPlayingNotifications");
        Class rc = NSClassFromString(@"MRNowPlayingRequest"), pc = NSClassFromString(@"MRPlayerPath");
        if (!getClient || !getClients || !reg || ![rc instancesRespondToSelector:@selector(requestIsPlayingOnQueue:completion:)]
            || ![rc instancesRespondToSelector:@selector(sendCommand:options:queue:completion:)] || ![pc instancesRespondToSelector:@selector(initWithOrigin:client:player:)]) exit(3);

        q = dispatch_queue_create("xiaodao.media", DISPATCH_QUEUE_SERIAL);
        lastArt = [NSMutableDictionary dictionary]; wantArt = [NSMutableDictionary dictionary]; requests = [NSMutableDictionary dictionary];
        // 不在前台的那个播放器用的是另一组通知名，所以按前缀收
        [NSNotificationCenter.defaultCenter addObserverForName:nil object:nil queue:nil usingBlock:^(NSNotification *x) {
            if ([x.name hasPrefix:@"kMRMediaRemote"] && [x.name containsString:@"DidChange"] && ![x.name containsString:@"Volume"] && ![x.name containsString:@"Route"]) schedule();
        }];
        reg(dispatch_get_main_queue());
        schedule();

        [NSThread detachNewThreadWithBlock:^{
            char line[256];
            while (fgets(line, sizeof line, stdin)) {
                @autoreleasepool {
                    NSString *s = [@(line) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                    NSArray *w = [s componentsSeparatedByString:@" "];      // 命令 播放器 [参数]
                    NSNumber *cmd = @{@"toggle": @2, @"pause": @1, @"next": @4, @"prev": @5, @"seek": @24}[w[0]];
                    if (cmd && w.count > 1) dispatch_async(q, ^{
                        NSDictionary *opt = w.count > 2 ? @{@"kMRMediaRemoteOptionPlaybackPosition": @([w[2] doubleValue])} : nil;
                        [requests[w[1]] sendCommand:cmd.unsignedIntValue options:opt queue:q completion:^(id r, NSError *e) { schedule(); }];
                    });
                    schedule();
                }
            }
            exit(0);   // 小岛退出后 stdin 关闭，这里跟着结束，不留残余进程
        }];
        CFRunLoopRun();
    }
}
