#import "Common.h"
#include <stdexcept>
using namespace quick;
Dictionary &SQDictionary() {
    static Dictionary dictionary(
        [[SQRootPath() stringByAppendingPathComponent:@"Quick.tsv"] fileSystemRepresentation],
        [[SQRootPath() stringByAppendingPathComponent:@"english.txt"] fileSystemRepresentation]);
    return dictionary;
}

std::string SQKey(NSEvent *event) {
    if (!event || event.type!=NSEventTypeKeyDown) return {};
    const NSEventModifierFlags f=event.modifierFlags;
    if (f & (NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption)) return {};
    bool shift=(f & NSEventModifierFlagShift)!=0;
    switch(event.keyCode) {
        case kVK_Return: case kVK_ANSI_KeypadEnter: return shift?"raw":"return";
        case kVK_Delete: return "delete";
        case kVK_Escape: return "esc";
        case kVK_LeftArrow: return "left";
        case kVK_RightArrow: return "right";
        case kVK_DownArrow: case kVK_PageDown: return "next";
        case kVK_UpArrow: case kVK_PageUp: return "previous";
        case kVK_Space: return shift?"previous":" ";
        case kVK_Tab: return shift?"left":"right";
        default: break;
    }
    NSString *text=event.characters;
    if (text.length==1 && [text characterAtIndex:0]>=32 && [text characterAtIndex:0]<127)
        return text.UTF8String;
    return {};
}

namespace {
Counts &sharedCounts() {
    static Counts counts;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSDictionary *record=[NSUserDefaults.standardUserDefaults dictionaryForKey:@"ChoiceCounts"];
        for(NSString *item in record) {
            if([item isKindOfClass:NSString.class] && [record[item] isKindOfClass:NSNumber.class] &&
               [item containsString:@"|"] && item.length<100)
                counts[item.UTF8String]=std::min(10000u,[record[item] unsignedIntValue]);
        }
    });
    return counts;
}
PhraseTrials &sharedTrials() {
    static PhraseTrials pending;
    return pending;
}
PhraseBook &sharedPhrases() {
    static PhraseBook words;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSDictionary *saved=[NSUserDefaults.standardUserDefaults dictionaryForKey:@"PersonalPhrases"];
        for(NSString *item in saved) {
            if(words.size()>=Session::maxPhrases) break;
            if(![item isKindOfClass:NSString.class] || item.length>40) continue;
            NSArray *parts=[item componentsSeparatedByString:@"|"];
            NSArray *data=saved[item];
            if(parts.count!=2 || ![data isKindOfClass:NSArray.class] || data.count!=2 ||
               ![data[0] isKindOfClass:NSNumber.class] || ![data[1] isKindOfClass:NSNumber.class]) continue;
            Phrase word{[parts[0] UTF8String],[parts[1] UTF8String],
                        [data[0] unsignedIntValue],[data[1] unsignedIntValue]};
            if(word.uses>=2 && SQDictionary().validPhrase(word)) words.emplace(item.UTF8String,word);
        }
    });
    return words;
}
}
@implementation SQModel {
    BOOL _persist;
    NSEventModifierFlags _heldModifiers;
    unsigned short _tapCode; // zero when unarmed
    NSTimeInterval _tapStarted;
    uint64_t _controlActivity;
    Counts _temporary;
}
- (instancetype)initWithPersistence:(BOOL)persist {
    if((self=[super init])) {
        _persist=persist;
        _leftShiftEnabled=YES;
        _controlEnabled=YES;
        state=std::make_unique<Session>(SQDictionary(),persist?sharedCounts():_temporary,
                                        persist?&sharedPhrases():nullptr,persist?&sharedTrials():nullptr);
        [self syncSettings];
    }
    return self;
}
- (void)cancelModifierTap {
    _heldModifiers=0;
    _tapCode=0;
}
// AppKit and macOS may handle a Control shortcut before the input method
// sees the key or click. Compare only aggregate counts at press and release.
// No event tap, key identities, text or polling.
- (uint64_t)shortcutEventCount {
    uint64_t total=0;
    for(auto type:{kCGEventKeyDown,kCGEventLeftMouseDown,kCGEventRightMouseDown,kCGEventOtherMouseDown})
        total+=CGEventSourceCounterForEventType(kCGEventSourceStateCombinedSessionState,type);
    return total;
}
- (BOOL)observeModifierTap:(NSEvent *)event {
    if(event.type!=NSEventTypeFlagsChanged) {
        _tapCode=0;
        return NO;
    }
    const auto code=event.keyCode;
    const BOOL control=code==kVK_Control || code==kVK_RightControl;
    const auto previous=_heldModifiers;
    _heldModifiers=event.modifierFlags & (NSEventModifierFlagShift | NSEventModifierFlagControl |
        NSEventModifierFlagOption | NSEventModifierFlagCommand | NSEventModifierFlagFunction);
    if(!(control ? _controlEnabled : code==kVK_Shift && _leftShiftEnabled)) {
        _tapCode=0;
        return NO;
    }
    // The flags merge both sides. Arm only from rest and require a matching
    // physical key on release. Overlapping modifiers cancel the whole chord.
    const auto expected=control ? NSEventModifierFlagControl : NSEventModifierFlagShift;
    if(_heldModifiers==expected && !previous) {
        _tapCode=code;
        _tapStarted=event.timestamp;
        if(control) _controlActivity=[self shortcutEventCount];
        return NO;
    }
    if(_heldModifiers==expected && previous==expected && _tapCode==code) return NO;
    const BOOL tap=_tapCode==code && previous==expected && !_heldModifiers &&
        event.timestamp>=_tapStarted && event.timestamp<=_tapStarted+0.30;
    _tapCode=0;
    return tap && (!control || _controlActivity==[self shortcutEventCount]);
}
- (void)syncSettings {
    [self cancelModifierTap];
    if(!_persist) return;
    NSUserDefaults *ud=NSUserDefaults.standardUserDefaults;
    self.classic=[ud boolForKey:@"ClassicPanel"];
    self.leftShiftEnabled=![ud boolForKey:@"DisableLeftShift"];
    self.controlEnabled=![ud boolForKey:@"DisableControl"];
    state->spaceSelectsFirst=[ud boolForKey:@"SpaceSelectsFirst"];
    state->learning=![ud boolForKey:@"DisableLearning"];
    state->correction=![ud boolForKey:@"DisableCorrection"];
    state->missing=![ud boolForKey:@"DisableMissing"];
    state->extensions=![ud boolForKey:@"DisableExtensions"];
    state->associations=![ud boolForKey:@"DisableAssociations"];
    state->variants=![ud boolForKey:@"DisableVariants"];
    if(!state->associations) state->dismissAssociations();
    state->learnPhrases=![ud boolForKey:@"DisablePhrases"];
    if(!state->learnPhrases) state->clearTrials();
    state->mixed=![ud boolForKey:@"DisableMixed"];
}
- (void)saveSettings {
    if(!_persist) return;
    NSUserDefaults *ud=NSUserDefaults.standardUserDefaults;
    [ud setBool:self.classic forKey:@"ClassicPanel"];
    [ud setBool:!self.leftShiftEnabled forKey:@"DisableLeftShift"];
    [ud setBool:!self.controlEnabled forKey:@"DisableControl"];
    [ud setBool:state->spaceSelectsFirst forKey:@"SpaceSelectsFirst"];
    [ud setBool:!state->learning forKey:@"DisableLearning"];
    [ud setBool:!state->correction forKey:@"DisableCorrection"];
    [ud setBool:!state->missing forKey:@"DisableMissing"];
    [ud setBool:!state->extensions forKey:@"DisableExtensions"];
    [ud setBool:!state->associations forKey:@"DisableAssociations"];
    [ud setBool:!state->variants forKey:@"DisableVariants"];
    [ud setBool:!state->learnPhrases forKey:@"DisablePhrases"];
    [ud setBool:!state->mixed forKey:@"DisableMixed"];
}
- (void)resetCounts {
    state->counts.clear();
    if(_persist) [NSUserDefaults.standardUserDefaults removeObjectForKey:@"ChoiceCounts"];
    state->refresh();
}
- (void)removeKeys:(NSArray<NSString *> *)keys phrases:(BOOL)phrases {
    for(NSString *key in keys) {
        if(phrases) state->forgetPhrase(key.UTF8String);
        else state->counts.erase(key.UTF8String);
    }
    state->breakSequence();
    state->refresh();
    [self saveVocabulary];
}
- (void)saveVocabulary {
    if(!_persist) return;
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *values=[NSMutableDictionary dictionary];
    for(const auto &entry:state->counts) values[SQText(entry.first)]=@(entry.second);
    if(values.count) [prefs setObject:values forKey:@"ChoiceCounts"];
    else [prefs removeObjectForKey:@"ChoiceCounts"];
    NSMutableDictionary *words=[NSMutableDictionary dictionary];
    for(const auto &p:state->phrases) if(p.second.uses>=2)
        words[SQText(p.first)]=@[@(p.second.cuts),@(p.second.uses)];
    if(words.count) [prefs setObject:words forKey:@"PersonalPhrases"];
    else [prefs removeObjectForKey:@"PersonalPhrases"];
}
- (void)persistChoice:(const Result &)r {
    if(!_persist || (r.learn.empty() && !r.phrasesChanged)) return;
    // Save known dictionary choices and short, validated pairs of selected
    // items. No raw composition, surrounding text or English strings.
    static BOOL pending=NO;
    if(pending) return;
    pending=YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        pending=NO;
        [self saveVocabulary];
    });
}
- (Result)input:(const std::string &)key {
    Result r=state->key(key);
    [self persistChoice:r];
    return r;
}
- (Result)pick:(NSUInteger)index {
    Result r=state->choose(index);
    [self persistChoice:r];
    return r;
}
@end

static void textLine(NSString *text, NSRect frame, NSFont *font, NSColor *color, NSTextAlignment align=NSTextAlignmentLeft) {
    NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];
    style.alignment=align;
    style.lineBreakMode=NSLineBreakByTruncatingTail;
    NSDictionary *attributes=SQAttributes(font,color,style);
    CGFloat height=ceil([text sizeWithAttributes:attributes].height);
    frame.origin.y+=round((frame.size.height-height)/2);
    frame.size.height=height+1;
    [text drawInRect:frame withAttributes:attributes];
}
static void strip(NSRect r,unsigned c) { [SQColor(c) setFill]; NSRectFill(r); }
static void bevel(NSRect r,bool raised) {
    for(int i=0;i<2;i++){
        unsigned hi=i?0xe5e5e5:0xffffff, lo=i?0x919191:0x484848;
        if(!raised) std::swap(hi,lo);
        strip(NSMakeRect(NSMinX(r),NSMinY(r),NSWidth(r),1),hi);
        strip(NSMakeRect(NSMinX(r),NSMinY(r),1,NSHeight(r)),hi);
        strip(NSMakeRect(NSMinX(r),NSMaxY(r)-1,NSWidth(r),1),lo);
        strip(NSMakeRect(NSMaxX(r)-1,NSMinY(r),1,NSHeight(r)),lo);
        r=NSInsetRect(r,1,1);
    }
}

@interface SQCell : NSButton
@property(nonatomic) NSInteger slot;
@property(nonatomic) BOOL highlightedChoice, corrected, extended, exactPhrase, navigation, classic;
@property(nonatomic, copy) NSString *caption;
@end
@implementation SQCell
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)acceptsFirstResponder { return NO; }
- (void)drawRect:(NSRect)dirtyRect {
    NSRect b=self.bounds;
    if(!_classic) {
        BOOL sel=_highlightedChoice || self.highlighted;
        if(_navigation) {
            if(self.highlighted) {
                [NSColor.quaternaryLabelColor setFill];
                [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b,1,1) xRadius:4 yRadius:4] fill];
            }
            NSBezierPath *arrow=[NSBezierPath bezierPath];
            CGFloat midX=NSMidX(b),midY=NSMidY(b),rise=_slot==-1?1.8:-1.8;
            [arrow moveToPoint:NSMakePoint(midX-3.8,midY+rise)];
            [arrow lineToPoint:NSMakePoint(midX,midY-rise)];
            [arrow lineToPoint:NSMakePoint(midX+3.8,midY+rise)];
            arrow.lineWidth=1.45; arrow.lineCapStyle=NSLineCapStyleRound;
            arrow.lineJoinStyle=NSLineJoinStyleRound;
            [NSColor.secondaryLabelColor setStroke]; [arrow stroke];
            return;
        }
        if(sel) {
            [NSColor.selectedContentBackgroundColor setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b,1,0) xRadius:6 yRadius:6] fill];
        }
        NSColor *ink=sel?NSColor.alternateSelectedControlTextColor:NSColor.labelColor;
        NSColor *number=sel?[ink colorWithAlphaComponent:.83]:NSColor.secondaryLabelColor;
        NSFont *wordFont=[NSFont systemFontOfSize:18 weight:NSFontWeightRegular];
        CGFloat wordWidth=ceil([_caption sizeWithAttributes:SQAttributes(wordFont)].width);
        if(wordWidth>NSWidth(b)-22) {
            wordFont=[NSFont systemFontOfSize:MAX(14,floor(18*(NSWidth(b)-22)/MAX(1,wordWidth)))];
            wordWidth=ceil([_caption sizeWithAttributes:SQAttributes(wordFont)].width);
        }
        CGFloat left=MAX(4,round((NSWidth(b)-wordWidth-15)/2));
        textLine([NSString stringWithFormat:@"%ld",(long)(_slot+1)],NSMakeRect(left,1,10,NSHeight(b)-2),
            [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightMedium],number,NSTextAlignmentCenter);
        textLine(_caption,NSMakeRect(left+14,-.5,NSWidth(b)-left-18,NSHeight(b)),wordFont,ink);
        if(_extended) {
            [(sel?[ink colorWithAlphaComponent:.85]:NSColor.secondaryLabelColor) setFill];
            NSRectFill(NSMakeRect(left+2.5,NSHeight(b)-5.5,5,1));
            NSRectFill(NSMakeRect(left+4.5,NSHeight(b)-7.5,1,5));
        } else if(_corrected) {
            [(sel?[ink colorWithAlphaComponent:.85]:NSColor.secondaryLabelColor) setFill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(left+3.5,NSHeight(b)-7,3,3)] fill];
        }
        return;
    }
    if(_navigation) {
        strip(b,0xd7d7d7); bevel(b,!self.highlighted);
        textLine(_caption,b,[NSFont systemFontOfSize:12 weight:NSFontWeightBold],SQColor(0x1b2738),NSTextAlignmentCenter);
        return;
    }
    BOOL sel=_highlightedChoice||self.highlighted;
    strip(b,sel?0x092f84:0xffffff);
    NSColor *ink=SQColor(sel?0xffffff:(_exactPhrase?0x006c79:0x14171d));
    textLine([NSString stringWithFormat:@"%ld",(long)(_slot+1)],NSMakeRect(1,1,18,b.size.height-2),
             [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightMedium],SQColor(sel?0xdfeaff:0x5a6270),NSTextAlignmentCenter);
    textLine(_caption,NSMakeRect(20,0,b.size.width-23,b.size.height),[NSFont systemFontOfSize:21 weight:NSFontWeightMedium],ink);
    if(_extended) {
        [ink setFill];
        NSRectFill(NSMakeRect(12,6,6,1)); NSRectFill(NSMakeRect(14.5,3.5,1,6));
    } else if(_corrected) {
        [SQColor(sel?0xffdd82:0xb46b11) setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(15,5,4,4)] fill];
    }
}
@end

@implementation SQBar {
    NSMutableArray<SQCell *> *_cells;
    SQCell *_prev,*_next;
    NSString *_header,*_pages,*_emptyHelp;
    CGFloat _sizes[9];
    NSInteger _count;
    CGFloat _desiredWidth;
    BOOL _classic;
}
- (BOOL)isFlipped { return YES; }
- (CGFloat)desiredWidth { return _desiredWidth; }
- (CGFloat)desiredHeight { return _classic ? 72 : 60; }
- (SQCell *)button:(NSInteger)slot caption:(NSString *)caption {
    SQCell *b=[[SQCell alloc] initWithFrame:NSZeroRect];
    b.slot=slot; b.caption=caption; b.navigation=slot<0;
    b.target=self; b.action=@selector(click:); b.bordered=NO;
    b.focusRingType=NSFocusRingTypeNone;
    [b setAccessibilityLabel:caption];
    [self addSubview:b]; return b;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if((self=[super initWithFrame:frame])) {
        _cells=[NSMutableArray array];
        for(int i=0;i<9;i++) [_cells addObject:[self button:i caption:@""]];
        _prev=[self button:-1 caption:@"◀"]; [_prev setAccessibilityLabel:@"上一頁"];
        _next=[self button:-2 caption:@"▶"]; [_next setAccessibilityLabel:@"下一頁"];
        _header=@"速成連打"; _pages=@"";
    }
    return self;
}
- (void)click:(SQCell *)b { if(self.onAction) self.onAction(b.slot); }
- (void)displayState:(SQModel *)model {
    Session &s=*model->state;
    _classic=model.classic;
    _prev.classic=_next.classic=_classic;
    [_prev setNeedsDisplay:YES]; [_next setNeedsDisplay:YES];
    _header=s.raw.empty() ? (s.latin?@"英文直打":@"速成連打　 ·　 輸入字母即可選字") :
        [NSString stringWithFormat:@"%@    %@",SQText(s.raw),SQText(roots(s.raw))];
    _emptyHelp=s.latin?@"空白輸入空格　　1–9 輸入數字　　標點使用半形":
        (_classic?@"1–9 選字　　空白換頁　　↵ 確認　　Esc 取消":@"1–9 選字　　空白或 ↓ 翻頁　　↵ 確認　　Esc 取消");
    if(!s.choices.empty() && s.choices.front().kind==Kind::Combined)
        _header=[NSString stringWithFormat:@"%@    %@",SQText(s.raw),SQText(s.choices.front().code)];
    if(!s.choices.empty() && s.choices.front().kind==Kind::Literal)
        _header=[NSString stringWithFormat:@"%@    英文",SQText(s.raw)];
    _pages=s.pages() ? [NSString stringWithFormat:@"0 原文     %zu / %zu",s.page()+1,s.pages()] : @"";
    if(s.punctuating()) {
        _header=@"標點　　1 全形　　2 半形　　繼續打字即可確認";
        _pages=@"Esc 取消";
    } else if(s.associating()) {
        _header=[NSString stringWithFormat:@"聯想　%@　 ·　1–9 接字　　Esc 收起",SQText(s.associationContext())];
        _pages=s.pages()>1?[NSString stringWithFormat:@"空白翻頁   %zu / %zu",s.page()+1,s.pages()]:@"";
    }
    // The panel stays the same width across roots, words, short pages and
    // English runs. Only the screen's visible frame may reduce its width.
    _desiredWidth=_classic?698:620; _count=0;
    if(s.selected<s.choices.size()) {
        const auto &choice=s.choices[s.selected];
        NSString *label=nil;
        if(choice.kind==Kind::Missing) label=@"補碼";
        else if(choice.kind==Kind::Corrected) label=@"近鍵";
        else if(choice.kind==Kind::Extension) label=@"延伸";
        else if(choice.kind==Kind::Personal) label=@"個人詞組";
        else if(choice.kind==Kind::Variant) label=@"易混字根　正碼";
        if(label) _header=[_header stringByAppendingFormat:@"　 ·　%@  %@",label,SQText(choice.code)];
    }
    for(size_t i=0;i<9;++i) {
        size_t idx=s.page()*9+i;
        SQCell *b=_cells[i];
        b.hidden=idx>=s.choices.size();
        if(b.hidden) continue;
        const Choice &c=s.choices[idx];
        b.caption=SQText(c.text);
        b.classic=_classic;
        b.highlightedChoice=idx==s.selected;
        b.corrected=c.kind==Kind::Corrected || c.kind==Kind::Missing || c.kind==Kind::Variant;
        b.extended=c.kind==Kind::Extension;
        b.exactPhrase=c.kind==Kind::Match && c.chars>1;
        NSString *hint=SQText(c.code);
        if(c.kind==Kind::Corrected) hint=[@"近鍵建議 · " stringByAppendingString:hint];
        if(c.kind==Kind::Missing) hint=[@"漏碼建議 · " stringByAppendingString:hint];
        if(c.kind==Kind::Extension) hint=[@"延伸字詞 · " stringByAppendingString:hint];
        if(c.kind==Kind::Personal) hint=[@"個人詞組 · " stringByAppendingString:hint];
        if(c.kind==Kind::Variant) hint=[@"易混字根 · 正碼 " stringByAppendingString:hint];
        if(c.kind==Kind::Association) hint=[NSString stringWithFormat:@"聯想 · 接成「%@%@」",SQText(s.associationContext()),b.caption];
        if(c.kind==Kind::Literal) hint=@"保留原文";
        if(c.kind==Kind::Punctuation) hint=i==0?@"全形":(i==1?@"半形":@"其他標點");
        if(c.kind==Kind::Combined) hint=@"整段輸入";
        b.toolTip=[NSString stringWithFormat:@"%@　%@",b.caption,hint];
        [b setAccessibilityLabel:[NSString stringWithFormat:@"%zu %@，%@",i+1,b.caption,hint]];
        [b setNeedsDisplay:YES];
        NSFont *font=_classic?[NSFont systemFontOfSize:21 weight:NSFontWeightMedium]:[NSFont systemFontOfSize:18];
        CGFloat measured=ceil([b.caption sizeWithAttributes:SQAttributes(font)].width);
        _sizes[i]=_classic?MIN(260,MAX(56,measured+33)):MIN(265,MAX(46,measured+29));
        ++_count;
    }
    _prev.hidden=_next.hidden=s.pages()<2;
    [self setAccessibilityLabel:_header];
    [self setNeedsLayout:YES]; [self setNeedsDisplay:YES];
}
- (void)layout {
    [super layout];
    CGFloat width=NSWidth(self.bounds);
    _prev.frame=NSMakeRect(width-52,5,22,21); _next.frame=NSMakeRect(width-28,5,22,21);
    if(!_classic) {
        _prev.frame=NSMakeRect(width-53,3,22,19);
        _next.frame=NSMakeRect(width-30,3,22,19);
    }
    const CGFloat available=MAX(1,width-14);
    // Empty positions still reserve one slot. Share unused width among short
    // candidates after the longer phrases have taken their natural widths.
    CGFloat total=0; for(int i=0;i<_count;i++) total+=_sizes[i];
    CGFloat low=0, high=available/9;
    for(int pass=0;pass<14;++pass) {
        CGFloat unit=(low+high)/2, required=unit*(9-_count);
        for(int i=0;i<_count;i++) required+=MAX(unit,_sizes[i]);
        if(required>available) high=unit; else low=unit;
    }
    CGFloat x=7;
    for(int i=0;i<_count;i++) {
        CGFloat w=MAX(low,_sizes[i]);
        if(total>available) {
            CGFloat minimum=MIN(_classic?50.0:42.0,available/MAX(1,_count));
            w=minimum+(_sizes[i]-minimum)*(available-minimum*_count)/MAX(1,total-minimum*_count);
        }
        _cells[i].frame=NSMakeRect(round(x),32,round(x+w)-round(x),NSHeight(self.bounds)-39);
        if(!_classic) _cells[i].frame=NSMakeRect(round(x),24,round(x+w)-round(x),NSHeight(self.bounds)-29);
        x+=w;
    }
}
- (void)drawRect:(NSRect)dirty {
    NSRect b=self.bounds;
    if(!_classic) {
        NSBezierPath *outline=[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b,.5,.5) xRadius:10 yRadius:10];
        [[NSColor.windowBackgroundColor colorWithAlphaComponent:.78] setFill]; [outline fill];
        [NSColor.separatorColor setStroke]; [outline setLineWidth:.5]; [outline stroke];
        textLine(_header,NSMakeRect(13,2,b.size.width-181,21),[NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium],NSColor.secondaryLabelColor);
        CGFloat padding=_prev.hidden?13:59;
        textLine(_pages,NSMakeRect(b.size.width-padding-112,2,112,21),[NSFont monospacedDigitSystemFontOfSize:11.2 weight:NSFontWeightRegular],NSColor.secondaryLabelColor,NSTextAlignmentRight);
        if(!_count) textLine(_emptyHelp,NSMakeRect(13,23,b.size.width-26,b.size.height-27),[NSFont systemFontOfSize:14],NSColor.secondaryLabelColor);
        return;
    }
    strip(b,0xd5d5d5); bevel(b,true);
    textLine(_header,NSMakeRect(10,3,b.size.width-188,24),[NSFont systemFontOfSize:14 weight:NSFontWeightMedium],SQColor(0x22272d));
    textLine(_pages,NSMakeRect(b.size.width-182,3,122,24),[NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium],SQColor(0x414752),NSTextAlignmentRight);
    NSRect r=NSMakeRect(4,29,b.size.width-8,b.size.height-33);
    strip(r,0xffffff); bevel(r,false);
    if(!_count) textLine(_emptyHelp,NSInsetRect(r,9,3),[NSFont systemFontOfSize:15],SQColor(0x636975));
}
@end
