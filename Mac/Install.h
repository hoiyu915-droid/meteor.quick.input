#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
NSString *SQCurrentID(void);
NSString *SQDestination(void);
id SQSource(NSString *sourceID);
BOOL SQReady(void);
BOOL SQSelect(NSString *sourceID);
NSString *SQInstall(NSString *bundlePath);
void SQReport(void);
void SQPump(NSTimeInterval seconds);
