#import "../Mac/Common.h"
#import "../Mac/Install.h"
int main(int argc,const char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        [NSApp finishLaunching];
        if(argc==3 && !strcmp(argv[1],"install")) {
            NSString *error=SQInstall([NSString stringWithUTF8String:argv[2]]);
            if(error) fprintf(stderr,"install: %s\n",error.UTF8String);
            SQReport(); return error?1:0;
        }
        if(argc==3 && !strcmp(argv[1],"restore")) {
            if(!SQSelect([NSString stringWithUTF8String:argv[2]])) return 2;
        }
        SQReport();
    }
    return 0;
}
