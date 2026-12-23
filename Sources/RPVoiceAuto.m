#import "RPVoice.h"
#import <UIKit/UIKit.h>
static id RAVValue(id object, NSString *key) {
    @try { return [object valueForKey:key]; } @catch (__unused NSException *exception) { return nil; }
}
static BOOL RAVVisibleNode(id source, UIView *root) {
    if (![source isKindOfClass:UIView.class] || !root.window || ![source isDescendantOfView:root]) return NO;
    UIView *view=source;
    UIWindow *window=root.window;
    CGRect visible=[view convertRect:view.bounds toView:window];
    for (UIView *ancestor=view; ancestor; ancestor=ancestor.superview) {
        if (ancestor.hidden || ancestor.alpha<0.01) return NO;
        if (ancestor.clipsToBounds || ancestor==root || ancestor==window)
            visible=CGRectIntersection(visible,[ancestor convertRect:ancestor.bounds toView:window]);
        if (CGRectIsEmpty(visible)) return NO;
    }
    return YES;
}
NSString *RPVoiceRequestTranscription(id source, id wrap, UIView *root) {
    if (!NSThread.isMainThread || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || !RAVVisibleNode(source,root)) return nil;
    SEL selector=NSSelectorFromString(@"onVoiceTrans:");
    if (![source respondsToSelector:selector]) return nil;
    NSString *identity=RPVoiceIdentity(wrap);
    id currentWrap=RPVoiceBoundWrap(source);
    if (!identity || ![identity isEqual:RPVoiceIdentity(currentWrap)]) return @"消息绑定失效";
    id model=RAVValue(source,@"viewModel") ?: RAVValue(source,@"m_viewModel");
    if (RPVoiceModelTranscript(model) || RPVoiceModelTranscript(currentWrap)) return nil;
    id hasResult=RAVValue(model,@"hasLocalTranslateResult");
    if (![hasResult isKindOfClass:NSNumber.class]) return @"无法确认微信缓存状态，未触发";
    if ([hasResult boolValue]) return @"微信报告已有缓存，未重复转写";
    NSInvocation *invocation=RPVoiceTranscriptionInvocation(source);
    if (!invocation) return @"微信入口签名不兼容，未触发";
    static NSMutableSet<NSString *> *attempted;
    static NSTimeInterval nextAttempt;
    if (!attempted) attempted=[NSMutableSet set];
    if ([attempted containsObject:identity]) return @"本次运行已尝试，不自动重试";
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    if (now<nextAttempt) return @"等待上一条转写";
    if (attempted.count>=400) return @"已达本次运行的转写上限";
    [attempted addObject:identity];
    nextAttempt=now+5;
    @try {
        [invocation invoke];
        return @"已交给微信转写，结果待确认";
    } @catch (__unused NSException *exception) {
        return @"微信入口调用异常，请手动转写";
    }
}
