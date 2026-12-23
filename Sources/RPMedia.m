#import "RPMedia.h"
#import "RPFeatures.h"
#import "RPVoice.h"
#import <UIKit/UIKit.h>
#import <Vision/Vision.h>
#import <ImageIO/ImageIO.h>
static id RMValue(id object, NSString *key) { @try { return [object valueForKey:key]; } @catch (__unused NSException *e) { return nil; } }
static NSUInteger RMEpoch=0;
static NSCache *RMCache(void) { static NSCache *c; static dispatch_once_t once; dispatch_once(&once, ^{ c=[NSCache new]; c.countLimit=80; }); return c; }
static NSMutableSet *RMPending(void) { static NSMutableSet *s; static dispatch_once_t once; dispatch_once(&once, ^{ s=[NSMutableSet set]; }); return s; }
void RPMediaReset(void) { RMEpoch++; [RMCache() removeAllObjects]; [RMPending() removeAllObjects]; }
NSString *RPVoiceTranscript(id source) {
    if (!source) return nil;
    NSString *modelText=RPVoiceModelTranscript(source);
    if (modelText) return modelText;
    if (![source isKindOfClass:UIView.class]) return nil;
    if ([source isKindOfClass:UITableView.class] || [source isKindOfClass:UICollectionView.class]) return nil;
    id boundWrap=RPVoiceBoundWrap(source);
    NSString *boundIdentity=RPVoiceIdentity(boundWrap);
    for (NSString *field in @[@"m_voiceTransLabel",@"m_voiceTransTextView",@"m_voiceToTextView",@"m_transTextLabel",@"m_translateTextView",@"voiceTransLabel",@"voiceToTextView",@"transcriptLabel"]) {
        id view=RMValue(source,field);
        if (![view isKindOfClass:UIView.class] || ![view isDescendantOfView:source]) continue;
        BOOL shown=YES;
        for (UIView *parent=view; parent && parent!=source; parent=parent.superview) {
            if (parent.hidden || parent.alpha<0.01) { shown=NO; break; }
        }
        if (!shown) continue;
        NSString *text=RPVoiceText(RMValue(view,@"attributedText")) ?: RPVoiceText(RMValue(view,@"text"));
        if (text) return text;
    }
    NSMutableArray *queue=[NSMutableArray arrayWithObject:@{@"view":source,@"depth":@0,@"transcript":@NO}];
    NSMutableSet *texts=[NSMutableSet set];
    NSUInteger visited=0;
    while (queue.count && visited++<100) {
        NSDictionary *entry=queue.lastObject; [queue removeLastObject];
        UIView *view=entry[@"view"]; NSUInteger depth=[entry[@"depth"] unsignedIntegerValue];
        if (view.hidden || view.alpha<0.01 || [view isKindOfClass:UIControl.class]) continue;
        if ([view isKindOfClass:UITableView.class] || [view isKindOfClass:UICollectionView.class]) continue;
        if (view!=source) {
            id childWrap=RPVoiceBoundWrap(view);
            if (childWrap && childWrap!=boundWrap && (!boundIdentity || ![boundIdentity isEqual:RPVoiceIdentity(childWrap)])) continue;
        }
        NSString *name=NSStringFromClass(view.class).lowercaseString;
        BOOL transcript=[entry[@"transcript"] boolValue] || [name containsString:@"voicetrans"] || [name containsString:@"voicetotext"];
        if (transcript && ([view isKindOfClass:UILabel.class] || [view isKindOfClass:UITextView.class])) {
            NSString *text=RPVoiceText(RMValue(view,@"attributedText")) ?: RPVoiceText(RMValue(view,@"text"));
            if (text) [texts addObject:text];
        }
        if (depth<4) for (UIView *child in view.subviews)
            [queue addObject:@{@"view":child,@"depth":@(depth+1),@"transcript":@(transcript)}];
    }
    return !queue.count && texts.count==1 ? texts.anyObject : nil;
}
NSString *RPMediaText(id wrap, NSInteger type) {
    if (type == 34) {
        return RPVoiceTranscript(wrap) ?: @"[语音：请先在微信内转文字，再刷新读取；未取得转写时不会猜测音频内容]";
    }
    NSString *path=nil;
    for (NSString *field in @[@"m_nsImgPath",@"m_nsThumbImgPath",@"m_nsImagePath",@"m_nsThumbPath",@"m_nsFilePath"]) {
        id value=RMValue(wrap,field);
        if ([value isKindOfClass:NSString.class]) value=[value stringByResolvingSymlinksInPath];
        if ([value isKindOfClass:NSString.class] && [value isAbsolutePath] && [value hasPrefix:[NSHomeDirectory() stringByAppendingString:@"/"]]) {
            NSDictionary *attrs=[NSFileManager.defaultManager attributesOfItemAtPath:value error:nil];
            if ([attrs[NSFileSize] unsignedLongLongValue] > 0 && [attrs[NSFileSize] unsignedLongLongValue] < 20*1024*1024) { path=value; break; }
        }
    }
    NSData *imageData=nil;
    if (!path) { id data=RMValue(wrap,@"m_dtImg"); if ([data isKindOfClass:NSData.class] && [data length] < 20*1024*1024 && [data length]) imageData=[data copy]; }
    if (!path && !imageData) return @"[图片：未取得本地图片，未理解图像内容]";
    NSDictionary *attrs=[NSFileManager.defaultManager attributesOfItemAtPath:path ?: @"" error:nil];
    NSString *key=path ? [NSString stringWithFormat:@"%@|%@|%@",path,attrs[NSFileModificationDate],attrs[NSFileSize]] : [NSString stringWithFormat:@"data|%lu|%lu",(unsigned long)imageData.hash,(unsigned long)imageData.length];
    NSString *cached=[RMCache() objectForKey:key]; if (cached) return cached;
    if (![RMPending() containsObject:key] && RMPending().count < 3) {
        [RMPending() addObject:key]; NSUInteger epoch=RMEpoch;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
            @autoreleasepool {
                CGImageSourceRef source=imageData ? CGImageSourceCreateWithData((__bridge CFDataRef)imageData,NULL) : CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path],NULL);
                CGImageRef image=source ? CGImageSourceCreateThumbnailAtIndex(source,0,(__bridge CFDictionaryRef)@{(__bridge id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(__bridge id)kCGImageSourceCreateThumbnailWithTransform:@YES,(__bridge id)kCGImageSourceThumbnailMaxPixelSize:@1600}) : NULL;
                NSMutableArray *lines=[NSMutableArray array];
                if (image) {
                    VNRecognizeTextRequest *request=[VNRecognizeTextRequest new]; request.recognitionLevel=VNRequestTextRecognitionLevelAccurate;
                    request.recognitionLanguages=@[@"zh-Hans",@"en-US"]; request.usesLanguageCorrection=YES;
                    VNImageRequestHandler *handler=[[VNImageRequestHandler alloc] initWithCGImage:image options:@{}];
                    if ([handler performRequests:@[request] error:nil]) {
                        NSUInteger length=0;
                        for (VNRecognizedTextObservation *o in request.results) {
                            NSString *text=[[o topCandidates:1].firstObject.string stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                            if (!text.length) continue;
                            [lines addObject:text]; length+=text.length;
                            if (length>2500) break;
                        }
                    }
                    CGImageRelease(image);
                }
                if (source) CFRelease(source);
                NSString *text=lines.count ? [RPOCRTextPrefix stringByAppendingString:[lines componentsJoinedByString:@" "]] : @"[图片：未识别出文字，未理解图像内容]";
                dispatch_async(dispatch_get_main_queue(), ^{ if(epoch==RMEpoch) { [RMCache() setObject:text forKey:key]; [RMPending() removeObject:key]; } });
            }
        });
    }
    return @"[图片：正在进行本地文字识别]";
}
