#import "Common.h"

@interface SQPersonalBackground : NSView
@end
@implementation SQPersonalBackground
- (void)drawRect:(NSRect)dirty {
    [NSColor.windowBackgroundColor setFill]; NSRectFill(dirty);
}
@end

// One window per input-method process. The two lists use different stores,
// even when the same Chinese word occurs in both of them.
@interface SQPersonalController : NSObject <NSTableViewDataSource,NSTableViewDelegate,NSSearchFieldDelegate>
@property(nonatomic,strong) SQModel *model;
@property(nonatomic,strong) NSPanel *panel;
@property(nonatomic,strong) NSSegmentedControl *tabs;
@property(nonatomic,strong) NSSearchField *search;
@property(nonatomic,strong) NSTableView *table;
@property(nonatomic,strong) NSTextField *summary,*hint,*empty;
@property(nonatomic,strong) NSButton *remove,*clear;
@property(nonatomic,strong) NSArray<NSDictionary *> *rows;
- (void)reload;
@end

@implementation SQPersonalController
- (NSTextField *)label:(NSString *)title frame:(NSRect)frame size:(CGFloat)size {
    NSTextField *label=[NSTextField labelWithString:title];
    label.frame=frame; label.font=[NSFont systemFontOfSize:size];
    label.textColor=NSColor.secondaryLabelColor;
    [self.panel.contentView addSubview:label]; return label;
}
- (instancetype)init {
    if((self=[super init])) {
        _panel=[[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,580,435)
            styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable
            backing:NSBackingStoreBuffered defer:NO];
        _panel.title=@"速成連打　·　管理個人詞組與排序";
        _panel.releasedWhenClosed=NO; _panel.hidesOnDeactivate=NO;
        _panel.becomesKeyOnlyIfNeeded=NO;
        _panel.collectionBehavior=NSWindowCollectionBehaviorMoveToActiveSpace|NSWindowCollectionBehaviorFullScreenAuxiliary;
        NSView *root=[[SQPersonalBackground alloc] initWithFrame:_panel.contentView.bounds];
        _panel.contentView=root;
        _tabs=[NSSegmentedControl segmentedControlWithLabels:@[@"個人詞組",@"常用字詞排序"]
              trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(changeList:)];
        _tabs.frame=NSMakeRect(17,387,272,30); _tabs.selectedSegment=0;
        for(int i=0;i<2;i++) [_tabs setWidth:123 forSegment:i];
        [root addSubview:_tabs];
        _search=[[NSSearchField alloc] initWithFrame:NSMakeRect(327,390,232,25)];
        _search.placeholderString=@"搜尋字詞或速成碼"; _search.delegate=self;
        [_search setAccessibilityLabel:@"搜尋字詞或速成碼"];
        [root addSubview:_search];
        _hint=[self label:@"" frame:NSMakeRect(21,354,540,24) size:13];
        NSScrollView *scroll=[[NSScrollView alloc] initWithFrame:NSMakeRect(20,83,540,265)];
        scroll.borderType=NSBezelBorder; scroll.hasVerticalScroller=YES; scroll.autohidesScrollers=YES;
        _table=[[NSTableView alloc] initWithFrame:scroll.contentView.bounds];
        _table.allowsMultipleSelection=YES; _table.allowsColumnReordering=NO;
        _table.allowsColumnResizing=NO; _table.usesAlternatingRowBackgroundColors=YES;
        _table.rowHeight=31; _table.intercellSpacing=NSMakeSize(4,2);
        _table.columnAutoresizingStyle=NSTableViewLastColumnOnlyAutoresizingStyle;
        [_table setAccessibilityLabel:@"本機選字紀錄"];
        NSArray *identifiers=@[@"word",@"code",@"uses"];
        NSArray *headings=@[@"字詞",@"速成碼",@"已選次數"];
        const CGFloat widths[]={198,196,104};
        for(int i=0;i<3;++i) {
            NSTableColumn *col=[[NSTableColumn alloc] initWithIdentifier:identifiers[i]];
            col.title=headings[i]; col.width=widths[i]; col.editable=NO;
            [_table addTableColumn:col];
        }
        _table.delegate=self; _table.dataSource=self;
        scroll.documentView=_table; [root addSubview:scroll];
        _empty=[self label:@"" frame:NSMakeRect(30,203,520,28) size:14];
        _empty.alignment=NSTextAlignmentCenter;
        _summary=[self label:@"" frame:NSMakeRect(21,50,540,23) size:12];
        _clear=[NSButton buttonWithTitle:@"清除此分類…" target:self action:@selector(clearList:)];
        _clear.frame=NSMakeRect(13,11,151,33); [root addSubview:_clear];
        _remove=[NSButton buttonWithTitle:@"刪除所選…" target:self action:@selector(removeRows:)];
        _remove.frame=NSMakeRect(344,11,132,33); [root addSubview:_remove];
        NSButton *done=[NSButton buttonWithTitle:@"完成" target:self action:@selector(done:)];
        done.frame=NSMakeRect(474,11,93,33); done.keyEquivalent=@"\r";
        [root addSubview:done];
        [_panel center];
    }
    return self;
}
- (BOOL)phrases { return _tabs.selectedSegment==0; }
- (void)done:(id)sender { [_panel orderOut:nil]; }
- (void)changeList:(id)sender { _search.stringValue=@""; [self reload]; }
- (void)controlTextDidChange:(NSNotification *)note { [self reload]; }
- (void)tableViewSelectionDidChange:(NSNotification *)notification {
    _remove.enabled=_table.numberOfSelectedRows>0;
}
- (void)reload {
    if(!_model) return;
    BOOL words=[self phrases];
    NSString *filter=[_search.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    NSMutableArray *list=[NSMutableArray array];
    auto append=[&](const std::string &key,unsigned count) {
        NSString *identifier=SQText(key);
        NSArray<NSString *> *components=[identifier componentsSeparatedByString:@"|"];
        if(components.count!=2) return;
        if(filter.length && ![components[0] containsString:filter] && ![components[1] containsString:filter]) return;
        [list addObject:@{@"id":identifier,@"word":components[1],@"code":components[0],@"uses":@(count)}];
    };
    if(words) { for(const auto &item:_model->state->phrases) append(item.first,item.second.uses); }
    else { for(const auto &item:_model->state->counts) append(item.first,item.second); }
    NSArray *sorting=@[[NSSortDescriptor sortDescriptorWithKey:@"uses" ascending:NO],
                       [NSSortDescriptor sortDescriptorWithKey:@"id" ascending:YES]];
    _rows=[list sortedArrayUsingDescriptors:sorting];
    [_table deselectAll:nil]; [_table reloadData]; _remove.enabled=NO;
    _hint.stringValue=words?@"選過兩次的組合會排到前面。刪除個人詞組會保留單字排序。":
                            @"刪除選字次數可恢復內建排序。這裡的操作會保留個人詞組。";
    _empty.hidden=_rows.count>0;
    _empty.stringValue=filter.length?@"找不到符合的項目":(words?@"目前沒有學過的詞組":@"目前沒有個人排序紀錄");
    _summary.stringValue=[NSString stringWithFormat:@"%lu 項　·　可按住 ⌘ 選取多個項目",(unsigned long)_rows.count];
    _clear.title=words?@"清除所有個人詞組…":@"清除所有排序紀錄…";
    _clear.enabled=_rows.count>0 && !filter.length;
}
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView { return _rows.count; }
- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)index {
    NSString *identifier=column.identifier;
    NSTableCellView *cell=[tableView makeViewWithIdentifier:identifier owner:self];
    if(!cell) {
        cell=[[NSTableCellView alloc] initWithFrame:NSMakeRect(0,0,column.width,31)];
        cell.identifier=identifier;
        NSTextField *field=[NSTextField labelWithString:@""];
        field.frame=NSMakeRect(5,4,column.width-10,23);
        field.autoresizingMask=NSViewWidthSizable;
        field.lineBreakMode=NSLineBreakByTruncatingTail;
        field.font=[identifier isEqual:@"word"]?[NSFont systemFontOfSize:16]:
                   [NSFont monospacedSystemFontOfSize:13 weight:NSFontWeightRegular];
        [cell addSubview:field]; cell.textField=field;
    }
    NSString *value=[_rows[index][identifier] description];
    cell.textField.stringValue=value; cell.toolTip=value;
    return cell;
}
- (void)confirmRemoval:(NSArray<NSDictionary *> *)rows {
    if(!rows.count) return;
    BOOL words=[self phrases];
    NSArray *keys=[rows valueForKey:@"id"];
    NSString *category=words?@"個人詞組":@"排序紀錄";
    NSAlert *a=[NSAlert new];
    a.messageText=rows.count==1 ?
      [NSString stringWithFormat:@"刪除「%@」的%@？",rows.firstObject[@"word"],category]:
      [NSString stringWithFormat:@"刪除 %lu 項%@？",(unsigned long)rows.count,category];
    a.informativeText=words?@"只移除選定的個人詞組。其他詞組、常用字排序和內建詞庫都會保留。":
                           @"只重設選定字詞的選取次數。其他排序、個人詞組和內建詞庫都會保留。";
    [a addButtonWithTitle:@"取消"]; [[a addButtonWithTitle:@"刪除"] setHasDestructiveAction:YES];
    [a beginSheetModalForWindow:_panel completionHandler:^(NSModalResponse response) {
        if(response==NSAlertSecondButtonReturn) {
            [self.model removeKeys:keys phrases:words];
            [self reload];
        }
    }];
}
- (void)removeRows:(id)sender {
    if(_table.numberOfSelectedRows) [self confirmRemoval:[_rows objectsAtIndexes:_table.selectedRowIndexes]];
}
- (void)clearList:(id)sender { if(_clear.enabled) [self confirmRemoval:_rows]; }
@end

void SQManageVocabulary(SQModel *model) {
    static SQPersonalController *window=nil;
    if(!window) window=[SQPersonalController new];
    window.model=model;
    window.tabs.selectedSegment=0; window.search.stringValue=@"";
    [window reload];
    [NSApp activateIgnoringOtherApps:YES];
    [window.panel makeKeyAndOrderFront:nil];
    [window.panel makeFirstResponder:window.search];
}

// Test render exercises the manager with an isolated in-memory model.
NSView *SQVocabularyPreview(SQModel *model, BOOL phrases) {
    static SQPersonalController *preview=nil;
    if(!preview) preview=[SQPersonalController new];
    preview.model=model;
    preview.tabs.selectedSegment=phrases?0:1;
    [preview reload];
    if(preview.rows.count) [preview.table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
    return preview.panel.contentView;
}
