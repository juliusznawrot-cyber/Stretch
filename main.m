// Rozciagacz: przelacznik rozciagnietej rozdzielczosci na pasku menu.
// Tworzy wirtualny ekran (np. 1440x1080), robi go glownym i rysuje jego obraz
// rozciagniety na caly wbudowany ekran (zwykle kopiowanie ekranu daje czarne paski).
// Zamkniecie apki zawsze przywraca normalny obraz.
#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <QuartzCore/QuartzCore.h>

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned)w height:(unsigned)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property unsigned hiDPI;
@property(retain) NSArray *modes;
@end
@interface CGVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue;
@property(retain) NSString *name;
@property unsigned maxPixelsWide, maxPixelsHigh, vendorID, productID, serialNum;
@property CGSize sizeInMillimeters;
@property(copy) void (^terminationHandler)(id, id);
@end
@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)s;
@property(readonly) unsigned displayID;
@end

// Ekran do rozciagniecia: glowny (tez zewnetrzny monitor), nigdy nasz wlasny wirtualny.
static CGDirectDisplayID target(void) {
    CGDirectDisplayID m = CGMainDisplayID();
    if (m && CGDisplayVendorNumber(m) != 0x5243) return m;
    uint32_t n = 0; CGDirectDisplayID ids[16];
    CGGetOnlineDisplayList(16, ids, &n);
    for (uint32_t i = 0; i < n; i++) if (CGDisplayVendorNumber(ids[i]) != 0x5243) return ids[i];
    return kCGNullDirectDisplay;
}

// Odswiezanie, na ktorym teraz chodzi ekran.
static int hzOf(CGDirectDisplayID b) {
    CGDisplayModeRef m = CGDisplayCopyDisplayMode(b); double r = m ? CGDisplayModeGetRefreshRate(m) : 0; if (m) CGDisplayModeRelease(m);
    if (r < 1) for (NSScreen *x in NSScreen.screens) if ([x.deviceDescription[@"NSScreenNumber"] unsignedIntValue] == b) r = x.maximumFramesPerSecond;
    return r < 30 ? 60 : (int)lround(r);
}
static BOOL virtualOn(void) {
    uint32_t n = 0; CGDirectDisplayID ids[16]; CGGetOnlineDisplayList(16, ids, &n);
    for (uint32_t i = 0; i < n; i++) if (CGDisplayVendorNumber(ids[i]) == 0x5243) return YES;
    return NO;
}

// Trzy poziomy: szerokosc, wysokosc, nazwa. Im wezszy obraz, tym mocniej sie rozciaga.
static NSArray *levels(void) { return @[@[@1600, @1080, @"Mniej"], @[@1440, @1080, @"Średnio"], @[@1280, @1080, @"Więcej"]]; }
static NSColor *green(void) { return [NSColor colorWithRed:.16 green:.68 blue:.38 alpha:1]; }

// Karta wyboru z ludzikiem pokazujacym, jak szeroko bedzie wygladac postac.
@interface Card : NSControl
@property int idx; @property BOOL picked, hover;
@end
@implementation Card
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *t in self.trackingAreas.copy) [self removeTrackingArea:t];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:self.bounds options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways owner:self userInfo:nil]];
}
- (void)mouseEntered:(NSEvent *)e { self.hover = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)e { self.hover = NO; self.needsDisplay = YES; }
- (void)mouseDown:(NSEvent *)e { }
- (void)mouseUp:(NSEvent *)e { if (NSPointInRect([self convertPoint:e.locationInWindow fromView:nil], self.bounds)) [self sendAction:self.action to:self.target]; }
- (BOOL)isAccessibilityElement { return YES; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityRadioButtonRole; }
- (NSString *)accessibilityLabel { return levels()[self.idx][2]; }
- (id)accessibilityValue { return @(self.picked); }
- (BOOL)accessibilityPerformPress { [self sendAction:self.action to:self.target]; return YES; }
- (void)drawRect:(NSRect)r {
    NSArray *l = levels()[self.idx]; CGFloat W = self.bounds.size.width;
    NSBezierPath *bg = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 1.5, 1.5) xRadius:14 yRadius:14];
    [(self.picked ? [green() colorWithAlphaComponent:.14] : [NSColor.labelColor colorWithAlphaComponent:self.hover ? .09 : .05]) set]; [bg fill];
    if (self.picked) { [green() set]; bg.lineWidth = 2; [bg stroke]; }
    CGFloat k[] = {.85, 1.1, 1.45}, x = k[self.idx], m = W / 2;
    [(self.picked ? green() : NSColor.secondaryLabelColor) set];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(m - 9 * x, 20, 18 * x, 18)] fill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(m - 15 * x, 42, 30 * x, 28) xRadius:7 yRadius:7] fill];
    NSMutableParagraphStyle *c = [NSMutableParagraphStyle new]; c.alignment = NSTextAlignmentCenter;
    [l[2] drawInRect:NSMakeRect(0, 82, W, 20) withAttributes:@{NSFontAttributeName: [NSFont systemFontOfSize:14 weight:NSFontWeightSemibold], NSForegroundColorAttributeName: NSColor.labelColor, NSParagraphStyleAttributeName: c}];
    [[NSString stringWithFormat:@"%@ × %@", l[0], l[1]] drawInRect:NSMakeRect(0, 102, W, 16) withAttributes:@{NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular], NSForegroundColorAttributeName: NSColor.secondaryLabelColor, NSParagraphStyleAttributeName: c}];
}
@end

@interface App : NSObject <NSApplicationDelegate, SCStreamOutput, SCStreamDelegate>
@property NSWindow *cover, *win;
@property NSSwitch *sw;
@property NSTextField *sub;
@property NSArray<Card *> *cards;
@property CALayer *pic;
@property SCStream *stream;
@property id busy;
@property int frames;
@property(atomic) double beat;
@property double lag;
@property NSStatusItem *item;
@property CGVirtualDisplay *virt;
@property int w, h, hz;
@property NSString *why; // co sie nie udalo
@property CGDirectDisplayID real; // ekran, ktory teraz rozciagamy
@property NSTimer *guard;
- (void)toggle:(id)s;
@end
static App *gApp;
static OSStatus hot(EventHandlerCallRef a, EventRef e, void *u) { [gApp toggle:nil]; return noErr; }

@implementation App
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    gApp = self;
    NSInteger lv = [NSUserDefaults.standardUserDefaults objectForKey:@"poziom"] ? [NSUserDefaults.standardUserDefaults integerForKey:@"poziom"] : 1;
    [self setLevel:MIN(MAX(lv, 0), 2)];
    [self buildWindow];
    self.item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    EventTypeSpec t = {kEventClassKeyboard, kEventHotKeyPressed};
    InstallApplicationEventHandler(&hot, 1, &t, NULL, NULL);
    EventHotKeyRef r; EventHotKeyID hid = {'rozc', 1};
    RegisterEventHotKey(kVK_ANSI_R, controlKey | optionKey, hid, GetApplicationEventTarget(), 0, &r);
    [self menu];
    // Straznik: gdy apka stanie na 4 s przy wlaczonym obrazie, konczy sie sama i ekran wraca do normy.
    self.beat = CACurrentMediaTime();
    [NSRunLoop.mainRunLoop addTimer:[NSTimer timerWithTimeInterval:.5 repeats:YES block:^(NSTimer *x) { self.beat = CACurrentMediaTime(); }] forMode:NSRunLoopCommonModes];
    [NSThread detachNewThreadWithBlock:^{ for (;;) { [NSThread sleepForTimeInterval:1]; if (self.cover && CACurrentMediaTime() - self.beat > 4) _exit(2); } }];
    NSArray *a = NSProcessInfo.processInfo.arguments;
    if ([a containsObject:@"--shot"]) { // podglad okienka do plikow, bez ruszania ekranu
        for (NSString *n in @[@"light", @"dark"]) {
            self.win.appearance = [NSAppearance appearanceNamed:[n isEqual:@"dark"] ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
            NSView *v = self.win.contentView.superview; NSBitmapImageRep *b = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
            [v cacheDisplayInRect:v.bounds toBitmapImageRep:b];
            [[b representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[NSString stringWithFormat:@"%@/shot_%@.png", a.lastObject, n] atomically:YES];
        }
        for (Card *c in self.cards) { [c accessibilityPerformPress]; printf("karta %d -> %dx%d zaznaczone %d%d%d\n", c.idx, self.w, self.h, self.cards[0].picked, self.cards[1].picked, self.cards[2].picked); }
        [self choose:1]; [NSApp terminate:nil]; return;
    }
    if (![a containsObject:@"--test"]) [self showWindow];
    if ([a containsObject:@"--zgoda"] && !CGPreflightScreenCaptureAccess()) [self performSelector:@selector(toggle:) withObject:nil afterDelay:.5];
    if ([a containsObject:@"--test"]) {
        printf("zgoda na nagrywanie: %d\n", CGPreflightScreenCaptureAccess()); fflush(stdout);
        if (!CGPreflightScreenCaptureAccess()) { [NSApp terminate:nil]; return; }
        // pelna droga jak u uzytkownika: przelacznik + okienko, ktore samo cofa po 15 s
        NSWindow *anim = [[NSWindow alloc] initWithContentRect:NSMakeRect(300, 300, 80, 80) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        anim.releasedWhenClosed = NO; anim.level = NSFloatingWindowLevel;
        NSProgressIndicator *pi = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(0, 0, 80, 80)]; pi.style = NSProgressIndicatorStyleSpinning; pi.usesThreadedAnimation = YES;
        anim.contentView = pi; [pi startAnimation:nil];
        [self performSelector:@selector(toggle:) withObject:nil afterDelay:.2];
        [NSThread detachNewThreadWithBlock:^{
            int last = 0;
            for (int i = 1; i <= 22; i++) { [NSThread sleepForTimeInterval:1]; int f = self.frames;
                if (i == 3) dispatch_async(dispatch_get_main_queue(), ^{ [anim setFrameOrigin:NSMakePoint(200, 200)]; [anim orderFrontRegardless]; });
                printf("%ds: +%d klatek, okienko %d, wlaczone %d, serce %.1f\n", i, f - last, self.guard != nil, self.virt != nil, CACurrentMediaTime() - self.beat); fflush(stdout); last = f; }
            [NSApp performSelectorOnMainThread:@selector(terminate:) withObject:nil waitUntilDone:NO];
        }];
    }
}
- (void)report:(const char *)l {
    CGDirectDisplayID b = self.real ?: target(); uint32_t n = 0; CGDirectDisplayID ids[16];
    CGGetOnlineDisplayList(16, ids, &n);
    printf("%s: ekranow %u, wbudowany kopiuje %u\n", l, n, CGDisplayMirrorsDisplay(b));
    for (uint32_t i = 0; i < n; i++) { CGDisplayModeRef m = CGDisplayCopyDisplayMode(ids[i]);
        printf("  %u: %zux%zu px %zux%zu flags %x glowny %d\n", ids[i], CGDisplayModeGetWidth(m), CGDisplayModeGetHeight(m), CGDisplayModeGetPixelWidth(m), CGDisplayModeGetPixelHeight(m), CGDisplayModeGetIOFlags(m), CGDisplayIsMain(ids[i])); CGDisplayModeRelease(m); }
    fflush(stdout);
}
- (void)menu {
    BOOL on = self.virt != nil;
    self.item.button.title = on ? @"▭ ON" : @"▭ OFF";
    NSMenu *m = [NSMenu new];
    NSMenuItem *t = [m addItemWithTitle:on ? @"Wyłącz rozciągnięty" : @"Włącz rozciągnięty" action:@selector(toggle:) keyEquivalent:@"r"];
    t.keyEquivalentModifierMask = NSEventModifierFlagControl | NSEventModifierFlagOption; t.target = self; t.state = on;
    [m addItem:NSMenuItem.separatorItem];
    [levels() enumerateObjectsUsingBlock:^(NSArray *s, NSUInteger k, BOOL *stop) {
        NSMenuItem *i = [m addItemWithTitle:[NSString stringWithFormat:@"%@  (%@ × %@)", s[2], s[0], s[1]] action:@selector(pickMenu:) keyEquivalent:@""];
        i.target = self; i.tag = k; i.state = [s[0] intValue] == self.w;
    }];
    [m addItem:NSMenuItem.separatorItem];
    [m addItemWithTitle:@"Pokaż okienko" action:@selector(showWindow) keyEquivalent:@""].target = self;
    [m addItem:NSMenuItem.separatorItem];
    [m addItemWithTitle:@"Zamknij (przywraca normalny obraz)" action:@selector(terminate:) keyEquivalent:@"q"];
    self.item.menu = m;
    self.sw.state = on;
    self.sub.stringValue = on ? [NSString stringWithFormat:@"Włączony, %d Hz", self.hz] : @"Wyłączony";
    for (Card *k in self.cards) { k.picked = [levels()[k.idx][0] intValue] == self.w; k.needsDisplay = YES; }
}
- (void)setLevel:(NSInteger)k { self.w = [levels()[k][0] intValue]; self.h = [levels()[k][1] intValue]; }
- (void)pickMenu:(NSMenuItem *)i { [self choose:i.tag]; }
- (void)pickCard:(Card *)c { [self choose:c.idx]; }
- (void)choose:(NSInteger)k {
    if (self.guard || [levels()[k][0] intValue] == self.w) return;
    BOOL was = self.virt != nil;
    if (was) [self off];
    [self setLevel:k];
    [NSUserDefaults.standardUserDefaults setInteger:k forKey:@"poziom"];
    [self menu];
    if (was) [self performSelector:@selector(toggle:) withObject:nil afterDelay:1];
}
- (void)buildWindow {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 432, 282) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskFullSizeContentView backing:NSBackingStoreBuffered defer:NO];
    w.releasedWhenClosed = NO; w.title = @"Rozciągacz"; w.titlebarAppearsTransparent = YES; w.titleVisibility = NSWindowTitleHidden;
    w.movableByWindowBackground = YES; w.collectionBehavior = NSWindowCollectionBehaviorMoveToActiveSpace;
    [w standardWindowButton:NSWindowMiniaturizeButton].hidden = YES; [w standardWindowButton:NSWindowZoomButton].hidden = YES;
    NSView *v = w.contentView;
    NSTextField *t = [NSTextField labelWithString:@"Rozciągnięty obraz"]; t.font = [NSFont systemFontOfSize:20 weight:NSFontWeightBold]; t.frame = NSMakeRect(24, 208, 300, 26); [v addSubview:t];
    self.sub = [NSTextField labelWithString:@"Wyłączony"]; self.sub.font = [NSFont systemFontOfSize:13]; self.sub.textColor = NSColor.secondaryLabelColor; self.sub.frame = NSMakeRect(24, 188, 300, 18); [v addSubview:self.sub];
    self.sw = [NSSwitch new]; self.sw.controlSize = NSControlSizeLarge; self.sw.target = self; self.sw.action = @selector(flip:); self.sw.accessibilityLabel = @"Rozciągnięty obraz";
    NSSize z = self.sw.fittingSize; self.sw.frame = NSMakeRect(408 - z.width, 212 - z.height / 2, z.width, z.height); [v addSubview:self.sw];
    NSMutableArray *a = [NSMutableArray new];
    for (int i = 0; i < 3; i++) { Card *c = [[Card alloc] initWithFrame:NSMakeRect(24 + i * 132, 44, 120, 128)]; c.idx = i; c.target = self; c.action = @selector(pickCard:); [v addSubview:c]; [a addObject:c]; }
    self.cards = a;
    NSTextField *h = [NSTextField labelWithString:@"Skrót: Control + Option + R"]; h.font = [NSFont systemFontOfSize:11]; h.textColor = NSColor.tertiaryLabelColor; h.alignment = NSTextAlignmentCenter; h.frame = NSMakeRect(24, 15, 384, 15); [v addSubview:h];
    self.win = w;
}
- (void)showWindow {
    [self menu];
    NSRect f = NSScreen.screens.firstObject.visibleFrame; // glowny ekran, nie ten zasloniety
    [self.win setFrameOrigin:NSMakePoint(NSMidX(f) - self.win.frame.size.width / 2, NSMidY(f) - self.win.frame.size.height / 2)];
    [NSApp activateIgnoringOtherApps:YES]; [self.win makeKeyAndOrderFront:nil];
}
- (void)flip:(id)s { [self performSelector:@selector(toggle:) withObject:nil afterDelay:.25]; } // niech przelacznik dojedzie
- (void)toggle:(id)s {
    if (self.guard) { [NSApp abortModal]; return; } // skrot przy otwartym okienku = cofnij
    if (self.virt) { [self off]; return; }
    if (!CGPreflightScreenCaptureAccess()) {
        CGRequestScreenCaptureAccess();
        BOOL moved = [NSBundle.mainBundle.bundlePath containsString:@"/AppTranslocation/"]; // odpalona prosto z Pobranych
        NSAlert *a = [NSAlert new]; a.messageText = moved ? @"Przenieś Stretch do Aplikacji" : @"Potrzebna jedna zgoda";
        a.informativeText = moved ? @"Zamknij Stretch, przeciągnij go z Pobranych do folderu Aplikacje i otwórz stamtąd. Inaczej Mac nie zapamięta zgody."
            : @"Włącz „Stretch” w Ustawienia > Prywatność i ochrona > Nagrywanie ekranu, a potem kliknij „Już włączone”. Apka otworzy się ponownie.\n\nJest włączone, a dalej nie działa? Kliknij „Napraw zgodę”: stara zgoda zniknie i Mac zapyta od nowa.\n\nApka nic nie nagrywa i nigdzie nie wysyła.";
        if (moved) [a addButtonWithTitle:@"OK"];
        else { [a addButtonWithTitle:@"Już włączone"]; [a addButtonWithTitle:@"Napraw zgodę"]; [a addButtonWithTitle:@"Później"]; }
        [NSApp activateIgnoringOtherApps:YES];
        NSModalResponse k = [a runModal];
        if (!moved && k != NSAlertThirdButtonReturn) {
            // Zgoda jest przypisana do konkretnej wersji apki; po podmianie stary wpis trzeba skasowac (tylko nasz).
            NSTask *t = [NSTask new]; t.executableURL = [NSURL fileURLWithPath:@"/bin/sh"];
            t.arguments = @[@"-c", k == NSAlertSecondButtonReturn ? @"sleep 1; /usr/bin/tccutil reset ScreenCapture \"$1\"; /usr/bin/open \"$0\" --args --zgoda" : @"sleep 1; /usr/bin/open \"$0\"", NSBundle.mainBundle.bundlePath, NSBundle.mainBundle.bundleIdentifier ?: @"local.stretch.ekran"];
            [t launchAndReturnError:nil]; [NSApp terminate:nil];
        }
        [self menu]; return;
    }
    [self.win orderOut:nil];
    self.why = nil;
    if (![self on]) { [self off]; [self tell]; return; }
    // przez timer, nie dispatch: okienko odpalone z bloku kolejki zatrzymuje cala glowna kolejke
    [self performSelector:@selector(confirm) withObject:nil afterDelay:1.5];
}
- (void)tell {
    NSAlert *a = [NSAlert new]; a.messageText = @"Nie udało się rozciągnąć obrazu";
    a.informativeText = [NSString stringWithFormat:@"Wrócił normalny obraz.\n\nPowód: %@\nStretch %@, macOS %@", self.why ?: @"nieznany", [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"?", NSProcessInfo.processInfo.operatingSystemVersionString];
    [NSApp activateIgnoringOtherApps:YES]; [a runModal]; [self menu];
}
- (void)confirm {
    if (!self.virt || self.guard) return;
    NSAlert *a = [NSAlert new];
    a.messageText = @"Zostawić ten obraz?";
    a.informativeText = @"Bez kliknięcia sam wróci do normalnego po 15 sekundach.";
    [a addButtonWithTitle:@"Zostaw"]; [a addButtonWithTitle:@"Cofnij"];
    self.guard = [NSTimer timerWithTimeInterval:15 repeats:NO block:^(NSTimer *t) { [NSApp abortModal]; }];
    [NSRunLoop.mainRunLoop addTimer:self.guard forMode:NSModalPanelRunLoopMode];
    [NSApp activateIgnoringOtherApps:YES];
    a.window.level = NSScreenSaverWindowLevel;
    NSModalResponse r = [a runModal];
    [self.guard invalidate]; self.guard = nil;
    if (r != NSAlertFirstButtonReturn) [self off];
}
- (BOOL)on {
    for (int k = 0; k < 20 && virtualOn(); k++) [NSThread sleepForTimeInterval:.1]; // stary moze jeszcze znikac
    if (virtualOn()) { self.why = @"inny Stretch już jest włączony"; return NO; }
    CGDirectDisplayID b = self.real = target();
    uint32_t cnt = 0; CGDirectDisplayID all[16]; CGGetOnlineDisplayList(16, all, &cnt); // przed dodaniem wirtualnego
    size_t bw = CGDisplayPixelsWide(b);
    self.hz = hzOf(b);
    int vhz = self.hz <= 75 ? self.hz * 2 : self.hz; // wolny ekran: dwa razy czestsze klatki = swiezszy obraz
    CGDisplayModeRef was = CGDisplayCopyDisplayMode(b); // kopiowanie potrafi zmienic tryb monitora
    id keep = CFBridgingRelease(was);
    if (!b || !NSClassFromString(@"CGVirtualDisplay")) { self.why = b ? @"ten macOS nie ma wirtualnych ekranów" : @"nie znaleziono ekranu"; return NO; }
    CGVirtualDisplayDescriptor *d = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
    d.queue = dispatch_get_main_queue(); d.name = @"Rozciagacz";
    d.maxPixelsWide = self.w; d.maxPixelsHigh = self.h;
    CGSize mm = CGDisplayScreenSize(b); // niektore monitory podaja 0
    d.sizeInMillimeters = mm.width > 50 && mm.height > 50 ? mm : CGSizeMake(530, 300);
    d.vendorID = 0x5243; d.productID = 0x1000 + self.w; d.serialNum = 1;
    self.virt = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:d];
    if (!self.virt) { self.why = @"system nie utworzył wirtualnego ekranu"; return NO; }
    CGVirtualDisplaySettings *s = [NSClassFromString(@"CGVirtualDisplaySettings") new];
    s.hiDPI = 0;
    BOOL ok = NO;
    for (NSNumber *q in @[@(vhz), @(self.hz), @60]) {
        s.modes = @[[[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:self.w height:self.h refreshRate:q.doubleValue]];
        if ((ok = [self.virt applySettings:s])) break;
    }
    if (!ok) { self.why = @"system odrzucił tę rozdzielczość"; return NO; }
    CGDisplayConfigRef c; CGError e = 1000;
    for (int k = 0; k < 20 && e; k++) {
        [NSThread sleepForTimeInterval:.1];
        if (CGBeginDisplayConfiguration(&c)) continue;
        for (uint32_t i = 0; i < cnt; i++) if (all[i] != b && CGDisplayMirrorsDisplay(all[i]) == b) CGConfigureDisplayMirrorOfDisplay(c, all[i], kCGNullDirectDisplay);
        e = CGConfigureDisplayMirrorOfDisplay(c, b, self.virt.displayID);
        if (e) { CGCancelDisplayConfiguration(c); continue; }
        e = CGCompleteDisplayConfiguration(c, kCGConfigureForAppOnly);
    }
    if (e) { self.why = [NSString stringWithFormat:@"nie da się przełączyć ekranu (kod %d)", e]; return NO; }
    // Kopiowanie przenioslo okna na wirtualny ekran; teraz rozlaczamy i stykamy ekrany tylko rogiem,
    // zeby myszka nie uciekala.
    [NSThread sleepForTimeInterval:.4];
    self.why = @"nie da się ustawić ekranów obok siebie";
    if (CGBeginDisplayConfiguration(&c)) return NO;
    CGConfigureDisplayMirrorOfDisplay(c, b, kCGNullDirectDisplay);
    if (keep) CGConfigureDisplayWithDisplayMode(c, b, (__bridge CGDisplayModeRef)keep, NULL); // rozdzielczosc i herce jak przedtem
    CGConfigureDisplayOrigin(c, self.virt.displayID, 0, 0);
    CGConfigureDisplayOrigin(c, b, self.w, self.h);
    int32_t x = self.w + (int32_t)bw; // pozostale monitory w rzedzie za rozciaganym
    for (uint32_t i = 0; i < cnt; i++) if (all[i] != b && CGDisplayVendorNumber(all[i]) != 0x5243) { CGConfigureDisplayOrigin(c, all[i], x, self.h); x += CGDisplayPixelsWide(all[i]); }
    if (CGCompleteDisplayConfiguration(c, kCGConfigureForAppOnly)) return NO;
    self.busy = [NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiated | NSActivityLatencyCritical reason:@"obraz"];
    [self menu];
    CGVirtualDisplay *v = self.virt;
    dispatch_after(dispatch_time(0, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{ if (self.virt == v) [self draw:b]; });
    return YES;
}
- (void)fail:(NSString *)why { dispatch_async(dispatch_get_main_queue(), ^{ NSLog(@"blad: %@", why); if (!self.virt) return; self.why = why; if (self.guard) [NSApp abortModal]; [self off]; [self performSelector:@selector(tell) withObject:nil afterDelay:.5]; }); }
- (void)draw:(CGDirectDisplayID)b {
    NSScreen *sc = nil;
    for (NSScreen *x in NSScreen.screens) if ([x.deviceDescription[@"NSScreenNumber"] unsignedIntValue] == b) sc = x;
    if (!sc) { [self fail:@"brak ekranu"]; return; }
    NSRect f = sc.frame;
    NSWindow *w = [[NSWindow alloc] initWithContentRect:f styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    w.releasedWhenClosed = NO; w.backgroundColor = NSColor.blackColor; w.opaque = YES; w.ignoresMouseEvents = YES;
    w.level = CGShieldingWindowLevel();
    w.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorStationary | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
    w.contentView.wantsLayer = YES;
    CALayer *p = [CALayer layer];
    p.frame = CGRectMake(0, 0, f.size.width, f.size.height - sc.safeAreaInsets.top); // pod notchem
    p.contentsGravity = kCAGravityResize; p.opaque = YES;
    [w.contentView.layer addSublayer:p];
    [w setFrame:f display:YES]; [w orderFrontRegardless];
    self.cover = w; self.pic = p; self.frames = 0; self.lag = 0;
    CGVirtualDisplay *v = self.virt;
    [SCShareableContent getShareableContentWithCompletionHandler:^(SCShareableContent *sh, NSError *er) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.virt != v) return;
            SCDisplay *d = nil;
            for (SCDisplay *x in sh.displays) if (x.displayID == v.displayID) d = x;
            if (!d) { [self fail:er.localizedDescription ?: @"brak obrazu"]; return; }
            SCStreamConfiguration *k = [SCStreamConfiguration new];
            k.width = self.w; k.height = self.h; k.minimumFrameInterval = kCMTimeZero; k.queueDepth = 3;
            k.pixelFormat = kCVPixelFormatType_32BGRA; k.showsCursor = YES;
            self.stream = [[SCStream alloc] initWithFilter:[[SCContentFilter alloc] initWithDisplay:d excludingWindows:@[]] configuration:k delegate:self];
            [self.stream addStreamOutput:self type:SCStreamOutputTypeScreen sampleHandlerQueue:dispatch_queue_create("obraz", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_USER_INTERACTIVE, 0)) error:nil];
            [self.stream startCaptureWithCompletionHandler:^(NSError *e2) { if (e2) [self fail:e2.localizedDescription]; }];
        });
    }];
}
- (void)stream:(SCStream *)st didOutputSampleBuffer:(CMSampleBufferRef)sb ofType:(SCStreamOutputType)t {
    CVPixelBufferRef px = CMSampleBufferGetImageBuffer(sb);
    if (!px || st != self.stream) return;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    self.pic.contents = (__bridge id)CVPixelBufferGetIOSurface(px);
    [CATransaction commit]; [CATransaction flush];
    self.frames++; self.lag += CACurrentMediaTime() - CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb));
}
- (void)stream:(SCStream *)st didStopWithError:(NSError *)e { if (st == self.stream) [self fail:e.localizedDescription]; }
- (void)off {
    SCStream *st = self.stream; self.stream = nil;
    [st stopCaptureWithCompletionHandler:nil];
    [self.cover orderOut:nil]; self.cover = nil; self.pic = nil;
    if (self.busy) { [NSProcessInfo.processInfo endActivity:self.busy]; self.busy = nil; }
    CGDirectDisplayID b = self.real; self.real = 0; CGDisplayConfigRef c;
    if (b && CGDisplayMirrorsDisplay(b) && !CGBeginDisplayConfiguration(&c)) {
        CGConfigureDisplayMirrorOfDisplay(c, b, kCGNullDirectDisplay);
        CGCompleteDisplayConfiguration(c, kCGConfigureForAppOnly);
    }
    self.virt = nil;
    CGRestorePermanentDisplayConfiguration();
    [self menu];
}
// klik w Docku = okienko
- (BOOL)applicationShouldHandleReopen:(NSApplication *)a hasVisibleWindows:(BOOL)v { if (!self.guard) [self showWindow]; return NO; }
- (void)applicationWillTerminate:(NSNotification *)n { if (self.virt) [self off]; }
@end
int main(int c, const char **v) { @autoreleasepool { NSApplication *a = NSApplication.sharedApplication; App *d = [App new]; a.delegate = d; a.activationPolicy = NSApplicationActivationPolicyAccessory; [a run]; } }
