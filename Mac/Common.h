#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#include "../Engine/Quick.hpp"
#include <memory>
#define SQ_BUNDLE @"local.flowquick.inputmethod.FlowQuick"
#define SQ_MODE @"local.flowquick.inputmethod.FlowQuick.Quick"
#define SQ_VERSION @"1.2.1"
#define SQ_FILE @"FlowQuick.app"
static inline NSString *SQText(const std::string &text) {
    return [NSString stringWithUTF8String:text.c_str()] ?: @"";
}
static inline NSColor *SQColor(unsigned int rgb) {
    return [NSColor colorWithSRGBRed:((rgb>>16)&255)/255.0 green:((rgb>>8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
}
static inline NSString *SQRootPath() {
    NSString *p = NSBundle.mainBundle.resourcePath;
    if (![NSFileManager.defaultManager fileExistsAtPath:[p stringByAppendingPathComponent:@"Quick.tsv"]])
        p = [p stringByAppendingPathComponent:SQ_FILE @"/Contents/Resources"];
    return p;
}
quick::Dictionary &SQDictionary();
std::string SQKey(NSEvent *event);
@interface SQModel : NSObject {
@public
    std::unique_ptr<quick::Session> state;
}
@property(nonatomic) BOOL classic;
- (instancetype)initWithPersistence:(BOOL)persist;
- (quick::Result)input:(const std::string &)key;
- (quick::Result)pick:(NSUInteger)index;
- (void)saveSettings;
- (void)syncSettings;
- (void)resetCounts;
- (void)saveVocabulary;
- (void)removeKeys:(NSArray<NSString *> *)keys phrases:(BOOL)phrases;
@end
void SQManageVocabulary(SQModel *model);
@interface SQBar : NSView
@property(nonatomic, copy) void (^onAction)(NSInteger slot);
@property(nonatomic, readonly) CGFloat desiredWidth;
@property(nonatomic, readonly) CGFloat desiredHeight;
- (void)displayState:(SQModel *)model;
@end
