// DXMT (winemetal.so) ile resmî Wine 11.0 arasında köprü.
//
// DXMT, çizim yüzeyini Wine'ın Mac sürücüsündeki (winemac.so) işlevlerle oluşturur; resmî Wine yapısında bu
// işlevler dışarıya kapalıdır. Köprü, DXMT'nin aradığı `macdrv_functions` tablosunu sağlar ve yüzeyi Wine'ın
// kendi Objective-C sınıflarıyla (WineWindow, WineContentView) oluşturur. Derleme: README.md.
#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>
#import <dlfcn.h>

typedef void *HWND;
typedef struct { int left, top, right, bottom; } RECT;

/// DXMT'nin beklediği ilk dört alan; devamı köprünün kendi bilgisi.
struct win_data {
    HWND hwnd;
    void *cocoa_window, *cocoa_view, *client_cocoa_view;
    HWND root;
    RECT client;      // pencerenin çizim alanı (üst pencerenin çizim alanına göre, piksel)
    RECT rootClient;  // üst pencerenin çizim alanı (piksel)
};

@interface NSView (WineKopru)
- (NSView *)newMetalViewWithDevice:(id<MTLDevice>)device;
@end
@interface NSWindow (WineKopru)
- (void *)hwnd;
- (void)windowDidDrawContent;
@end

// MARK: Wine 11.0 ntuser.h

enum { CallHwndParam_GetClientRect = 14, CallHwndParam_MapWindowPoints = 20, CallHwndParam_GetWinMonitorDpi = 28 };
struct rects_params { RECT *rect; unsigned dpi; };
struct map_params { HWND to; void *points; unsigned count, dpi; };

static HWND (*GetAncestor)(HWND, unsigned);
static uintptr_t (*CallHwndParam)(HWND, uintptr_t, unsigned);

static void load_ntuser(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *lib = NULL;
        // win32u.so genel ad alanına açılmadan yüklenir; adını yüklü dosyalar arasında bul.
        extern uint32_t _dyld_image_count(void);
        extern const char *_dyld_get_image_name(uint32_t);
        for (uint32_t i = 0; i < _dyld_image_count(); i++) {
            const char *name = _dyld_get_image_name(i), *base = name ? strrchr(name, '/') : NULL;
            if (base && !strcmp(base, "/win32u.so")) { lib = dlopen(name, RTLD_NOLOAD | RTLD_LAZY); break; }
        }
        if (!lib) return;
        GetAncestor = dlsym(lib, "NtUserGetAncestor");
        CallHwndParam = dlsym(lib, "NtUserCallHwndParam");
    });
}

// MARK: Görünümler (yalnızca ana iş parçacığında)

@interface ModelPCDXMTYuzey : NSObject {
@public
    struct win_data data;
    NSView *host, *metal;
}
@end
@implementation ModelPCDXMTYuzey
@end

static NSMutableArray<ModelPCDXMTYuzey *> *surfaces;
static NSTimer *timer;

static void on_main(dispatch_block_t block) {
    if ([NSThread isMainThread]) block(); else dispatch_sync(dispatch_get_main_queue(), block);
}

static NSWindow *window_for(HWND hwnd) {
    Class cls = NSClassFromString(@"WineWindow");
    for (NSWindow *window in [NSApp windows])
        if (cls && [window isKindOfClass:cls] && [window hwnd] == hwnd) return window;
    return nil;
}

/// Yüzeyi penceresine yerleştirir; pencere henüz yoksa (program onu sonra gösterecekse) hiçbir şey yapmaz.
static BOOL attach(ModelPCDXMTYuzey *s) {
    if (s->host.window) return YES;
    NSWindow *window = window_for(s->data.root);
    NSView *content = window.contentView;
    if (!content) return NO;

    CGFloat scale = MAX(s->metal.layer.contentsScale, 1);
    RECT c = s->data.client, r = s->data.rootClient;
    NSRect frame = content.bounds;
    // Menü çubuğu, Wine'da içerik görünümünün üst kısmına çizilir.
    CGFloat menu = NSHeight(frame) - (r.bottom - r.top) / scale;
    if (r.bottom <= r.top || menu < 0 || menu > 60) menu = 0;
    if (s->data.hwnd == s->data.root) {
        frame.origin.y += menu;
        frame.size.height -= menu;
    } else if (c.right > c.left && c.bottom > c.top) {
        frame = NSMakeRect(c.left / scale, c.top / scale + menu, (c.right - c.left) / scale, (c.bottom - c.top) / scale);
    }
    s->host.frame = frame;
    // Kenar boşlukları sabit kalır, yüzey pencereyle birlikte büyür.
    s->host.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    content.autoresizesSubviews = YES;
    [content addSubview:s->host];
    [window windowDidDrawContent];
    return YES;
}

static void watch(void) {
    if (timer) return;
    timer = [NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *t) {
        if (!surfaces.count) { [timer invalidate]; timer = nil; return; }
        for (ModelPCDXMTYuzey *s in surfaces) attach(s);
    }];
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
}

// MARK: DXMT'nin çağırdığı işlevler

static struct win_data *get_win_data(HWND hwnd) {
    load_ntuser();
    struct win_data *d = calloc(1, sizeof *d);
    d->hwnd = hwnd;
    d->root = GetAncestor ? GetAncestor(hwnd, 2 /* GA_ROOT */) : NULL;
    if (!d->root) d->root = hwnd;
    d->client_cocoa_view = d;
    if (CallHwndParam) {
        unsigned dpi = (unsigned)CallHwndParam(hwnd, 2 /* MDT_RAW_DPI */, CallHwndParam_GetWinMonitorDpi);
        struct rects_params client = { &d->client, dpi }, root = { &d->rootClient, dpi };
        struct map_params map = { d->root, &d->client, 2, dpi };
        CallHwndParam(hwnd, (uintptr_t)&client, CallHwndParam_GetClientRect);
        CallHwndParam(d->root, (uintptr_t)&root, CallHwndParam_GetClientRect);
        if (d->root != hwnd) CallHwndParam(hwnd, (uintptr_t)&map, CallHwndParam_MapWindowPoints);
    }
    return d;
}

static void release_win_data(struct win_data *d) { free(d); }

static void *create_view(struct win_data *d, id<MTLDevice> device) {
    __block NSView *result = nil;
    on_main(^{ @autoreleasepool {
        Class cls = NSClassFromString(@"WineContentView");
        if (![cls instancesRespondToSelector:@selector(newMetalViewWithDevice:)]) return;
        ModelPCDXMTYuzey *s = [[ModelPCDXMTYuzey alloc] init];
        s->data = *d;
        NSRect frame = NSMakeRect(0, 0, MAX(d->client.right - d->client.left, 1), MAX(d->client.bottom - d->client.top, 1));
        s->host = [[cls alloc] initWithFrame:frame];
        s->metal = [s->host newMetalViewWithDevice:device];
        result = s->metal;
        if (!surfaces) surfaces = [[NSMutableArray alloc] init];
        [surfaces addObject:s];
        [s release];
        attach(s);
        watch();
    } });
    return result;
}

static void *get_layer(NSView *view) {
    __block CALayer *layer = nil;
    on_main(^{ layer = view.layer; });
    return layer;
}

static void release_view(NSView *view) {
    on_main(^{ @autoreleasepool {
        for (ModelPCDXMTYuzey *s in [[surfaces copy] autorelease]) {
            if (s->metal != view) continue;
            [s->metal removeFromSuperview];
            [s->host removeFromSuperview];
            [s->metal release];
            [s->host release];
            [surfaces removeObjectIdenticalTo:s];
        }
    } });
}

static void init_display_devices(BOOL force) {}
static void *get_cocoa_window(HWND hwnd, BOOL require_on_screen) {
    __block void *window = NULL;
    on_main(^{ window = window_for(hwnd); });
    return window;
}
static void *create_device(void) { return MTLCreateSystemDefaultDevice(); }
static void release_device(id device) { [device release]; }

/// Sıra, DXMT v0.81'in `struct macdrv_functions_t` tanımıyla aynıdır.
__attribute__((visibility("default"))) struct { void *functions[10]; } macdrv_functions = {{
    init_display_devices, get_win_data, release_win_data, get_cocoa_window, create_device,
    release_device, create_view, get_layer, release_view, on_main,
}};
