#import "AQDeviceIcon.h"

CGImageRef AQCreateDeviceIcon(void) {
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    if (!colorSpace) return NULL;
    CGContextRef context = CGBitmapContextCreate(NULL, 180, 180, 8, 0, colorSpace, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(colorSpace);
    if (!context) return NULL;
    CGContextScaleCTM(context, 3, 3);
    CGContextClearRect(context, CGRectMake(0, 0, 60, 60));
    CGContextSetRGBFillColor(context, 1, 1, 1, 1);
    CGContextFillEllipseInRect(context, CGRectMake(0, 0, 60, 60));
    CGImageRef icon = NULL;
    CGPathRef phone = CGPathCreateWithRoundedRect(CGRectMake(20, 12, 20, 36), 3, 3, NULL);
    if (phone) {
        CGContextSetRGBFillColor(context, 0.25, 0.25, 0.27, 1);
        CGContextAddPath(context, phone);
        CGContextFillPath(context);
        CGPathRelease(phone);
        CGContextSetRGBFillColor(context, 0.20, 0.60, 0.86, 1);
        CGContextFillRect(context, CGRectMake(22, 18, 16, 25));
        CGContextSetRGBFillColor(context, 1, 1, 1, 1);
        CGContextFillEllipseInRect(context, CGRectMake(29, 14, 2, 2));
        icon = CGBitmapContextCreateImage(context);
    }
    CGContextRelease(context);
    return icon;
}
