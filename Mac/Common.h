#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#include "../Engine/Quick.hpp"
#include <memory>
#define SQ_BUNDLE @"local.flowquick.inputmethod.FlowQuick"
#define SQ_MODE @"local.flowquick.inputmethod.FlowQuick.Quick"
#define SQ_VERSION @"1.3.5"
#define SQ_FILE @"FlowQuick.app"
static inline NSString *SQText(const std::string &text) {
    return [NSString stringWithUTF8String:text.c_str()] ?: @"";
}
static inline NSColor *SQColor(unsigned int rgb) {
    return [NSColor colorWithSRGBRed:((rgb>>16)&255)/255.0 green:((rgb>>8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
}
// A freshly launched preview can briefly get nil for a requested system
// font. Fall back to normal text and never put nil into a dictionary literal.
static inline NSDictionary *SQAttributes(NSFont *font,NSColor *color=nil,NSParagraphStyle *style=nil) {
    NSMutableDictionary *values=[NSMutableDictionary dictionaryWithCapacity:3];
    values[NSFontAttributeName]=font?:[NSFont systemFontOfSize:NSFont.systemFontSize];
    if(color) values[NSForegroundColorAttributeName]=color;
    if(style) values[NSParagraphStyleAttributeName]=style;
    return values;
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
@property(nonatomic) BOOL leftShiftEnabled;
@property(nonatomic) BOOL controlEnabled;
- (instancetype)initWithPersistence:(BOOL)persist;
// A tap is only complete on release. Never consume the modifier itself.
- (BOOL)observeModifierTap:(NSEvent *)event;
- (void)cancelModifierTap;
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
