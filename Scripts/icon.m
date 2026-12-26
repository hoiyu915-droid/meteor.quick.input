#import <Cocoa/Cocoa.h>
static NSBitmapImageRep *render(int n,BOOL menu) {
    NSBitmapImageRep *img=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nil pixelsWide:n pixelsHigh:n bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:img];
    NSAffineTransform *t=[NSAffineTransform transform]; [t scaleBy:n/128.0]; [t concat];
    if(!menu) {
        NSBezierPath *box=[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(8,8,112,112) xRadius:26 yRadius:26];
        NSGradient *grad=[[NSGradient alloc] initWithStartingColor:[NSColor colorWithSRGBRed:0.08 green:0.15 blue:0.36 alpha:1] endingColor:[NSColor colorWithSRGBRed:0.13 green:0.38 blue:0.62 alpha:1]];
        [grad drawInBezierPath:box angle:75];
        [[NSColor colorWithSRGBRed:0.4 green:0.96 blue:0.87 alpha:1] set];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(32,23,45,6) xRadius:3 yRadius:3] fill];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(82,23,13,6) xRadius:3 yRadius:3] fill];
    }
    NSDictionary *a=@{NSFontAttributeName:[NSFont systemFontOfSize:menu?113:74 weight:NSFontWeightBold],NSForegroundColorAttributeName:menu?NSColor.blackColor:NSColor.whiteColor};
    NSSize z=[@"速" sizeWithAttributes:a]; [@"速" drawAtPoint:NSMakePoint((128-z.width)/2,(128-z.height)/2+(menu?0:7)) withAttributes:a];
    [NSGraphicsContext restoreGraphicsState]; return img;
}
int main() {
    @autoreleasepool {
        [[NSFileManager defaultManager] createDirectoryAtPath:@"Build/Flow.iconset" withIntermediateDirectories:YES attributes:nil error:nil];
        for(int n=16;n<=512;n*=2) {
            if(n==64) continue;
            for(int s=1;s<=2;s++) {
                NSString *f=[NSString stringWithFormat:@"Build/Flow.iconset/icon_%dx%d%@.png",n,n,s==2?@"@2x":@""];
                [[render(n*s,NO) representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:f atomically:YES];
            }
        }
        NSBitmapImageRep *a=render(16,YES),*b=render(32,YES);
        a.size=NSMakeSize(16,16);b.size=NSMakeSize(16,16);
        [[NSBitmapImageRep TIFFRepresentationOfImageRepsInArray:@[a,b]] writeToFile:@"Build/QuickTemplate.tiff" atomically:YES];
    }
    return 0;
}
