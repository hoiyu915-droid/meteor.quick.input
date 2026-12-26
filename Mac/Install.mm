#import "Common.h"
#import "Install.h"
#import <Security/Security.h>

void SQPump(NSTimeInterval seconds) {
    NSDate *end=[NSDate dateWithTimeIntervalSinceNow:seconds];
    while(end.timeIntervalSinceNow>0) {
        @autoreleasepool {
            NSDate *tick=[NSDate dateWithTimeIntervalSinceNow:MIN(0.015,end.timeIntervalSinceNow)];
            NSEvent *event=[NSApp nextEventMatchingMask:NSEventMaskAny untilDate:tick inMode:NSDefaultRunLoopMode dequeue:YES];
            if(event) [NSApp sendEvent:event];
        }
    }
}
NSString *SQDestination(void) {
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Input Methods/" SQ_FILE];
}
static id property(id input,CFStringRef k) {
    return input?(__bridge id)TISGetInputSourceProperty((__bridge TISInputSourceRef)input,k):nil;
}
NSString *SQCurrentID(void) {
    id current=CFBridgingRelease(TISCopyCurrentKeyboardInputSource());
    return [property(current,kTISPropertyInputSourceID) copy]?:@"";
}
static NSArray *sources() { return CFBridgingRelease(TISCreateInputSourceList(NULL,true)); }
id SQSource(NSString *sourceID) {
    for(id s in sources()) {
        if([property(s,kTISPropertyInputSourceID) isEqual:sourceID]) return s;
        if([sourceID isEqual:SQ_MODE] && [property(s,kTISPropertyBundleID) isEqual:SQ_BUNDLE] &&
           [property(s,kTISPropertyInputModeID) isEqual:SQ_MODE]) return s;
    }
    return nil;
}
static BOOL enabled(id source) { return [property(source,kTISPropertyInputSourceIsEnabled) boolValue]; }
static BOOL selectable(id source) { return [property(source,kTISPropertyInputSourceIsSelectCapable) boolValue]; }
BOOL SQReady(void) {
    id s=SQSource(SQ_MODE);
    if(!enabled(s)||!selectable(s)||!enabled(SQSource(SQ_BUNDLE))) return NO;
    NSArray *active=CFBridgingRelease(TISCreateInputSourceList(NULL,false));
    for(id source in active) {
        if([property(source,kTISPropertyBundleID) isEqual:SQ_BUNDLE] &&
           [property(source,kTISPropertyInputModeID) isEqual:SQ_MODE]) return YES;
    }
    return NO;
}
BOOL SQSelect(NSString *sourceID) {
    if([SQCurrentID() isEqual:sourceID]) return YES;
    id s=SQSource(sourceID);
    if(!s || !enabled(s) || !selectable(s)) return NO;
    NSString *actualID=[property(s,kTISPropertyInputSourceID) copy];
    OSStatus result=TISSelectInputSource((__bridge TISInputSourceRef)s);
    fprintf(stderr,"TISSelectInputSource(%s) status=%d, active=%d\n",actualID.UTF8String,(int)result,(int)NSApp.active);
    if(result!=noErr) return NO;
    for(int i=0;i<30;i++) {
        SQPump(.035);
        if([SQCurrentID() isEqual:actualID]) return YES;
    }
    return NO;
}
void SQReport(void) {
    printf("current=%s\n",SQCurrentID().UTF8String);
    for (id source in sources()) {
        if(![property(source,kTISPropertyBundleID) isEqual:SQ_BUNDLE] &&
           ![property(source,kTISPropertyInputSourceID) hasPrefix:SQ_BUNDLE]) continue;
        printf("id=%s mode=%s name=%s enabled=%d selectable=%d\n",
            [property(source,kTISPropertyInputSourceID) UTF8String],
            [property(source,kTISPropertyInputModeID) UTF8String]?:"-",
            [property(source,kTISPropertyLocalizedName) UTF8String],enabled(source),selectable(source));
    }
    fflush(stdout);
}

static BOOL validBundle(NSString *path) {
    NSBundle *bundle=[NSBundle bundleWithPath:path];
    if(![bundle.bundleIdentifier isEqual:SQ_BUNDLE] || ![bundle.executablePath.lastPathComponent isEqual:@"FlowQuick"]) return NO;
    SecStaticCodeRef code=NULL;
    OSStatus status=SecStaticCodeCreateWithPath((__bridge CFURLRef)bundle.bundleURL,kSecCSDefaultFlags,&code);
    if(status==errSecSuccess && code) status=SecStaticCodeCheckValidity(code,kSecCSStrictValidate|kSecCSCheckAllArchitectures,NULL);
    if(code) CFRelease(code);
    return status==errSecSuccess;
}

NSString *SQInstall(NSString *bundlePath) {
    NSFileManager *fm=NSFileManager.defaultManager;
    NSString *target=SQDestination();
    NSString *folder=target.stringByDeletingLastPathComponent;
    if(!validBundle(bundlePath)) return @"安裝來源的簽章或識別碼無效，未進行安裝。";
    NSError *err=nil;
    if(![fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:&err])
        return err.localizedDescription;
    if([fm fileExistsAtPath:target]) {
        // Never overwrite another copy or a user's edited installation.
        if(!validBundle(target) || ![fm contentsEqualAtPath:[target stringByAppendingPathComponent:@"Contents/MacOS/FlowQuick"]
                                                 andPath:[bundlePath stringByAppendingPathComponent:@"Contents/MacOS/FlowQuick"]])
            return @"這個帳號已有不同版本的 FlowQuick.app，已保留原檔。請先將舊版移出「Input Methods」再安裝。";
    } else {
        NSString *stage=[folder stringByAppendingPathComponent:[@".FlowQuick-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        if(![fm copyItemAtPath:bundlePath toPath:stage error:&err]) return err.localizedDescription;
        if(!validBundle(stage) || ![fm moveItemAtPath:stage toPath:target error:&err]) {
            [fm removeItemAtPath:stage error:nil];
            return err.localizedDescription?:@"安裝副本未通過驗證。";
        }
    }
    NSURL *installed=[NSURL fileURLWithPath:target isDirectory:YES];
    LSRegisterURL((__bridge CFURLRef)installed,true);
    if(SQReady()) return nil;
    OSStatus reg=TISRegisterInputSource((__bridge CFURLRef)[NSURL fileURLWithPath:target isDirectory:YES]);
    if(reg!=noErr && !SQSource(SQ_BUNDLE)) return [NSString stringWithFormat:@"已複製輸入法。系統登記回傳 %d，請登出再登入，然後在「鍵盤」設定加入速成連打。",(int)reg];
    for(NSString *sourceID in @[SQ_BUNDLE,SQ_MODE]) {
        if(SQReady()) return nil;
        for(int i=0;i<25 && !SQSource(sourceID);++i) SQPump(.04);
        id source=SQSource(sourceID);
        if(!source||enabled(source)) continue;
        OSStatus error=TISEnableInputSource((__bridge TISInputSourceRef)source);
        fprintf(stderr,"TISEnableInputSource(%s) status=%d\n",sourceID.UTF8String,(int)error);
        if(error!=noErr && !enabled(SQSource(sourceID)))
            return [NSString stringWithFormat:@"已複製輸入法。系統啟用回傳 %d，請在「鍵盤」設定加入速成連打。",(int)error];
        SQPump(.1);
    }
    for(int i=0;i<15 && !SQReady();++i) SQPump(.05);
    return SQReady()?nil:@"已複製輸入法。請在「系統設定 → 鍵盤 → 文字輸入 → 編輯」加入「速成連打」。若清單尚未更新，請重新登入。";
}
