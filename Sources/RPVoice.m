#import "RPVoice.h"
#import <objc/runtime.h>
static id RVValue(id object, NSString *key) {
    if (!object) return nil;
    if ([object isKindOfClass:NSDictionary.class]) return [object objectForKey:key];
    NSString *capitalized=[key stringByReplacingCharactersInRange:NSMakeRange(0,1) withString:[[key substringToIndex:1] uppercaseString]];
    if (![object respondsToSelector:NSSelectorFromString(key)] && ![object respondsToSelector:NSSelectorFromString([@"get" stringByAppendingString:capitalized])] &&
        !class_getInstanceVariable([object class],key.UTF8String) && !class_getInstanceVariable([object class],[@"_" stringByAppendingString:key].UTF8String)) return nil;
    @try { return [object valueForKey:key]; } @catch (__unused NSException *exception) { return nil; }
}
NSString *RPVoiceText(id value) {
    if ([value isKindOfClass:NSAttributedString.class]) value=[value string];
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *text=[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *status=[text stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@".。… "]];
    if (!text.length || [@[@"转文字",@"转文字中",@"正在转换",@"正在转文字",@"转换中",@"转换失败",@"转文字失败",@"语音转文字失败",@"未识别到文字"] containsObject:status]) return nil;
    return [text hasPrefix:@"[语音转文字] "] ? text : [@"[语音转文字] " stringByAppendingString:text];
}
NSString *RPVoiceModelTranscript(id source) {
    id translation=RVValue(source,@"voiceTranslateInfo");
    id status=RVValue(translation,@"status");
    if ([status respondsToSelector:@selector(integerValue)] && [status integerValue]==2) {
        NSString *text=RPVoiceText(RVValue(translation,@"translatedText")) ?: RPVoiceText(RVValue(translation,@"displayText"));
        if (text) return text;
    }
    for (NSString *field in @[@"m_nsVoiceTransText",@"m_nsVoiceTranslateText",@"m_nsVoiceToText",@"m_nsTransText",@"m_nsVoiceText",@"m_nsVoiceTransResult",@"voiceTransText",@"voiceToText",@"transcriptText"]) {
        NSString *text=RPVoiceText(RVValue(source,field));
        if (text) return text;
    }
    for (NSString *field in @[@"m_oVoiceTransInfo",@"m_voiceTransInfo",@"voiceTransInfo",@"voiceToTextInfo"]) {
        id info=RVValue(source,field);
        for (NSString *key in @[@"m_nsTransText",@"m_nsContent",@"text",@"transcript"]) {
            NSString *text=RPVoiceText(RVValue(info,key));
            if (text) return text;
        }
    }
    return nil;
}
NSInvocation *RPVoiceTranscriptionInvocation(id node) {
    SEL selector=NSSelectorFromString(@"onVoiceTrans:");
    @try {
        if (![node respondsToSelector:selector]) return nil;
        NSMethodSignature *signature=[node methodSignatureForSelector:selector];
        if (signature.numberOfArguments!=3 || strcmp(signature.methodReturnType,@encode(void))!=0) return nil;
        const char *type=[signature getArgumentTypeAtIndex:2];
        if (type[0]!='@' || type[1]=='?') return nil;
        NSInvocation *invocation=[NSInvocation invocationWithMethodSignature:signature];
        invocation.target=node; invocation.selector=selector;
        __unsafe_unretained id argument=nil;
        [invocation setArgument:&argument atIndex:2];
        return invocation;
    } @catch (__unused NSException *exception) { return nil; }
}
id RPVoiceBoundWrap(id source) {
    if (!source) return nil;
    NSMutableArray *queue=[NSMutableArray arrayWithObject:@{@"object":source,@"depth":@0}];
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    id bound=nil;
    while (queue.count && seen.count<40) {
        NSDictionary *entry=queue.lastObject; [queue removeLastObject];
        id object=entry[@"object"]; NSUInteger depth=[entry[@"depth"] unsignedIntegerValue];
        if ([seen containsObject:object]) continue;
        [seen addObject:object];
        id type=RVValue(object,@"m_uiMessageType");
        if ([type respondsToSelector:@selector(integerValue)] && [type integerValue]>0) {
            if ([type integerValue]!=34) return nil;
            if (bound && bound!=object) {
                NSString *identity=RPVoiceIdentity(bound);
                if (!identity || ![identity isEqual:RPVoiceIdentity(object)]) return nil;
            }
            bound=object; continue;
        }
        if (depth>=3) continue;
        for (NSString *key in @[@"currentMessageWrap",@"messageWrap",@"m_messageWrap",@"m_msgWrap",@"m_oMsgWrap",@"m_msg",@"m_message",@"m_viewModel",@"viewModel",@"m_messageNodeData",@"m_nodeData"]) {
            id child=RVValue(object,key);
            if (child && child!=object && ![child isKindOfClass:NSArray.class] && ![child isKindOfClass:NSDictionary.class] && ![child isKindOfClass:NSString.class] && ![child isKindOfClass:NSNumber.class])
                [queue addObject:@{@"object":child,@"depth":@(depth+1)}];
        }
    }
    return queue.count ? nil : bound;
}
NSString *RPVoiceIdentity(id wrap) {
    id from=RVValue(wrap,@"m_nsFromUsr"), to=RVValue(wrap,@"m_nsToUsr");
    if (![from isKindOfClass:NSString.class] || ![from length] || ![to isKindOfClass:NSString.class] || ![to length]) return nil;
    for (NSString *field in @[@"m_n64MesSvrID",@"m_uiMesLocalID"]) {
        id identifier=RVValue(wrap,field);
        if ([identifier respondsToSelector:@selector(unsignedLongLongValue)] && [identifier unsignedLongLongValue])
            return [NSString stringWithFormat:@"%lu:%@%lu:%@|%@:%llu",(unsigned long)[from length],from,(unsigned long)[to length],to,field,[identifier unsignedLongLongValue]];
    }
    return nil;
}
