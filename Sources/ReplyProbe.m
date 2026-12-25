#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <os/log.h>
#import <Security/Security.h>
#import <mach-o/dyld.h>
#import "RPJevClient.h"
#import "RPFeatures.h"
#import "RPMedia.h"
#import "RPVoice.h"
#import "RPReplyBar.h"
#import "RPBuiltinConfig.h"

static NSString *const RPVersion = @"0.8.31";
static NSString *const RPAntDigitalBase = @"https://maas-api.antdigital.com/v1";
static NSString *const RPDefaultJevURL = @"https://jevmodel.org/v1/systemone";
static NSString *const RPDefaultJevModel = @"jev-latest";
static NSString *const RPBuiltinProviderPreference = @"rp.builtinProvider";
static NSString *RPBuiltinProvider(void) {
    NSString *provider=[NSUserDefaults.standardUserDefaults stringForKey:RPBuiltinProviderPreference];
    return [provider isEqualToString:@"qiniu"] ? @"qiniu" : @"antdigital";
}
static NSDictionary *RPBuiltinProviderConfig(NSString *provider) {
    if ([provider isEqualToString:@"antdigital"]) return @{@"genBase":RPAntDigitalBase,@"genModel":@"qwen3.6-plus",
             @"genKey":RPBuiltinAntDigitalKey(),@"actorKey":@"",@"responses":@NO};
    return @{@"genBase":@"https://api.qnaigc.com/v1/chat/completions",@"genModel":@"qwen/qwen3.7-flash",
             @"genKey":RPBuiltinQiniuKey(),@"actorKey":@"",@"responses":@NO};
}
static NSDictionary *RPBuiltinConfig(void) { return RPBuiltinProviderConfig(RPBuiltinProvider()); }
static NSString *RPBuiltinProviderName(NSString *provider) { return [provider isEqualToString:@"antdigital"] ? @"蚂蚁数字科技" : @"七牛云-qwen"; }
static BOOL RPHasBuiltinService(void) { return RPBuiltinQiniuKey().length || RPBuiltinAntDigitalKey().length; }
static NSString *RPCustomGenerationBase(void) {
    NSString *base=[NSUserDefaults.standardUserDefaults stringForKey:@"rp.baseURL"];
    return base.length ? base : RPAntDigitalBase;
}
static id RPValue(id object, NSString *key) {
    @try { return [object valueForKey:key]; } @catch (__unused NSException *e) { return nil; }
}
static BOOL RPChat(UIViewController *vc) {
    for (Class c = vc.class; c; c = class_getSuperclass(c)) {
        NSString *n = NSStringFromClass(c);
        if ([n isEqualToString:@"BaseMsgContentViewController"] ||
            [n isEqualToString:@"NewChatViewController"] ||
            [n isEqualToString:@"ChatRoomViewController"]) return YES;
    }
    return NO;
}
static BOOL RPVisible(UIViewController *vc) {
    if (!vc.isViewLoaded || !vc.view.window) return NO;
    UIView *view = vc.view;
    UIWindow *window = view.window;
    for (UIView *v = view; v; v = v.superview)
        if (v.hidden || v.alpha < 0.01) return NO;
    CGRect rect = [view convertRect:view.bounds toView:window];
    CGRect intersection = CGRectIntersection(rect, window.bounds);
    return !CGRectIsNull(intersection) && intersection.size.width > 1 && intersection.size.height > 1;
}
static BOOL RPEmpty(UIViewController *vc) {
    return [NSStringFromClass(vc.class) containsString:@"SplitViewEmpty"];
}
static UIViewController *RPTop(UIViewController *vc) {
    if (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed)
        return RPTop(vc.presentedViewController);
    if ([vc isKindOfClass:UINavigationController.class])
        return RPTop(((UINavigationController *)vc).visibleViewController);
    if ([vc isKindOfClass:UITabBarController.class])
        return RPTop(((UITabBarController *)vc).selectedViewController);
    if (RPChat(vc)) return vc;
    // Split containers can retain a visible empty secondary branch on iPhone.
    for (UIViewController *child in vc.childViewControllers.reverseObjectEnumerator) {
        if (!RPVisible(child)) continue;
        UIViewController *candidate = RPTop(child);
        if (candidate && !RPEmpty(candidate)) return candidate;
    }
    return vc;
}
// Invoke only verified no-argument Objective-C object getters.
static id RPObjectGetter(id object, NSString *name) {
    if (!object) return nil;
    SEL selector = NSSelectorFromString(name);
    @try {
        if (![object respondsToSelector:selector]) return nil;
        NSMethodSignature *sig = [object methodSignatureForSelector:selector];
        if (sig.numberOfArguments != 2 || strcmp(sig.methodReturnType, @encode(id)) != 0) return nil;
        NSInvocation *call = [NSInvocation invocationWithMethodSignature:sig];
        call.target = object; call.selector = selector;
        [call invoke];
        __unsafe_unretained id result = nil;
        [call getReturnValue:&result];
        return result;
    } @catch (__unused NSException *e) { return nil; }
}
static NSString *RPString(id object, NSString *key) {
    id value = RPValue(object, key);
    return [value isKindOfClass:NSString.class] ? value : nil;
}
static NSString *RPContactID(id contact) {
    NSMutableSet *values = [NSMutableSet set];
    for (NSString *field in @[@"m_nsUsrName", @"m_nsUserName", @"m_nsChatName"]) {
        NSString *value = RPString(contact, field);
        if (value.length) [values addObject:value];
    }
    return values.count == 1 ? values.anyObject : nil;
}
static NSString *RPSession(UIViewController *vc) {
    // The chat controller's own contact getter is preferred over speculative ivars.
    NSMutableSet *contacts = [NSMutableSet set];
    for (NSString *getter in @[@"GetContact", @"getContact"]) {
        NSString *identifier = RPContactID(RPObjectGetter(vc, getter));
        if (identifier.length) [contacts addObject:identifier];
    }
    if (contacts.count) return contacts.count == 1 ? contacts.anyObject : nil;
    NSMutableSet *values = [NSMutableSet set];
    for (NSString *key in @[@"m_contact", @"m_chatRoomContact", @"m_contactWrap", @"m_chatContact", @"m_oContact"]) {
        id contact = RPValue(vc, key);
        for (NSString *field in @[@"m_nsUsrName", @"m_nsUserName", @"m_nsChatName"]) {
            id value = RPValue(contact, field);
            if ([value isKindOfClass:NSString.class] && [value length]) [values addObject:value];
        }
    }
    for (NSString *key in @[@"m_nsUsrName", @"m_nsUserName", @"m_chatName", @"m_nsChatName", @"m_sessionId"]) {
        id value = RPValue(vc, key);
        if ([value isKindOfClass:NSString.class] && [value length]) [values addObject:value];
    }
    // Conflicting values must be diagnosed, never guessed from another visible message.
    return values.count == 1 ? values.anyObject : nil;
}
static BOOL RPEditor(UIView *view, UIView *root) {
    if (![view isKindOfClass:UITextView.class]) return NO;
    UITextView *text = (UITextView *)view;
    if (!text.editable || !text.userInteractionEnabled || text.secureTextEntry) return NO;
    for (UIView *v = view; v; v = v.superview) {
        if (v.hidden || v.alpha < 0.01) return NO;
        if (v == root) return YES;
    }
    return NO;
}
static NSArray<UITextView *> *RPEditors(UIView *root) {
    NSMutableArray *result = [NSMutableArray array];
    if (!root) return result;
    NSMutableArray *queue = [NSMutableArray arrayWithObject:root];
    NSUInteger visited = 0;
    while (queue.count && visited++ < 6000) {
        UIView *view = queue.lastObject;
        [queue removeLastObject];
        if (RPEditor(view, root)) [result addObject:view];
        [queue addObjectsFromArray:view.subviews];
    }
    return result;
}

// Read only messages already held by this chat page. No database access or message hooks.
static NSDictionary *RPSnapshot(UIViewController *chat, BOOL allowAutoVoice) {
    if (!chat) return @{@"messages":@[], @"summary":@"未找到聊天页面"};
    NSString *session=RPSession(chat);
    BOOL autoVoice=session.length && [NSUserDefaults.standardUserDefaults boolForKey:[@"rp.autoVoice." stringByAppendingString:session]];
    NSMutableArray<NSDictionary *> *voiceCandidates=[NSMutableArray array];
    NSMutableArray *queue = [NSMutableArray arrayWithObject:@{@"object":chat, @"depth":@0}];
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSMutableDictionary<NSString *, NSDictionary *> *records = [NSMutableDictionary dictionary];
    NSMutableArray *wraps = [NSMutableArray array];
    NSMapTable *voiceTranscripts = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory];
    NSMutableDictionary<NSString *, NSMutableSet<NSString *> *> *voiceTexts=[NSMutableDictionary dictionary];
    NSMutableSet *voiceOwners=[NSMutableSet set];
    NSMutableSet *sources = [NSMutableSet set];
    NSUInteger visited = 0;
    while (queue.count && visited++ < 1800) {
        NSDictionary *entry = queue.firstObject; [queue removeObjectAtIndex:0];
        id object = entry[@"object"]; NSUInteger depth = [entry[@"depth"] unsignedIntegerValue];
        if ([seen containsObject:object]) continue;
        [seen addObject:object];
        if ([NSStringFromClass([object class]) containsString:@"MessageWrap"]) {
            [wraps addObject:@{@"object":object,@"order":@(visited)}];
            continue;
        }
        if (depth >= 12) continue;
        NSMutableArray *children = [NSMutableArray array];
        if ([object isKindOfClass:NSArray.class]) {
            NSArray *array = object;
            NSUInteger start = array.count > 250 ? array.count - 250 : 0;
            for (NSUInteger i = start; i < array.count; i++) [children addObject:array[i]];
        } else {
            for (NSString *getter in @[@"getCurrentMessageWrap", @"getMessageWrap", @"messageWrap"]) {
                id value = RPObjectGetter(object, getter);
                if (value && value != object) { [children addObject:value]; [sources addObject:[NSString stringWithFormat:@"%@.%@",NSStringFromClass([object class]),getter]]; }
            }
            for (NSString *key in @[@"m_arrMsgList", @"m_arrMessage", @"m_arrMessages", @"m_messageList", @"m_messages", @"m_arrMessageNodeData", @"m_arrMessageNodeViewModel", @"m_tableView", @"m_viewModel", @"viewModel", @"m_tableViewModel", @"m_chatViewModel", @"m_messageNodeData", @"m_nodeData", @"m_messageWrap", @"messageWrap", @"m_msgWrap", @"m_oMsgWrap", @"m_msg", @"m_message"]) {
                id value = RPValue(object,key);
                if (value && value != object && ![value isKindOfClass:NSString.class] && ![value isKindOfClass:NSNumber.class]) {
                    [children addObject:value]; [sources addObject:[NSString stringWithFormat:@"%@.%@",NSStringFromClass([object class]),key]];
                }
            }
            id boundVoice=RPVoiceBoundWrap(object);
            if (boundVoice) {
                [voiceOwners addObject:NSStringFromClass([object class])];
                NSString *text=RPVoiceTranscript(object);
                if (!text && autoVoice && allowAutoVoice && [object isKindOfClass:UIView.class] && [object respondsToSelector:NSSelectorFromString(@"onVoiceTrans:")] &&
                    ([RPString(boundVoice,@"m_nsFromUsr") isEqual:session] || [RPString(boundVoice,@"m_nsToUsr") isEqual:session]))
                    [voiceCandidates addObject:@{@"view":object,@"wrap":boundVoice}];
                if (text) {
                    [voiceTranscripts setObject:text forKey:boundVoice];
                    NSString *identity=RPVoiceIdentity(boundVoice);
                    if (identity) {
                        if (!voiceTexts[identity]) voiceTexts[identity]=[NSMutableSet set];
                        [voiceTexts[identity] addObject:text];
                    }
                }
            }
            if ([object isKindOfClass:UIViewController.class]) {
                UIViewController *vc = object;
                if (vc.isViewLoaded) [children addObject:vc.view];
            }
            if ([object isKindOfClass:UIView.class]) [children addObjectsFromArray:((UIView *)object).subviews];
        }
        for (id child in children) [queue addObject:@{@"object":child,@"depth":@(depth+1)}];
    }
    for (NSDictionary *entry in wraps) {
        id object=entry[@"object"];
        id type = RPValue(object, @"m_uiMessageType");
        NSString *text = RPString(object, @"m_nsContent");
        NSString *rawText=text ?: @"";
        NSString *from = RPString(object, @"m_nsFromUsr");
        NSString *to = RPString(object, @"m_nsToUsr");
        if (session.length && ![from isEqual:session] && ![to isEqual:session]) continue;
        NSInteger kind=[type respondsToSelector:@selector(integerValue)] ? [type integerValue] : 0;
        if (kind == 49) text=RPLinkText(text);
        else if (kind == 34) {
            NSString *identity=RPVoiceIdentity(object);
            NSSet *matches=identity ? voiceTexts[identity] : nil;
            text=RPVoiceTranscript(object) ?: (matches.count==1 ? matches.anyObject : nil);
            if (!text && !identity) text=[voiceTranscripts objectForKey:object];
            if (!text) text=RPMediaText(object,kind);
        }
        else if (kind == 3) {
            text=RPMediaText(object,kind);
            if (!text || !RPMessageHasContext(@{@"kind":@3,@"text":text})) continue;
        }
        else if (kind != 1) text=nil;
        if (text.length > 4000) text=[text substringToIndex:4000];
        if (text.length && from.length && to.length) {
            id time = RPValue(object, @"m_uiCreateTime");
            id local = RPValue(object, @"m_uiMesLocalID");
            id server = RPValue(object, @"m_n64MesSvrID");
            unsigned long long stamp = [time respondsToSelector:@selector(unsignedLongLongValue)] ? [time unsignedLongLongValue] : 0;
            NSString *key = [NSString stringWithFormat:@"%@|%@|%@|%@|%@|%@", from,to,time ?: @0,local ?: @0,server ?: @0,text];
            NSString *identity=[NSString stringWithFormat:@"%@|%@|%@|%@|%@",from,to,time ?: @0,local ?: @0,server ?: @0];
            if (![local respondsToSelector:@selector(unsignedLongLongValue)] || (![local unsignedLongLongValue] && ![server unsignedLongLongValue])) identity=[NSString stringWithFormat:@"%@|%@|%@|%ld|%@",from,to,time ?: @0,(long)kind,rawText];
            if (kind==34) {
                key=identity;
                if ([records[key][@"text"] hasPrefix:@"[语音转文字] "] && ![text hasPrefix:@"[语音转文字] "]) continue;
            }
            records[key] = @{@"id":identity,@"kind":@(kind),@"text":text, @"from":from, @"to":to,
                @"sender":RPString(object,@"m_nsRealChatUsr") ?: @"",
                @"selfID":RPString(object,@"m_nsSelfUsr") ?: RPString(object,@"m_nsMyUsrName") ?: @"",
                @"time":@(stamp), @"order":entry[@"order"]};
        }
    }
    NSMutableArray *messages = [NSMutableArray array];
    NSUInteger excluded = 0;
    for (NSDictionary *record in records.allValues) {
        if (session.length && ![record[@"from"] isEqual:session] && ![record[@"to"] isEqual:session]) { excluded++; continue; }
        [messages addObject:record];
    }
    [messages sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult result = [a[@"time"] compare:b[@"time"]];
        return result == NSOrderedSame ? [a[@"order"] compare:b[@"order"]] : result;
    }];

    NSUInteger voiceCount=0, transcriptCount=0;
    for (NSDictionary *record in messages) if ([record[@"kind"] integerValue]==34) {
        voiceCount++;
        if ([record[@"text"] hasPrefix:@"[语音转文字] "]) transcriptCount++;
    }
    NSMutableOrderedSet<NSString *> *voiceStates=[NSMutableOrderedSet orderedSet];
    for (NSDictionary *candidate in voiceCandidates.reverseObjectEnumerator) {
        NSString *identity=RPVoiceIdentity(candidate[@"wrap"]);
        if (identity && voiceTexts[identity].count) continue;
        NSString *state=RPVoiceRequestTranscription(candidate[@"view"],candidate[@"wrap"],chat.view);
        if (state) [voiceStates addObject:state];
    }
    NSString *voiceStatus=!autoVoice ? @"关闭" : (!allowAutoVoice ? @"开启（仅读取，不触发）" : (voiceStates.count ? [voiceStates.array componentsJoinedByString:@"；"] : @"没有可触发的可见语音节点"));
    return @{@"messages":messages, @"summary":[NSString stringWithFormat:@"检查对象 %lu；支持消息 %lu；排除其他会话 %lu；%@\n语音 %lu 条；已读取转写 %lu 条；未取得 %lu 条\n自动语音转写：%@\n语音绑定类型：%@\n探测路径：%@",
        (unsigned long)visited,(unsigned long)messages.count,(unsigned long)excluded,
        session.length ? @"已按会话标识过滤" : @"会话未知，仅按当前页面归属读取，角色可能未知",
        (unsigned long)voiceCount,(unsigned long)transcriptCount,(unsigned long)(voiceCount-transcriptCount),
        voiceStatus,
        [[voiceOwners.allObjects sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@", "],
        [[sources.allObjects sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@", "]]};
}
@interface RPMessagePreview : UIViewController
@property(nonatomic, copy) NSString *previewText;
@end
@implementation RPMessagePreview
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"聊天上下文 · 本机预览";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStylePlain target:self action:@selector(close)];
    UITextView *text = [UITextView new]; text.editable = NO; text.selectable = YES;
    text.font = [UIFont systemFontOfSize:15]; text.backgroundColor = UIColor.systemBackgroundColor;
    text.text = self.previewText; self.view = text;
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
@end

// Choose a unique visible WeChat composer without requiring keyboard focus.
static UITextView *RPComposer(UIViewController *chat) {
    NSArray<UITextView *> *all = RPEditors(chat.view);
    NSMutableArray *wechat = [NSMutableArray array];
    for (UITextView *editor in all) {
        if (editor.isFirstResponder) return editor;
        for (Class cls = editor.class; cls; cls = class_getSuperclass(cls)) {
            if ([NSStringFromClass(cls) isEqualToString:@"MMTextView"]) { [wechat addObject:editor]; break; }
        }
    }
    if (wechat.count == 1) return wechat.firstObject;
    return all.count == 1 ? all.firstObject : nil;
}
static NSString *RPMissingComposer(UIViewController *chat, NSString *session) {
    return [NSString stringWithFormat:@"%@ 的输入框未能唯一识别（可见编辑器 %lu 个；会话%@）",NSStringFromClass(chat.class),
        (unsigned long)RPEditors(chat.view).count,session.length ? @"已识别" : @"未识别"];
}

static UIWindow *RPWindow(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState != UISceneActivationStateForegroundActive || ![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows)
            if (window.isKeyWindow && window.windowLevel == UIWindowLevelNormal) return window;
    }
    // Older WeChat builds still use the UIApplicationDelegate window lifecycle.
    id delegate = UIApplication.sharedApplication.delegate;
    id legacy = RPValue(delegate, @"window");
    if ([legacy isKindOfClass:UIWindow.class] && ![legacy isHidden]) return legacy;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    for (UIWindow *window in UIApplication.sharedApplication.windows.reverseObjectEnumerator)
        if (!window.hidden && window.windowLevel == UIWindowLevelNormal && window.rootViewController) return window;
#pragma clang diagnostic pop
    return nil;
}
static NSArray<UIViewController *> *RPChildren(UIViewController *vc) {
    if ([vc isKindOfClass:UINavigationController.class]) {
        UIViewController *visible = ((UINavigationController *)vc).visibleViewController;
        return visible ? @[visible] : @[];
    }
    if ([vc isKindOfClass:UITabBarController.class]) {
        UIViewController *selected = ((UITabBarController *)vc).selectedViewController;
        return selected ? @[selected] : @[];
    }
    return vc.childViewControllers;
}
static NSArray<UIViewController *> *RPPath(UIViewController *root) {
    if (!root) return @[];
    NSMutableArray *all = [NSMutableArray array];
    NSMutableArray *queue = [NSMutableArray arrayWithObject:root];
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    while (queue.count && all.count < 128) {
        UIViewController *vc = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if ([seen containsObject:vc]) continue;
        [seen addObject:vc];
        [all addObject:vc];
        // Inspect every active child branch rather than choosing the last one.
        [queue addObjectsFromArray:RPChildren(vc)];
        if (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed)
            [queue addObject:vc.presentedViewController];
    }
    return all;
}
static UIViewController *RPFindChatWithCount(UIWindow *window, NSUInteger *count) {
    if (count) *count=0;
    if (!window) return nil;
    NSMutableArray *candidates = [NSMutableArray array];
    for (UIViewController *vc in RPPath(window.rootViewController)) {
        if (!RPVisible(vc) || RPEmpty(vc)) continue;
        if (RPChat(vc) || (RPSession(vc).length && RPEditors(vc.view).count)) [candidates addObject:vc];
    }
    // Multiple simultaneously visible chats must not silently target one conversation.
    if (candidates.count > 1) {
        NSMutableArray *leaves = [candidates mutableCopy];
        for (UIViewController *vc in candidates)
            for (UIViewController *other in candidates) {
                if (vc == other) continue;
                for (UIViewController *parent = other.parentViewController; parent; parent = parent.parentViewController)
                    if (parent == vc) { [leaves removeObjectIdenticalTo:vc]; break; }
            }
        candidates = leaves;
    }
    if (count) *count=candidates.count;
    return candidates.count == 1 ? candidates.firstObject : nil;
}
static UIViewController *RPFindChat(UIWindow *window) { return RPFindChatWithCount(window,NULL); }
static NSDictionary *RPKeyQuery(NSString *account) {
    return @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService: @"local.replyprobe.model",
             (__bridge id)kSecAttrAccount: account};
}
static NSString *RPReadKey(NSString *account) {
    NSMutableDictionary *q = [RPKeyQuery(account) mutableCopy];
    q[(__bridge id)kSecReturnData] = @YES;
    CFTypeRef value = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)q, &value);
    if (status != errSecSuccess) return @"";
    NSData *data = CFBridgingRelease(value);
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
}
static OSStatus RPSaveKey(NSString *key, NSString *account) {
    NSDictionary *q = RPKeyQuery(account);
    if (!key.length) { OSStatus r = SecItemDelete((__bridge CFDictionaryRef)q); return r == errSecItemNotFound ? errSecSuccess : r; }
    NSData *data = [key dataUsingEncoding:NSUTF8StringEncoding];
    OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)q, (__bridge CFDictionaryRef)@{(__bridge id)kSecValueData:data});
    if (status == errSecItemNotFound) {
        NSMutableDictionary *add = [q mutableCopy];
        add[(__bridge id)kSecValueData] = data;
        add[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
        status = SecItemAdd((__bridge CFDictionaryRef)add, NULL);
    }
    return status;
}
static BOOL RPHasLegacyJevDefault(NSUserDefaults *defaults, NSString *savedURL) {
    return ![defaults boolForKey:@"rp.judgeEndpointConfirmed"] && [savedURL isEqualToString:@"https://api.typesafe.ai"];
}

static NSDictionary<NSString *, NSString *> *RPStyleRules(void) {
    return @{
        @"自然": @"像本人在这个聊天里随手回一句：直接接话，不复述问题，不套客服开场或收尾，不刻意写成完整段落。",
        @"简短": @"尽量用一到十二个字直接回应，先回答最核心的问题。删掉解释、客套和重复，不主动展开，不做没有依据的承诺。",
        @"轻松幽默": @"口语化、轻松一点，可以有轻微自嘲或小玩笑，但不讽刺对方、不骂人、不油腻。先把事情回应清楚，再加入一点自然的趣味。",
        @"温柔共情": @"先识别并接住对方的情绪，再给实际回应或下一步。语气温和但不说教，不用空泛安慰，不把对方的感受说得比对方更严重。",
        @"专业礼貌": @"像可靠的同事沟通：先说结论，只补充已知的负责人、进度或时间点。需要信息时问一个明确的问题，避免推诿、空话和过度道歉。",
        @"坚定有边界": @"平和地说清能做什么、不能做什么。有上下文支持时给一个替代方案，避免用‘我尽量’搪塞对方，不替用户承诺时间。",
        @"高情商话术": @"先用一句话承接对方的情绪，再交代事实和可行的下一步。拒绝时可以提出有依据的替代方案，语气体贴，少用语气词。",
        @"贴吧老哥 v1.0": @"用贴吧式口语和短句，可用‘有一说一’之类的网感表达，适合时轻微自嘲或玩梗。熟悉时才用哥、兄弟，不骂人，不用书面客套。",
        @"拒绝加班": @"有加班要求时明确说出今晚的边界。上下文给了可行时间就提出改期，让对方知道今晚不用等。理由至多一句，不给含糊的承诺。",
        @"卑微乙方": @"用略夸张的乙方口吻，称‘您’，先确认收到或表示理解，可以加一句‘麻烦您了’。把分寸留在玩梗上，不虚构责任或随叫随到的承诺。",
        @"稳如老狗": @"像经验老到的同事，只给简短结论和已有的进度或时间点。语气平稳，省略客套、铺垫和多余解释。",
        @"已读乱回": @"用极短的一句话礼貌接住，能用一到六个字就不展开。不给时间或承诺，有明确问题时尽量保留必要回答。",
        @"鱼塘主": @"关系和话题合适时，先轻轻调侃，再接一点真诚的兴趣或赞许。句子短，给对方接话空间。不冷嘲、不油腻，严肃消息直接回应。",
        @"职场黑话": @"用对齐、闭环、拉通、复盘等办公室行话把一件事说得一本正经。合适时在一句里用两处，但要让对方看得懂重点。",
        @"阴阳怪气": @"表面客气，用一句反问或略夸张的客气表达轻微吐槽。只针对事情，不做人身攻击，冲突已经激化时收敛语气。",
        @"情绪价值": @"具体回应对方为什么会累、委屈或烦，认可感受，避免附和对方的自责。对方没求建议时先陪他把话说完，省去说教、泛泛安慰和生硬昵称。",
        @"夸夸": @"抓住对方提到的一处具体表现，真诚而热烈地夸一句，然后接住对方的正事。感叹号适量，避免浮夸奉承。",
        @"讨好型人格": @"先照顾对方的偏好，再用较软的口语给出回应，可用一句确认问题收尾。轻微自嘲适可而止，别虚构过失、承诺或委屈。"
    };
}

static NSArray<NSArray<NSString *> *> *RPStyleGroups(void) {
    return @[@[@"自然",@"简短",@"轻松幽默",@"温柔共情",@"专业礼貌",@"坚定有边界"],
             @[@"高情商话术",@"贴吧老哥 v1.0",@"拒绝加班",@"卑微乙方",@"稳如老狗",@"已读乱回",@"鱼塘主",@"职场黑话",@"阴阳怪气",@"情绪价值",@"夸夸",@"讨好型人格"]];
}

static NSString *RPStyleName(NSString *session) {
    NSString *name = [NSUserDefaults.standardUserDefaults stringForKey:[@"rp.style." stringByAppendingString:session ?: @""]];
    return name.length && RPStyleRules()[name] ? name : @"自然";
}

static NSString *RPStyleInstruction(NSString *style) {
    NSDictionary *rules = RPStyleRules();
    return rules[style] ?: rules[@"自然"];
}

@interface RPStylePicker : UITableViewController
@property(nonatomic, copy) NSArray<NSArray<NSString *> *> *groups;
@property(nonatomic, copy) NSString *selectedStyle;
@property(nonatomic, copy) void (^onSelect)(NSString *);
@end

@implementation RPStylePicker
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=@"回复风格";
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(close)];
}
- (NSInteger)numberOfSectionsInTableView:(__unused UITableView *)tableView { return self.groups.count; }
- (NSInteger)tableView:(__unused UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.groups[section].count; }
- (NSString *)tableView:(__unused UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section==0 ? @"常用风格" : @"JEV 话术";
}
- (NSString *)tableView:(__unused UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section==0 ? @"所选风格会在下次生成时生效。" : nil;
}
- (UITableViewCell *)tableView:(__unused UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    NSString *name=self.groups[path.section][path.row];
    cell.textLabel.text=name;
    cell.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.textLabel.adjustsFontForContentSizeCategory=YES;
    if ([name isEqualToString:self.selectedStyle]) {
        cell.accessoryType=UITableViewCellAccessoryCheckmark;
        cell.accessibilityTraits|=UIAccessibilityTraitSelected;
    }
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    tableView.userInteractionEnabled=NO;
    if (self.onSelect) self.onSelect(self.groups[path.section][path.row]);
    [self close];
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
@end

static NSString *RPPrivacyDeclaration(void) {
    NSString *destination = RPHasBuiltinService()
        ? @"聊天内容直连你在设置中选定的生成接口。自定义模式使用设置中显示的服务地址，内置模式使用随包配置的服务。"
        : @"聊天内容只发往设置中显示的生成服务。";
    return [destination stringByAppendingString:
        @"插件没有自建服务器。开启自动建议后，会先在设备上筛选历史，再按需发送聊天上下文；筛选不调用网络。开启 JEV 后，上下文和候选还会直连你配置的 JEV 接口。\n\n"
        @"聊天上下文和候选只在内存中临时使用。插件不将它们写入磁盘或日志，图片识别文字和微信已有的语音转写也一样。开启自动语音转写时，会调用微信自身的语音转写功能；音频处理是否联网及其留存规则由微信决定。\n\n"
        @"你填写的密钥保存在 iOS 钥匙串。接口服务商如何处理收到的数据，以其隐私政策为准。"];
}

@interface RPSettings : UITableViewController
@property(nonatomic, copy) NSString *diagnostics;
@property(nonatomic, copy) NSString *session;
@property(nonatomic, strong) UISwitch *autoVoiceTranscription;
@property(nonatomic, strong) NSArray<UITextField *> *fields;
@property(nonatomic, strong) UISwitch *judgeEnabled;
@property(nonatomic, strong) UISegmentedControl *protocolChoice;
@property(nonatomic, strong) UISegmentedControl *sourceChoice;
@property(nonatomic, strong) RPJevClient *testClient;
@property(nonatomic, copy) NSString *testStatus;
@property(nonatomic, strong) RPJevClient *judgeTestClient;
@property(nonatomic, copy) NSString *judgeTestStatus;
@property(nonatomic, strong) UILabel *heroTitle;
@property(nonatomic, strong) UILabel *heroDetail;
@property(nonatomic, strong) UITextField *generationBase;
@property(nonatomic, copy) NSString *builtinProvider;
@end
@implementation RPSettings
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"回复助手";
    self.edgesForExtendedLayout = UIRectEdgeNone;
    self.extendedLayoutIncludesOpaqueBars = NO;
    self.tableView.backgroundColor=UIColor.systemGroupedBackgroundColor;
    self.tableView.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentAutomatic;
    UIView *hero=[[UIView alloc] initWithFrame:CGRectMake(0,0,CGRectGetWidth(self.tableView.bounds),1)];
    self.heroTitle=[UILabel new];
    self.heroTitle.text=@"聊得自然，回得轻松";
    self.heroTitle.font=[UIFont preferredFontForTextStyle:UIFontTextStyleTitle2];
    self.heroTitle.adjustsFontForContentSizeCategory=YES;
    self.heroTitle.textColor=UIColor.labelColor;
    self.heroTitle.numberOfLines=0;
    self.heroTitle.accessibilityTraits|=UIAccessibilityTraitHeader;
    [hero addSubview:self.heroTitle];
    self.heroDetail=[UILabel new];
    self.heroDetail.text=[NSString stringWithFormat:@"XQReplyProbe v%@ · %@", RPVersion, RPHasBuiltinService() ? [NSString stringWithFormat:@"内置每日 %lu 次，自定义无插件次数限制",(unsigned long)RPUsageLimit] : @"使用自定义模型接口"];
    self.heroDetail.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.heroDetail.adjustsFontForContentSizeCategory=YES;
    self.heroDetail.textColor=UIColor.secondaryLabelColor;
    self.heroDetail.numberOfLines=0;
    [hero addSubview:self.heroDetail];
    self.tableView.tableHeaderView=hero;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStylePlain target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStyleDone target:self action:@selector(save)];
    [NSUserDefaults.standardUserDefaults registerDefaults:@{@"rp.autoConsent":@NO}];
    NSMutableArray *fields = [NSMutableArray array];
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSString *savedJudgeURL = [d stringForKey:@"rp.judgeBase"];
    NSString *savedJudgeModel = [d stringForKey:@"rp.judgeModel"];
    BOOL judgeKeyNeedsReentry = RPHasLegacyJevDefault(d, savedJudgeURL);
    NSString *judgeKey = savedJudgeURL.length && !judgeKeyNeedsReentry ? RPReadKey(@"judge-key") : @"";
    NSArray *values = @[ [d stringForKey:@"rp.model"] ?: @"", RPReadKey(@"api-key"), savedJudgeURL.length && !judgeKeyNeedsReentry ? savedJudgeURL : RPDefaultJevURL, savedJudgeModel.length ? savedJudgeModel : RPDefaultJevModel, judgeKey, [d stringForKey:@"rp.tone"] ?: @"自然、简洁、礼貌，不编造承诺" ];
    NSArray *placeholders = @[@"模型 ID（手动填写）", @"生成 API Key（Keychain）",@"JEV 判断接口地址",@"JEV 模型 ID",judgeKeyNeedsReentry ? @"升级后请重新填写 JEV API Key" : @"JEV API Key（Keychain）",@"回复语气，可自行修改"];
    for (NSUInteger i = 0; i < values.count; i++) {
        UITextField *field = [UITextField new];
        field.text = values[i]; field.placeholder = placeholders[i];
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.secureTextEntry = i == 1 || i == 4;
        field.font = [UIFont systemFontOfSize:14];
        field.accessibilityLabel = @[@"生成模型", @"生成密钥", @"JEV接口", @"JEV模型", @"JEV密钥", @"回复语气"][i];
        if (i>=2 && i<=4) [field addTarget:self action:@selector(judgeConfigurationChanged) forControlEvents:UIControlEventEditingChanged];
        [fields addObject:field];
    }
    self.fields = fields;
    self.generationBase=[UITextField new];
    self.generationBase.text=RPCustomGenerationBase();
    self.generationBase.placeholder=@"服务器地址（https://…）";
    self.generationBase.accessibilityLabel=@"生成服务服务器地址";
    self.generationBase.keyboardType=UIKeyboardTypeURL;
    self.generationBase.autocapitalizationType=UITextAutocapitalizationTypeNone;
    self.generationBase.autocorrectionType=UITextAutocorrectionTypeNo;
    self.generationBase.clearButtonMode=UITextFieldViewModeWhileEditing;
    self.generationBase.font=self.fields.firstObject.font;
    self.protocolChoice = [[UISegmentedControl alloc] initWithItems:@[@"Chat",@"Responses"]];
    self.protocolChoice.selectedSegmentIndex = [d boolForKey:@"rp.responses"] ? 1 : 0;
    self.sourceChoice = [[UISegmentedControl alloc] initWithItems:@[@"内置",@"自定义"]];
    self.builtinProvider=RPBuiltinProvider();
    self.sourceChoice.selectedSegmentIndex = [d boolForKey:@"rp.useBuiltin"] ? 0 : 1;
    [self.sourceChoice addTarget:self action:@selector(sourceChanged) forControlEvents:UIControlEventValueChanged];
    self.judgeEnabled = [UISwitch new]; self.judgeEnabled.on = [d boolForKey:@"rp.judgeEnabled"] && judgeKey.length > 0;
    self.autoVoiceTranscription=[UISwitch new];
    self.autoVoiceTranscription.on=self.session.length && [d boolForKey:[@"rp.autoVoice." stringByAppendingString:self.session]];
    [self.autoVoiceTranscription addTarget:self action:@selector(autoVoiceChanged:) forControlEvents:UIControlEventValueChanged];
}
- (void)autoVoiceChanged:(UISwitch *)sender {
    if (!self.session.length) { sender.on=NO; return; }
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:[@"rp.autoVoice." stringByAppendingString:self.session]];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIView *header=self.tableView.tableHeaderView;
    CGFloat width=CGRectGetWidth(self.tableView.bounds);
    if (!header || width<=0) return;
    UIEdgeInsets margins=self.tableView.layoutMargins;
    UITableViewCell *reference=[self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    if (reference) {
        [reference layoutIfNeeded];
        CGRect content=[reference.contentView convertRect:reference.contentView.layoutMarginsGuide.layoutFrame toView:header];
        margins.left=CGRectGetMinX(content);
        margins.right=width-CGRectGetMaxX(content);
    } else if (fabs(CGRectGetWidth(header.frame)-width)<0.5 && CGRectGetWidth(self.heroTitle.frame)>0) {
        margins.left=CGRectGetMinX(self.heroTitle.frame);
        margins.right=width-CGRectGetMaxX(self.heroTitle.frame);
    }
    CGFloat leading=MAX(0,margins.left);
    CGFloat textWidth=MAX(1,width-leading-MAX(0,margins.right));
    CGFloat titleHeight=ceil([self.heroTitle sizeThatFits:CGSizeMake(textWidth,CGFLOAT_MAX)].height);
    CGFloat detailHeight=ceil([self.heroDetail sizeThatFits:CGSizeMake(textWidth,CGFLOAT_MAX)].height);
    self.heroTitle.frame=CGRectMake(leading,18,textWidth,titleHeight);
    self.heroDetail.frame=CGRectMake(leading,CGRectGetMaxY(self.heroTitle.frame)+7,textWidth,detailHeight);
    CGFloat height=CGRectGetMaxY(self.heroDetail.frame)+12;
    if (fabs(CGRectGetWidth(header.frame)-width)>0.5 || fabs(CGRectGetHeight(header.frame)-height)>0.5) {
        header.frame=CGRectMake(0,0,width,height);
        self.tableView.tableHeaderView=header;
    }
}
- (NSInteger)numberOfSectionsInTableView:(__unused UITableView *)tableView { return 5; }
- (NSInteger)tableView:(__unused UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section==1 && self.sourceChoice.selectedSegmentIndex==0) return 5;
    return [@[@2,@6,@5,@1,@2][section] integerValue];
}
- (NSString *)tableView:(__unused UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"使用说明", @"模型服务", @"进阶 · JEV 判断", @"回复风格", @"诊断与帮助"][section];
}
- (NSString *)tableView:(__unused UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"自动转写仅在当前聊天内对可见语音触发微信转文字；开启后微信会处理语音，是否联网由微信决定。建议栏的语音转写文字才会进入模型上下文。回到后台会关闭建议并清空历史缓存。";
    if (section == 1 && self.sourceChoice.selectedSegmentIndex == 0) return [RPBuiltinProviderConfig(self.builtinProvider)[@"genKey"] length] ? [NSString stringWithFormat:@"内置服务共用每日 %lu 次，今日已用 %lu 次。测试连接不计次，北京时间零点重置。",(unsigned long)RPUsageLimit,(unsigned long)RPUsageCount()] : @"此内置服务缺少打包密钥，请切换服务，或重新打包。";
    if (section == 1) return @"可填写 HTTPS 根地址、版本前缀或与协议匹配的完整接口地址。测试连接会使用当前设置发送固定文本，服务商可能计费。";
    if (section == 2) return @"启用后，聊天上下文会发给此处配置的 JEV 接口进行判断和排序。测试会使用当前填写的接口、模型和 Key 发送固定测试文本，无需先保存或开启。";
    if (section == 3) return @"通用语气偏好适用于所有会话。在聊天建议栏可另选当前会话的风格，下次生成时生效。";
    return nil;
}
- (CGFloat)privacyBodyHeightForWidth:(CGFloat)width {
    return ceil([RPPrivacyDeclaration() boundingRectWithSize:CGSizeMake(width,CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin attributes:@{NSFontAttributeName:[UIFont systemFontOfSize:13]} context:nil].size.height)+2;
}
- (CGFloat)privacyFooterTextWidthForTableView:(UITableView *)tableView {
    UIEdgeInsets margins=tableView.layoutMargins;
    return MAX(1,CGRectGetWidth(tableView.bounds)-margins.left-margins.right);
}
- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
    if (section != 4) return nil;
    CGFloat width=CGRectGetWidth(tableView.bounds);
    CGFloat leading=tableView.layoutMargins.left;
    CGFloat bodyWidth=[self privacyFooterTextWidthForTableView:tableView];
    CGFloat bodyTop=28;
    CGFloat footerHeight=[self tableView:tableView heightForFooterInSection:section];
    UIView *container=[[UIView alloc] initWithFrame:CGRectMake(0,0,width,footerHeight)];
    UILabel *heading=[[UILabel alloc] initWithFrame:CGRectMake(leading,6,bodyWidth,18)];
    heading.text=@"隐私说明";
    heading.font=[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    heading.textColor=UIColor.whiteColor;
    heading.accessibilityTraits|=UIAccessibilityTraitHeader;
    [container addSubview:heading];
    UILabel *body=[UILabel new];
    body.text=RPPrivacyDeclaration();
    body.font=[UIFont systemFontOfSize:13];
    body.textColor=UIColor.secondaryLabelColor;
    body.numberOfLines=0;
    body.frame=CGRectMake(leading,bodyTop,bodyWidth,[self privacyBodyHeightForWidth:bodyWidth]);
    [container addSubview:body];
    return container;
}
- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    if (section != 4) return UITableViewAutomaticDimension;
    return 36+[self privacyBodyHeightForWidth:[self privacyFooterTextWidthForTableView:tableView]];
}
- (UITableViewCell *)tableView:(__unused UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    BOOL builtin = self.sourceChoice.selectedSegmentIndex == 0;
    if (path.section == 1 && builtin && path.row>=3) {
        cell.textLabel.text=@[@"注册七牛云 · 邀请链接",@"蚂蚁数字科技 · 邀请链接"][path.row-3];
        cell.textLabel.textColor=UIColor.systemBlueColor; cell.textLabel.numberOfLines=0;
        cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator; return cell;
    }
    if (path.section == 1 && path.row == 0) {
        cell.textLabel.text = @"生成服务来源"; cell.accessoryView = self.sourceChoice; return cell;
    }
    if ([path isEqual:[self testPath]]) {
        cell.textLabel.text=self.testStatus ?: @"测试连接"; cell.textLabel.numberOfLines=0;
        cell.textLabel.textColor=UIColor.systemBlueColor; cell.selectionStyle=UITableViewCellSelectionStyleDefault; return cell;
    }
    if (path.section == 1 && builtin) {
        NSDictionary *config=RPBuiltinProviderConfig(self.builtinProvider);
        cell.textLabel.text=[NSString stringWithFormat:@"%@ · %@%@",RPBuiltinProviderName(self.builtinProvider),config[@"genModel"],
                             [config[@"genKey"] length] ? @"" : @"（未配置 Key）"];
        cell.textLabel.numberOfLines=0;
        cell.accessibilityHint=@"切换内置服务";
        cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle=UITableViewCellSelectionStyleDefault;
        return cell;
    }
    if (path.section == 1) {
        if (path.row==1) { cell.textLabel.text=@"接口协议"; cell.accessoryView=self.protocolChoice; return cell; }
        UITextField *field=path.row==2 ? self.generationBase : self.fields[path.row-3];
        field.translatesAutoresizingMaskIntoConstraints=NO; [cell.contentView addSubview:field];
        [NSLayoutConstraint activateConstraints:@[[field.leadingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.leadingAnchor],[field.trailingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.trailingAnchor],[field.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:8],[field.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-8]]];
        return cell;
    }
    if (path.section == 0 && path.row == 0) { cell.textLabel.text = @"从聊天建议栏的齿轮打开设置"; cell.textLabel.numberOfLines=0; }
    else if (path.section == 0 && path.row == 1) { cell.textLabel.text=@"自动转写当前聊天语音"; cell.textLabel.numberOfLines=0; cell.accessoryView=self.autoVoiceTranscription; }
    else if (path.section == 2 && path.row == 0) { cell.textLabel.text = @"启用 JEV 判断与排序"; cell.accessoryView = self.judgeEnabled; }
    else if (path.section == 2 && path.row == 4) {
        cell.textLabel.text=self.judgeTestStatus ?: @"测试 JEV 连接";
        cell.textLabel.textColor=UIColor.systemBlueColor;
        cell.textLabel.numberOfLines=0;
        cell.selectionStyle=UITableViewCellSelectionStyleDefault;
    } else if (path.section == 2 || path.section == 3) {
        NSUInteger index = path.section == 2 ? path.row + 1 : 5;
        UITextField *field = self.fields[index];
        field.translatesAutoresizingMaskIntoConstraints = NO;
        [cell.contentView addSubview:field];
        [NSLayoutConstraint activateConstraints:@[[field.leadingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.leadingAnchor], [field.trailingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.trailingAnchor], [field.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:8], [field.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-8]]];
    } else if (path.section == 4) {
        cell.textLabel.text = @[@"查看运行诊断", @"导出诊断"][path.row];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    }
    return cell;
}
- (void)tableView:(__unused UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == 1 && self.sourceChoice.selectedSegmentIndex == 0 && path.row>=3) {
        NSString *link=@[@"https://s.qiniu.com/eieM3i",@"https://maas.antdigital.com/invite/SJEZC2HZ"][path.row-3];
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:link] options:@{} completionHandler:nil]; return;
    }
    if ([path isEqual:[self testPath]]) { [self testConnection]; return; }
    if (path.section == 1 && path.row == 2 && self.sourceChoice.selectedSegmentIndex == 0) {
        UIAlertController *picker=[UIAlertController alertControllerWithTitle:@"切换内置服务" message:@"测试使用当前选择，点击保存后应用到回复建议。" preferredStyle:UIAlertControllerStyleAlert];
        for (NSString *provider in @[@"antdigital",@"qiniu"]) {
            NSString *title=RPBuiltinProviderName(provider);
            if (![RPBuiltinProviderConfig(provider)[@"genKey"] length]) title=[title stringByAppendingString:@"（未配置 Key）"];
            [picker addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
                self.builtinProvider=provider;
                [self sourceChanged];
            }]];
        }
        [picker addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:picker animated:YES completion:nil];
        return;
    }
    if (path.section == 2 && path.row == 4) { [self testJudgeConnection]; return; }
    if (path.section != 4) return;
    if (path.row == 0) {
        UIViewController *details = [UIViewController new];
        details.title = @"运行诊断";
        UITextView *text = [UITextView new];
        text.editable = NO; text.selectable = YES;
        text.text = self.diagnostics; text.font = [UIFont systemFontOfSize:14];
        text.backgroundColor = UIColor.systemBackgroundColor;
        details.view = text;
        [self.navigationController pushViewController:details animated:YES];
        return;
    }
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[self.diagnostics ?: @"无诊断"] applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.view;
    share.popoverPresentationController.sourceRect = CGRectMake(20, 100, 1, 1);
    [self presentViewController:share animated:YES completion:nil];
}
- (void)message:(NSString *)message {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"回复助手" message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)sourceChanged {
    [self.testClient cancel]; self.testClient = nil; self.testStatus = nil;
    [self.tableView reloadData];
}
- (NSIndexPath *)testPath { return [NSIndexPath indexPathForRow:self.sourceChoice.selectedSegmentIndex == 0 ? 1 : 5 inSection:1]; }
- (NSString *)enteredGenerationBase {
    return [self.generationBase.text ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
- (NSString *)savedActorKeyForBase:(NSString *)base {
    NSString *saved=[NSUserDefaults.standardUserDefaults stringForKey:@"rp.baseURL"] ?: @"";
    NSURLComponents *savedURL=[NSURLComponents componentsWithString:saved];
    NSURLComponents *newURL=[NSURLComponents componentsWithString:base];
    BOOL sameServer=[savedURL.host.lowercaseString isEqualToString:newURL.host.lowercaseString] &&
        [(savedURL.port ?: @443) isEqual:(newURL.port ?: @443)];
    return sameServer ? RPReadKey(@"actor-key") : @"";
}
- (void)testConnection {
    if (self.testClient || self.judgeTestClient) return;
    [self.view endEditing:YES];
    NSCharacterSet *trim = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSString *base=[self enteredGenerationBase];
    NSDictionary *config = @{@"genBase":base,
        @"genModel":[self.fields[0].text ?: @"" stringByTrimmingCharactersInSet:trim],
        @"genKey":[self.fields[1].text ?: @"" stringByTrimmingCharactersInSet:trim],
        @"actorKey":[self savedActorKeyForBase:base],@"responses":@(self.protocolChoice.selectedSegmentIndex == 1)};
    if (self.sourceChoice.selectedSegmentIndex == 0) {
        config = RPBuiltinProviderConfig(self.builtinProvider);
        if (![config[@"genKey"] length]) { [self message:@"此内置服务未配置 Key，请切换服务或重新打包。"]; return; }
    }
    NSURL *url = RPGenerationURL(config[@"genBase"],[config[@"responses"] boolValue]);
    if (!url) { [self message:@"请填写有效的 HTTPS 服务器地址，并确认地址与所选接口协议匹配。"]; return; }
    NSString *endpoint = url.absoluteString;
    self.testStatus = @"正在测试连接…";
    [self.tableView reloadRowsAtIndexPaths:@[[self testPath]] withRowAnimation:UITableViewRowAnimationNone];
    self.testClient = [[RPJevClient alloc] initWithConfig:config];
    __weak RPSettings *weakSelf = self;
    [self.testClient testConnection:^(BOOL success, NSString *message) {
        RPSettings *strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf.testClient cancel]; strongSelf.testClient = nil;
        strongSelf.testStatus = success ? @"测试连接：成功（点击重试）" : @"测试连接：失败（点击重试）";
        [strongSelf.tableView reloadRowsAtIndexPaths:@[[strongSelf testPath]] withRowAnimation:UITableViewRowAnimationNone];
        [strongSelf message:[NSString stringWithFormat:@"%@\n\n请求地址：%@",message,endpoint]];
    }];
}
- (void)judgeConfigurationChanged {
    if (!self.judgeTestStatus) return;
    [self.judgeTestClient cancel];
    self.judgeTestClient=nil;
    self.judgeTestStatus=nil;
    [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:4 inSection:2]] withRowAnimation:UITableViewRowAnimationNone];
}
- (void)testJudgeConnection {
    if (self.judgeTestClient || self.testClient) return;
    [self.view endEditing:YES];
    NSCharacterSet *trim=NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSDictionary *config=@{@"judgeBase":[self.fields[2].text ?: @"" stringByTrimmingCharactersInSet:trim],
        @"judgeModel":[self.fields[3].text ?: @"" stringByTrimmingCharactersInSet:trim],
        @"judgeKey":[self.fields[4].text ?: @"" stringByTrimmingCharactersInSet:trim]};
    NSIndexPath *path=[NSIndexPath indexPathForRow:4 inSection:2];
    self.judgeTestStatus=@"正在测试 JEV 连接…";
    [self.tableView reloadRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationNone];
    self.judgeTestClient=[[RPJevClient alloc] initWithConfig:config];
    __weak RPSettings *weakSelf=self;
    [self.judgeTestClient testJudgeConnection:^(BOOL success, NSString *message) {
        RPSettings *settings=weakSelf;
        if (!settings) return;
        [settings.judgeTestClient cancel];
        settings.judgeTestClient=nil;
        settings.judgeTestStatus=success ? @"JEV 连接成功 · 重新测试" : @"JEV 连接失败 · 重新测试";
        [settings.tableView reloadRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationNone];
        [settings message:message];
    }];
}
- (void)save {
    BOOL custom = self.sourceChoice.selectedSegmentIndex == 1;
    NSString *base = [self enteredGenerationBase];
    NSString *model = [self.fields[0].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSCharacterSet *whitespace = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSString *judgeBase = [self.fields[2].text stringByTrimmingCharactersInSet:whitespace];
    NSString *judgeModel = [self.fields[3].text stringByTrimmingCharactersInSet:whitespace];
    NSString *judgeKey = [self.fields[4].text stringByTrimmingCharactersInSet:whitespace] ?: @"";
    if ((judgeBase.length && !RPServiceURL(judgeBase,YES)) || (self.judgeEnabled.on && (!judgeBase.length || !judgeModel.length || !judgeKey.length))) {
        [self message:@"请补全 JEV HTTPS 接口、模型和 Key，或关闭 JEV 判断层。"]; return;
    }
    if ([judgeKey rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location != NSNotFound) { [self message:@"JEV Key 不能含换行。"]; return; }
    if (custom) {
        if (!RPGenerationURL(base,self.protocolChoice.selectedSegmentIndex == 1)) { [self message:@"请填写有效的 HTTPS 服务器地址，并确认地址与所选接口协议匹配。"]; return; }
        OSStatus status = RPSaveKey(self.fields[1].text ?: @"", @"api-key");
        if (status != errSecSuccess) { [self message:[NSString stringWithFormat:@"Keychain 保存失败（%d），配置未保存。", (int)status]]; return; }
    }
    OSStatus judgeStatus = RPSaveKey(judgeKey, @"judge-key");
    if (judgeStatus != errSecSuccess) { [self message:@"JEV Keychain 保存失败，请重试。"]; return; }
    if (custom && ![self savedActorKeyForBase:base].length && RPReadKey(@"actor-key").length && RPSaveKey(@"",@"actor-key") != errSecSuccess) {
        [self message:@"无法清除旧服务的额外鉴权值，请重试。"]; return;
    }
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setBool:!custom forKey:@"rp.useBuiltin"];
    if (!custom) [d setObject:self.builtinProvider forKey:RPBuiltinProviderPreference];
    if (custom) {
        [d setObject:model ?: @"" forKey:@"rp.model"];
        [d setObject:base forKey:@"rp.baseURL"];
    }
    [d setObject:judgeBase ?: @"" forKey:@"rp.judgeBase"];
    [d setBool:YES forKey:@"rp.judgeEndpointConfirmed"];
    [d setObject:judgeModel ?: @"" forKey:@"rp.judgeModel"];
    [d setObject:self.fields[5].text ?: @"" forKey:@"rp.tone"];
    if (custom) [d setBool:self.protocolChoice.selectedSegmentIndex == 1 forKey:@"rp.responses"];
    [d setBool:self.judgeEnabled.on forKey:@"rp.judgeEnabled"];
    [self.view endEditing:YES];
    [self message:@"配置已保存。打开聊天页回复助手，检查上下文后点击生成建议。"];
}
- (void)close {
    [self.testClient cancel]; self.testClient=nil;
    [self.judgeTestClient cancel]; self.judgeTestClient=nil;
    [self dismissViewControllerAnimated:YES completion:nil];
}
@end

static NSDictionary *RPCloudConfig(void) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSString *judgeURL = [d stringForKey:@"rp.judgeBase"];
    NSString *judgeModel = [d stringForKey:@"rp.judgeModel"];
    BOOL hasSavedJevEndpoint = judgeURL.length && !RPHasLegacyJevDefault(d, judgeURL);
    NSMutableDictionary *config = [@{@"genBase":[d stringForKey:@"rp.baseURL"] ?: @"",@"genModel":[d stringForKey:@"rp.model"] ?: @"",@"genKey":RPReadKey(@"api-key"),@"actorKey":RPReadKey(@"actor-key"),@"responses":@([d boolForKey:@"rp.responses"]),
        @"judgeBase":hasSavedJevEndpoint ? judgeURL : RPDefaultJevURL,@"judgeModel":judgeModel.length ? judgeModel : RPDefaultJevModel,@"judgeKey":hasSavedJevEndpoint ? RPReadKey(@"judge-key") : @"",@"judgeEnabled":@(hasSavedJevEndpoint && [d boolForKey:@"rp.judgeEnabled"]),@"tone":[d stringForKey:@"rp.tone"] ?: @"自然、简洁、礼貌"} mutableCopy];
    config[@"builtin"]=@([d boolForKey:@"rp.useBuiltin"]);
    if ([d boolForKey:@"rp.useBuiltin"]) [config addEntriesFromDictionary:RPBuiltinConfig()];
    return config;
}

static NSDictionary *RPConfigWithStyle(NSDictionary *config, NSString *session) {
    if (!session.length) return config;
    NSString *style=RPStyleName(session);
    NSMutableDictionary *styled=[config mutableCopy];
    styled[@"matchOwnVoice"]=@([style isEqualToString:@"自然"]);
    styled[@"tone"]=[NSString stringWithFormat:@"会话风格「%@」：%@\n通用语气偏好（与会话风格相容时采用）：%@",style,RPStyleInstruction(style),config[@"tone"] ?: @""];
    return styled;
}

@interface RPAssistant : UITableViewController
@property(nonatomic, copy) NSString *conversation;
@property(nonatomic, copy) NSString *session;
@property(nonatomic, copy) NSString *status;
@property(nonatomic, strong) UITextView *context;
@property(nonatomic, strong) RPJevClient *client;
@property(nonatomic, strong) NSArray<NSString *> *replies;
@property(nonatomic, copy) void (^onSelect)(NSString *);
@property(nonatomic) BOOL running;
@property(nonatomic) BOOL closed;
@end
@implementation RPAssistant
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"JEV 回复助手";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStylePlain target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"生成建议" style:UIBarButtonItemStyleDone target:self action:@selector(generate)];
    self.context = [UITextView new]; self.context.text = self.conversation;
    self.context.font = [UIFont systemFontOfSize:15]; self.context.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    self.context.accessibilityLabel = @"发送给模型的聊天上下文，可编辑";
    self.context.frame = CGRectMake(0,0,self.view.bounds.size.width,190);
    self.tableView.tableHeaderView = self.context;
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 65;
    if (!self.status) self.status = @"检查或编辑上方文本，再点击生成。";
}
- (NSInteger)numberOfSectionsInTableView:(__unused UITableView *)tableView { return 2; }
- (NSInteger)tableView:(__unused UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 0 ? 1 : self.replies.count; }
- (NSString *)tableView:(__unused UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return section == 0 ? @"状态" : @"候选回复 · 点击填入"; }
- (NSString *)tableView:(__unused UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section != 0) return @"不自动发送。若会话标识未知，候选仅可手动复制。";
    NSDictionary *c = RPCloudConfig();
    return [NSString stringWithFormat:@"生成服务：%@\nJEV 判断：%@\n点击生成会把上方文本发往这些服务，可先删改；不自动保存文本。", [NSURL URLWithString:c[@"genBase"]].host ?: @"未配置", [c[@"judgeEnabled"] boolValue] ? ([NSURL URLWithString:c[@"judgeBase"]].host ?: @"未配置") : @"关闭"];
}
- (UITableViewCell *)tableView:(__unused UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.textLabel.numberOfLines = 0; cell.textLabel.font = [UIFont systemFontOfSize:15];
    cell.textLabel.text = path.section == 0 ? self.status : self.replies[path.row];
    if (path.section == 1) cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}
- (void)tableView:(__unused UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    if (path.section != 1 || self.running || self.closed) return;
    NSString *reply = self.replies[path.row];
    self.closed = YES; [self.client cancel];
    void (^select)(NSString *) = self.onSelect;
    [self dismissViewControllerAnimated:YES completion:^{ if (select) select(reply); }];
}
- (void)generate {
    if (self.running || self.closed) return;
    [self.view endEditing:YES];
    [self.client cancel]; self.client = [[RPJevClient alloc] initWithConfig:RPConfigWithStyle(RPCloudConfig(),self.session)];
    self.running = YES; self.replies = @[]; self.context.editable = NO;
    self.navigationItem.rightBarButtonItem.enabled = NO;
    self.status = @"正在判断、生成与排序…可关闭取消。"; [self.tableView reloadData];
    __weak RPAssistant *weakSelf = self;
    [self.client analyze:self.context.text completion:^(NSArray<NSString *> *replies, NSString *status) {
        RPAssistant *vc = weakSelf; if (!vc || vc.closed) return;
        vc.running = NO; vc.context.editable = YES; vc.navigationItem.rightBarButtonItem.enabled = YES;
        vc.replies = replies; vc.status = status; [vc.tableView reloadData];
    }];
}
- (void)close { self.closed = YES; [self.client cancel]; [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; if (!self.view.window) { self.closed = YES; [self.client cancel]; } }
@end

@interface RPProbe : NSObject
@property(nonatomic,strong) RPReplyBar *replyBar;
@property(nonatomic,weak) UIScrollView *reservedList;
@property(nonatomic,strong) UIView *originalFooter;
@property(nonatomic,strong) UIView *footerHost;
@property(nonatomic) CGRect reservedOriginal;
@property(nonatomic) CGRect reservedApplied;

@property(nonatomic,strong) NSMutableDictionary<NSString *,NSArray *> *histories;
@property(nonatomic,strong) RPJevClient *inlineClient;
@property(nonatomic,strong) NSArray *inlineReplies;
@property(nonatomic,strong) NSMutableDictionary *replyCache;
@property(nonatomic,copy) NSString *inlineSession;
@property(nonatomic,copy) NSString *contextFingerprint;
@property(nonatomic,copy) NSString *requestedFingerprint;
@property(nonatomic,copy) NSDictionary *inlineConfig;
@property(nonatomic) BOOL inlineEnabled;
@property(nonatomic) BOOL inlineBusy;
@property(nonatomic) NSTimeInterval lastScan;
@property(nonatomic) NSTimeInterval lastGeneration;
@property(nonatomic) NSTimeInterval contextChangedAt;
@property(nonatomic) NSUInteger inlineEpoch;

@property(nonatomic, copy) NSString *messageSummary;
@property(nonatomic, copy) NSString *generationTiming;
@property(nonatomic, copy) NSString *replyBarDiagnostics;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, weak) UIViewController *chat;
@property(nonatomic, weak) UINavigationController *replyPanelModal;
@property(nonatomic, weak) UIAlertController *consentAlert;
@property(nonatomic, copy) NSString *visiblePath;
@property(nonatomic, strong) UITapGestureRecognizer *settingsGesture;
@property(nonatomic, weak) UITextView *focused;
@property(nonatomic, copy) NSString *lastResult;
@property(nonatomic) NSUInteger routeEpoch;
@property(nonatomic, copy) NSString *routeSession;
@end

@implementation RPProbe
- (void)start {
    [NSUserDefaults.standardUserDefaults registerDefaults:@{@"rp.useBuiltin":@(RPHasBuiltinService())}];
    self.replyCache=[NSMutableDictionary dictionary];
    self.histories=[NSMutableDictionary dictionary]; self.inlineReplies=@[];
    self.replyBar=[[RPReplyBar alloc] initWithFrame:CGRectZero];
    __weak RPProbe *weakSelf=self;
    self.replyBar.onToggle=^(BOOL on) { [weakSelf animateInlineToggle:on]; };
    self.replyBar.onRefresh=^{ [weakSelf generateInline:YES]; };
    self.replyBar.onSettings=^{ [weakSelf settings]; };
    self.replyBar.onUnlock=^{ [weakSelf unlockChat]; };
    self.replyBar.onContext=^{ [weakSelf readMessages]; };
    self.replyBar.onStyle=^{ [weakSelf chooseStyle]; };
    self.replyBar.onSend=^(NSString *text) { [weakSelf sendSuggestion:text]; };
    self.replyBar.onSelect=^(NSString *text) {
        RPProbe *probe=weakSelf; UIViewController *chat=probe.chat; UITextView *editor=RPComposer(chat);
        if (!probe.inlineEnabled || !RPBoundSessionMatches(probe.inlineSession,RPSession(chat),probe.inlineEpoch,probe.routeEpoch)) { [probe notice:@"会话已变化，请重新生成建议"]; return; }
        if (!editor) { [probe notice:@"请先切回微信键盘，再点击填入建议。"]; return; }
        NSString *current=RPReplyStateFingerprint([probe capture:chat][@"messages"],RPSession(chat));
        if (![current isEqual:probe.requestedFingerprint]) { [probe notice:@"上下文已变化，请换一批后再填入。"]; return; }
        if(editor.text.length) { [probe notice:@"输入框已有草稿，请先清空，避免覆盖或拼接错误。"]; return; }
        [probe writeDraft:chat editor:editor session:probe.inlineSession text:text];
    };
    self.lastResult = @"草稿：尚未测试";
    [self refreshUsage];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(backgrounded) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [self tick];
}
- (void)backgrounded {
    UINavigationController *modal=self.replyPanelModal;
    if ([modal.viewControllers.firstObject isKindOfClass:RPStylePicker.class]) [modal dismissViewControllerAnimated:NO completion:nil];
    [self restoreMessageSpace];
    self.routeSession=nil;
    self.replyBarDiagnostics=nil;
    self.routeEpoch++; [self.inlineClient cancel]; self.inlineClient=nil; self.inlineBusy=NO;
    self.inlineEnabled=NO; self.replyBar.toggle.on=NO; self.replyBar.hidden=YES;
    [self.histories removeAllObjects]; RPMediaReset(); self.inlineReplies=@[]; self.requestedFingerprint=nil; self.contextFingerprint=nil;
}
- (void)refreshUsage {
    if([NSUserDefaults.standardUserDefaults boolForKey:@"rp.useBuiltin"]) {
        [self.replyBar setUsageText:[NSString stringWithFormat:@"用量 %lu/%lu",(unsigned long)RPUsageCount(),(unsigned long)RPUsageLimit]];
    } else {
        [self.replyBar setUsageText:nil];
    }
}
- (void)tick {
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    if (self.replyPanelModal || self.consentAlert) return;
    UIWindow *window = RPWindow();
    UINavigationController *chatNavigation=self.chat.navigationController;
    if (chatNavigation.transitionCoordinator) return;
    UIViewController *top = RPTop(window.rootViewController);
    if (!top || top.transitionCoordinator) return;
    // A presented assistant may temporarily detach the underlying chat view.
    // Preserve the captured route while our modal owns navigation; check again after dismissal.
    if ([top isKindOfClass:RPAssistant.class]) { [self restoreMessageSpace]; self.replyBar.hidden=YES; return; }
    if (self.settingsGesture.view != window) {
        [self.settingsGesture.view removeGestureRecognizer:self.settingsGesture];
        self.settingsGesture = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(settings)];
        self.settingsGesture.numberOfTouchesRequired = 2;
        self.settingsGesture.numberOfTapsRequired = 3;
        self.settingsGesture.cancelsTouchesInView = NO;
        [window addGestureRecognizer:self.settingsGesture];
    }
    NSMutableArray *names = [NSMutableArray array];
    for (UIViewController *vc in RPPath(window.rootViewController)) {
        NSMutableArray *children = [NSMutableArray array];
        for (UIViewController *child in RPChildren(vc)) [children addObject:NSStringFromClass(child.class)];
        [names addObject:[NSString stringWithFormat:@"%@ [%@] → {%@}", NSStringFromClass(vc.class), RPVisible(vc) ? @"可见" : @"屏外", [children componentsJoinedByString:@", "]]];
    }
    if (![top isKindOfClass:RPSettings.class] && ![top isKindOfClass:UIAlertController.class])
        self.visiblePath = [names componentsJoinedByString:@"\n"];
    // Keep the window-level entry above nested containers. Never attach to a transient child view.
    NSUInteger candidates=0;
    UIViewController *chat = RPFindChatWithCount(window,&candidates);
    if (!chat) {
        self.replyBarDiagnostics=candidates>1 ? [NSString stringWithFormat:@"未定位：%lu 个可见聊天候选，拒绝猜测会话",(unsigned long)candidates] : @"未定位：没有可见聊天候选";
        if (self.chat && top==self.chat) return;
    }
    NSString *route = RPSession(chat);
    if (self.chat != chat || ![(self.routeSession ?: @"") isEqual:(route ?: @"")]) {
        self.routeEpoch++;
        if (self.inlineBusy) { [self.inlineClient cancel]; self.inlineClient=nil; }
        self.inlineBusy=NO;
        self.inlineEnabled=route.length && [NSUserDefaults.standardUserDefaults boolForKey:[@"rp.enabled." stringByAppendingString:route]]; self.inlineSession=route; self.replyBar.toggle.on=self.inlineEnabled; self.inlineReplies=@[];
        self.contextFingerprint=nil; self.requestedFingerprint=nil; self.lastScan=0;
        NSDictionary *cached=self.replyCache[route ?: @""];
        if(cached && [cached[@"requestConfig"] isEqual:RPConfigWithStyle(RPCloudConfig(),route)]) {
            self.inlineReplies=cached[@"replies"]; self.requestedFingerprint=cached[@"context"]; self.inlineEpoch=self.routeEpoch;
            if(cached[@"records"]) self.histories[route]=cached[@"records"];
        }
        [self.replyBar showReplies:self.inlineReplies status:@"收到新消息后自动生成，也可以点换一批。" busy:NO];
        [self.replyBar setStyleName:RPStyleName(route)];
    }
    self.routeSession = route;
    if (self.chat != chat) { self.chat = chat; self.focused = nil; self.messageSummary = nil; }
    UIViewController *modal = RPTop(window.rootViewController);
    BOOL actionSheet = [modal isKindOfClass:UIAlertController.class] && ((UIAlertController *)modal).preferredStyle==UIAlertControllerStyleActionSheet;
    BOOL pluginModal = [modal isKindOfClass:RPAssistant.class] || [modal isKindOfClass:RPSettings.class] || [modal isKindOfClass:RPMessagePreview.class] ||
        [modal.navigationController.viewControllers.firstObject isKindOfClass:RPSettings.class] || ([modal isKindOfClass:UIAlertController.class] && !actionSheet);
    [self updateInline:window modal:pluginModal];
    for (UITextView *editor in RPEditors(chat.view)) if (editor.isFirstResponder) self.focused = editor;
}
- (NSDictionary *)capture:(UIViewController *)chat { return [self capture:chat allowAutoVoice:NO]; }
- (NSDictionary *)capture:(UIViewController *)chat allowAutoVoice:(BOOL)allowAutoVoice {
    NSDictionary *snapshot=RPSnapshot(chat,allowAutoVoice);
    NSString *session=RPSession(chat);
    if (!session.length) return snapshot;
    if (!self.histories[session] && self.histories.count>=3) [self.histories removeAllObjects];
    NSArray *merged=RPMergeHistory(self.histories[session],snapshot[@"messages"],160);
    self.histories[session]=merged;
    return @{@"messages":merged,@"summary":[snapshot[@"summary"] stringByAppendingFormat:@"\n当前会话累计 %lu 条（最多160）",(unsigned long)merged.count]};
}
- (void)animateInlineToggle:(BOOL)on {
    RPReplyBar *bar=self.replyBar;
    UIWindow *window=bar.window;
    if (!window || (on && (![NSUserDefaults.standardUserDefaults boolForKey:@"rp.autoConsent"] || !RPSession(self.chat).length))) {
        [self toggleInline:on];
        return;
    }
    NSTimeInterval duration=UIAccessibilityIsReduceMotionEnabled() ? 0 : 0.24;
    [UIView transitionWithView:bar duration:duration options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionBeginFromCurrentState animations:^{
        [self toggleInline:on];
        [self reserveMessageSpaceInWindow:window stickToBottom:YES];
        [bar setNeedsLayout];
        [bar layoutIfNeeded];
    } completion:nil];
}
- (void)toggleInline:(BOOL)on {
    NSString *session=RPSession(self.chat);
    if (session.length && (!on || [NSUserDefaults.standardUserDefaults boolForKey:@"rp.autoConsent"])) [NSUserDefaults.standardUserDefaults setBool:on forKey:[@"rp.enabled." stringByAppendingString:session]];
    if (!on) { self.replyBar.toggle.on=NO; [self.inlineClient cancel]; self.inlineClient=nil; self.inlineBusy=NO; self.inlineEnabled=NO; self.inlineReplies=@[]; self.requestedFingerprint=nil; [self.replyBar showReplies:@[] status:@"收到新消息后自动生成，也可以点换一批。" busy:NO]; return; }
    if (!session.length) { self.replyBar.toggle.on=NO; [self notice:@"暂未识别当前会话，不能开启自动建议。可在上下文面板手动生成。 "]; return; }
    if (![NSUserDefaults.standardUserDefaults boolForKey:@"rp.autoConsent"]) {
        self.replyBar.toggle.on=NO;
        UIAlertController *a=[UIAlertController alertControllerWithTitle:@"开启帮我回复" message:@"开启后，插件在本机筛选当前会话已加载的文字、图片识别文字、语音转写和链接卡片，并按需发送至设置中的模型服务；启用 JEV 时也会发送至 JEV。不会自动发送微信消息；长按候选可直接发送。每次成功生成内置计1次，失败不计。" preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        __weak RPProbe *weakSelf=self;
        [a addAction:[UIAlertAction actionWithTitle:@"开启" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"rp.autoConsent"];
            RPProbe *probe=weakSelf;
            if ([session isEqualToString:RPSession(probe.chat)]) [probe animateInlineToggle:YES];
        }]];
        self.consentAlert=a;
        [RPTop(RPWindow().rootViewController) presentViewController:a animated:YES completion:nil]; return;
    }
    NSDictionary *cached=self.replyCache[session ?: @""];
    if(cached && [cached[@"requestConfig"] isEqual:RPConfigWithStyle(RPCloudConfig(),session)]) {
        self.inlineReplies=cached[@"replies"]; self.requestedFingerprint=cached[@"context"];
        if(cached[@"records"]) self.histories[session]=cached[@"records"];
        [self.replyBar showReplies:self.inlineReplies status:@"点击填入 · 长按可发送" busy:NO];
    }
    self.replyBar.toggle.on=YES;
    self.inlineEnabled=YES; self.inlineEpoch=self.routeEpoch; self.inlineConfig=RPCloudConfig(); self.inlineSession=session; self.lastScan=0;
    [self generateInline:NO];
}
- (void)restoreMessageSpace {
    if ([self.reservedList isKindOfClass:UITableView.class]) {
        UITableView *table=(UITableView *)self.reservedList;
        if(table.tableFooterView==self.footerHost) table.tableFooterView=self.originalFooter;
    }
    [self.replyBar removeFromSuperview]; self.footerHost=nil; self.originalFooter=nil; self.reservedList=nil;
}
- (BOOL)reserveMessageSpaceInWindow:(UIWindow *)window stickToBottom:(BOOL)stickToBottom {
    UIView *chatView=self.chat.view;
    CGRect chatBounds=CGRectIntersection([chatView convertRect:chatView.bounds toView:window],window.bounds);
    CGFloat chatWidth=CGRectIsNull(chatBounds) ? 0 : CGRectGetWidth(chatBounds);
    NSMutableArray *queue=[NSMutableArray arrayWithObject:chatView]; UITableView *best=nil; CGFloat area=0;
    while(queue.count) { UIView *v=queue.lastObject; [queue removeLastObject];
        if (v.hidden || v.alpha<0.01) continue;
        if ([v isKindOfClass:UITableView.class] && v.window==window && chatWidth>0) {
            CGRect visible=CGRectIntersection([v convertRect:v.bounds toView:window],chatBounds);
            if (!CGRectIsNull(visible) && CGRectGetWidth(visible)>chatWidth*0.7) {
                CGFloat size=CGRectGetWidth(visible)*CGRectGetHeight(visible);
                if (size>area) { best=(UITableView *)v; area=size; }
            }
        }
        [queue addObjectsFromArray:v.subviews];
    }
    if(!best) return self.replyBar.superview==self.footerHost && self.footerHost &&
        [self.reservedList isDescendantOfView:self.chat.view];
    if(self.reservedList==best && best.tableFooterView!=self.footerHost) { [self restoreMessageSpace]; }
    if(self.reservedList!=best) { [self restoreMessageSpace]; self.reservedList=best; self.originalFooter=best.tableFooterView; }
    CGFloat originalHeight=self.originalFooter ? self.originalFooter.bounds.size.height : 0;
    CGFloat width=MAX(0,best.bounds.size.width-16);
    CGFloat height=[self.replyBar preferredHeightForWidth:width];
    BOOL changed=!self.footerHost || fabs(self.footerHost.bounds.size.height-(originalHeight+height))>0.5 || fabs(self.footerHost.bounds.size.width-best.bounds.size.width)>0.5;
    BOOL bottom=best.contentOffset.y+best.bounds.size.height>=best.contentSize.height+best.adjustedContentInset.bottom-30;
    if(!self.footerHost) self.footerHost=[UIView new];
    // UITableView owns the footer origin in content coordinates. Preserve it on polling.
    CGRect footerFrame=self.footerHost.frame;
    footerFrame.size=CGSizeMake(best.bounds.size.width,originalHeight+height);
    self.footerHost.frame=footerFrame;
    if(self.originalFooter && self.originalFooter.superview!=self.footerHost) [self.footerHost addSubview:self.originalFooter];
    if (self.replyBar.superview!=self.footerHost) [self.footerHost addSubview:self.replyBar];
    self.replyBar.frame=CGRectMake(8,originalHeight,width,height);
    if(best.tableFooterView!=self.footerHost || changed) { best.tableFooterView=self.footerHost;
        [best layoutIfNeeded];
        if ((stickToBottom || bottom) && !best.dragging && !best.decelerating) {
            CGFloat offset=MAX(-best.adjustedContentInset.top,best.contentSize.height+best.adjustedContentInset.bottom-best.bounds.size.height);
            if (fabs(best.contentOffset.y-offset)>0.5) [best setContentOffset:CGPointMake(best.contentOffset.x,offset) animated:NO];
        }
    }
    return YES;
}
- (void)updateInline:(UIWindow *)window modal:(BOOL)modal {
    [self refreshUsage];
    UITextView *editor=RPComposer(self.chat);
    BOOL hide=!self.chat || (!editor && !self.routeSession.length) || modal;
    self.replyBar.hidden=hide;
    [self.replyBar setHasTextComposer:editor!=nil];
    if (hide) {
        if (self.chat) self.replyBarDiagnostics=modal ? @"暂停：当前页面由弹窗覆盖" : [@"隐藏：" stringByAppendingString:RPMissingComposer(self.chat,self.routeSession)];
        [self restoreMessageSpace]; return;
    }
    if (![self reserveMessageSpaceInWindow:window stickToBottom:NO]) {
        self.replyBar.hidden=YES;
        self.replyBarDiagnostics=@"未挂载：未找到可见且足够宽的 UITableView 消息列表";
        return;
    }
    CGRect barRect=[self.replyBar convertRect:self.replyBar.bounds toView:self.reservedList];
    self.replyBarDiagnostics=[NSString stringWithFormat:@"已挂载：%@ · %@ · 会话%@ · %@",self.inlineEnabled ? @"建议区" : @"开启入口",
        CGRectIntersectsRect(barRect,UIEdgeInsetsInsetRect(self.reservedList.bounds,self.reservedList.adjustedContentInset)) ? @"在列表可视区" : @"不在列表可视区，请滚到底部",self.routeSession.length ? @"已识别" : @"未识别",editor ? @"文字输入框可用" : @"无文字输入框，建议仅供查看"];
    NSDictionary *config=RPCloudConfig();
    if (self.inlineEnabled && self.inlineConfig && ![config isEqual:self.inlineConfig]) {
        [self toggleInline:NO]; self.replyBar.toggle.on=NO;
        [self.replyBar showReplies:@[] status:@"配置已改变，请重新开启" busy:NO];
    }
    NSTimeInterval now=NSDate.timeIntervalSinceReferenceDate;
    NSTimeInterval scanInterval=self.inlineEnabled && !self.inlineBusy ? 0.5 : 1;
    if (now-self.lastScan>=scanInterval) {
        self.lastScan=now;
        NSDictionary *snapshot=[self capture:self.chat allowAutoVoice:!self.inlineBusy]; self.messageSummary=snapshot[@"summary"];
        NSString *context=RPReplyStateFingerprint(snapshot[@"messages"],RPSession(self.chat));
        if (![context isEqual:self.contextFingerprint]) {
            self.contextFingerprint=context; self.contextChangedAt=now;
            if (self.inlineEnabled && !self.inlineBusy) {
                if (!context.length) {
                    self.inlineReplies=@[];
                    self.requestedFingerprint=nil;
                    [self.replyBar showReplies:@[] status:@"未读到支持消息，滚动聊天后点换一批" busy:NO];
                } else if (![context isEqual:self.requestedFingerprint]) {
                    [self.replyBar showReplies:self.inlineReplies status:@"聊天已更新，正在检查是否需要刷新建议…" busy:YES];
                } else if (self.inlineReplies.count) {
                    [self.replyBar showReplies:self.inlineReplies status:@"点击填入 · 长按可发送" busy:NO];
                }
            }
        }
    }
    if (self.inlineEnabled && !self.inlineBusy && self.contextFingerprint.length && ![self.contextFingerprint isEqual:self.requestedFingerprint] && now-self.contextChangedAt>=0.25 && now-self.lastGeneration>=1) [self generateInline:NO];
}
- (void)generateInline:(BOOL)manual {
    if (!self.inlineEnabled || self.inlineBusy) return;
    UIViewController *chat=self.chat; NSString *session=RPSession(chat);
    if (!session.length || ![session isEqual:self.inlineSession]) return;
    NSTimeInterval started=NSProcessInfo.processInfo.systemUptime;
    NSArray *records=[self capture:chat][@"messages"];
    NSString *fingerprint=RPReplyStateFingerprint(records,session);
    if (!fingerprint.length) { self.inlineReplies=@[]; [self.replyBar showReplies:@[] status:@"未读到支持消息，滚动聊天后点换一批" busy:NO]; return; }
    if (!manual && [fingerprint isEqual:self.requestedFingerprint]) return;
    NSDictionary *latest=records.lastObject;
    if (!manual && !RPIsIncomingMessage(latest,session)) {
        self.requestedFingerprint=fingerprint;
        self.inlineReplies=@[];
        [self.replyBar showReplies:@[] status:@"等待对方新消息，或点换一批" busy:NO]; return;
    }
    NSTimeInterval tokenizerDuration;
    NSString *conversation=RPTimedReplyContext(records,session,&tokenizerDuration);
    NSDictionary *config=RPCloudConfig();
    NSDictionary *requestConfig=RPConfigWithStyle(config,session);
    NSDictionary *cached=self.replyCache[session];
    NSArray *cachedRecords=cached[@"records"];
    BOOL sameInput=[requestConfig isEqual:cached[@"requestConfig"]] && RPReplyInputMatches(cachedRecords.lastObject,cached[@"outgoing"],latest,conversation);
    if (!manual && self.inlineReplies.count && sameInput && [self.inlineReplies isEqual:cached[@"replies"]]) {
        self.requestedFingerprint=fingerprint; self.contextFingerprint=fingerprint; self.inlineEpoch=self.routeEpoch;
        NSMutableDictionary *updated=[cached mutableCopy];
        updated[@"context"]=fingerprint; updated[@"records"]=records;
        self.replyCache[session]=updated;
        [self.replyBar showReplies:self.inlineReplies status:@"已沿用建议，发送上下文未变。" busy:NO];
        return;
    }
    BOOL matchesPrevious=[fingerprint isEqual:cached[@"context"]] && [requestConfig isEqual:cached[@"requestConfig"]];
    NSArray *visibleReplies=manual && matchesPrevious && [self.inlineReplies isEqual:cached[@"replies"]] ? self.inlineReplies : @[];
    self.requestedFingerprint=fingerprint; self.contextFingerprint=fingerprint;
    self.lastGeneration=NSDate.timeIntervalSinceReferenceDate; self.inlineEpoch=self.routeEpoch;
    NSUInteger epoch=self.routeEpoch; self.inlineBusy=YES; self.inlineReplies=@[];
    [self.replyBar showReplies:visibleReplies status:@"正在参考当前会话和所选风格。" busy:YES];
    self.inlineConfig=config;
    NSURL *endpoint=RPGenerationURL(requestConfig[@"genBase"],[requestConfig[@"responses"] boolValue]);
    BOOL reuseSession=[endpoint.host isEqualToString:@"maas-api.antdigital.com"] || [endpoint.host isEqualToString:@"api.qnaigc.com"];
    BOOL reusedClient=reuseSession && [self.inlineClient updateReplyStyleForConfig:requestConfig];
    if (!reusedClient) {
        [self.inlineClient cancel];
        self.inlineClient=[[RPJevClient alloc] initWithConfig:requestConfig];
    }
    __weak RPJevClient *weakClient=self.inlineClient;
    __weak RPProbe *weakSelf=self;
    [self.inlineClient analyze:conversation completion:^(NSArray *replies, NSString *status) {
        RPProbe *probe=weakSelf;
        RPJevClient *client=weakClient;
        if (!probe || !client || probe.inlineClient!=client || !probe.inlineEnabled || !RPBoundSessionMatches(session,RPSession(probe.chat),epoch,probe.routeEpoch)) return;
        NSTimeInterval totalDuration=NSProcessInfo.processInfo.systemUptime-started;
        NSString *tokenizerTiming=tokenizerDuration>=0 ? [NSString stringWithFormat:@"%.1f ms",tokenizerDuration*1000] : @"未运行（无需分词）";
        NSString *apiTiming=client.apiDuration ? [NSString stringWithFormat:@"%.1f ms",client.apiDuration.doubleValue*1000] : @"未发起请求";
        probe.generationTiming=[NSString stringWithFormat:@"最近一次生成（%@）\n服务：%@ · 模型：%@ · JEV：%@\n客户端网络会话：%@\n本地选段：%lu/%lu 条 · %lu 字符（UTF-16）\nApple NLTokenizer 耗时：%@\n接口累计耗时：%@\n总耗时：%.1f ms\n%@",
            replies.count ? @"成功" : @"失败",endpoint.host ?: @"未配置",config[@"genModel"] ?: @"未配置",[config[@"judgeEnabled"] boolValue] ? @"开" : @"关",
            reusedClient ? @"沿用" : @"新建",(unsigned long)[conversation componentsSeparatedByString:@"\n"].count,
            (unsigned long)records.count,(unsigned long)conversation.length,tokenizerTiming,apiTiming,totalDuration*1000,client.generationDiagnostics ?: @"无生成请求记录"];
        NSArray *currentRecords=[probe capture:probe.chat][@"messages"];
        NSString *currentFingerprint=RPReplyStateFingerprint(currentRecords,session);
        BOOL sameContext=[currentFingerprint isEqual:fingerprint];
        NSDictionary *currentLatest=currentRecords.lastObject;
        BOOL sameLatest=RPReplyInputMatches(latest,conversation,currentLatest,conversation);
        BOOL compatibleContext=sameLatest && (sameContext || (replies.count && [conversation isEqual:RPReplyContext(currentRecords,session)]));
        BOOL sameConfig=[requestConfig isEqual:RPConfigWithStyle(RPCloudConfig(),session)];
        probe.inlineBusy=NO;
        if (!reuseSession) { [probe.inlineClient cancel]; probe.inlineClient=nil; }
        [probe refreshUsage];
        if (!compatibleContext || !sameConfig) {
            if (!sameLatest) probe.requestedFingerprint=nil;
            probe.contextFingerprint=currentFingerprint;
            probe.contextChangedAt=NSDate.timeIntervalSinceReferenceDate;
            probe.generationTiming=[probe.generationTiming stringByAppendingString:@"\n未展示：等待期间聊天或配置有变化"];
            [probe.replyBar showReplies:@[] status:sameConfig ? @"聊天已更新，已跳过旧建议。" : @"配置已更新，请按当前设置重新生成。" busy:NO];
            return;
        }
        if (replies.count) {
            probe.requestedFingerprint=currentFingerprint;
            probe.contextFingerprint=currentFingerprint;
            probe.inlineReplies=replies;
            if(probe.replyCache.count>=20 && !probe.replyCache[session]) [probe.replyCache removeAllObjects];
            probe.replyCache[session]=@{@"replies":replies,@"context":currentFingerprint,@"outgoing":conversation,@"requestConfig":requestConfig,@"records":currentRecords};
        }
        if (replies.count) [probe.replyBar showReplies:replies status:status busy:NO];
        else if (visibleReplies.count) {
            probe.inlineReplies=visibleReplies;
            [probe.replyBar showRefreshFailureKeepingReplies:visibleReplies];
        }
        else [probe.replyBar showGenerationFailure:status];
    }];
}
- (void)chooseStyle {
    UIViewController *chat=self.chat;
    NSString *session=RPSession(chat);
    if (!self.inlineEnabled || self.inlineBusy || !session.length || self.replyPanelModal || !chat.view.window || chat.presentedViewController) return;
    NSUInteger epoch=self.routeEpoch;
    RPStylePicker *picker=[[RPStylePicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
    picker.groups=RPStyleGroups();
    picker.selectedStyle=RPStyleName(session);
    __weak RPProbe *weakSelf=self;
    picker.onSelect=^(NSString *name) {
        RPProbe *probe=weakSelf;
        if (!probe || !RPBoundSessionMatches(session,RPSession(probe.chat),epoch,probe.routeEpoch)) return;
        if ([name isEqualToString:RPStyleName(session)]) return;
        [NSUserDefaults.standardUserDefaults setObject:name forKey:[@"rp.style." stringByAppendingString:session]];
        [probe.replyBar setStyleName:name];
        probe.inlineReplies=@[];
        [probe.replyBar showReplies:@[] status:@"已切换回复风格，点「换一批」生成新建议。" busy:NO];
    };
    UINavigationController *sheet=[[UINavigationController alloc] initWithRootViewController:picker];
    sheet.modalPresentationStyle=UIModalPresentationFormSheet;
    self.replyPanelModal=sheet;
    [chat presentViewController:sheet animated:YES completion:nil];
}
- (void)sendSuggestion:(NSString *)text {
    UIViewController *chat=self.chat; UITextView *editor=RPComposer(chat); NSString *session=RPSession(chat); NSUInteger epoch=self.routeEpoch;
    if (!self.inlineEnabled || !RPBoundSessionMatches(self.inlineSession,session,self.inlineEpoch,epoch)) return;
    if (!editor) { [self notice:@"请先切回微信键盘，再长按发送建议。"]; return; }
    if (![self canFill:chat editor:editor session:session]) return;
    if(editor.text.length) { [self notice:@"已有草稿，请先处理后再发送建议。"]; return; }
    NSString *context=RPReplyStateFingerprint([self capture:chat][@"messages"],session);
    if(![context isEqual:self.requestedFingerprint]) { [self notice:@"聊天已更新，请换一批后再发送。"]; return; }
    BOOL wasFocused=editor.isFirstResponder;
    [self writeDraft:chat editor:editor session:session text:text];
    __weak RPProbe *weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,150*NSEC_PER_MSEC),dispatch_get_main_queue(), ^{
        RPProbe *p=weakSelf;
        if(!p || p.routeEpoch!=epoch || ![p canFill:chat editor:editor session:session] || ![editor.text isEqual:text]) return;
        NSMutableArray *queue=[NSMutableArray arrayWithObject:chat.view]; NSMutableArray *matches=[NSMutableArray array];
        while(queue.count) { UIView *v=queue.lastObject; [queue removeLastObject];
            if(v==p.replyBar) continue;
            if([v isKindOfClass:UIButton.class] && !v.hidden && v.alpha>0.1 && v.window && ((UIButton *)v).enabled) {
                UIButton *button=(UIButton *)v;
                if([button.currentTitle isEqual:@"发送"] || [button.accessibilityLabel isEqual:@"发送"]) [matches addObject:button];
            } [queue addObjectsFromArray:v.subviews];
        }
        if(matches.count==1) { [(UIButton *)matches.firstObject sendActionsForControlEvents:UIControlEventTouchUpInside]; [p.replyBar showReplies:@[] status:@"已触发微信发送，请核对发送结果" busy:NO]; p.inlineReplies=@[]; }
        else if (matches.count==0 && editor.returnKeyType==UIReturnKeySend &&
                 [editor.delegate respondsToSelector:@selector(textView:shouldChangeTextInRange:replacementText:)]) {
            // Invoke the same delegate event as the keyboard Return key. Never insert a newline
            // ourselves and never try a second send path after handing this event to WeChat.
            id<UITextViewDelegate> delegate=editor.delegate;
            BOOL allowsNewline=[delegate textView:editor shouldChangeTextInRange:NSMakeRange(editor.text.length,0) replacementText:@"\n"];
            p.inlineReplies=@[];
            [p.replyBar showReplies:@[] status:allowsNewline ? @"微信未接管发送键，草稿已保留，请手动发送" : @"已交给微信发送键处理，请核对消息是否发出" busy:NO];
        }
        else [p notice:@"已填入草稿；未识别微信发送控件或发送键，请手动发送。可导出诊断进一步适配。"];
        if(!wasFocused && p.routeEpoch==epoch) [editor resignFirstResponder];
    });
}
- (void)presentSettingsForUnlock:(BOOL)unlock {
    if (self.replyPanelModal) return;
    UIViewController *presenter = RPTop(RPWindow().rootViewController);
    if (!presenter || [presenter isKindOfClass:RPAssistant.class] || [presenter isKindOfClass:UIAlertController.class] || [presenter isKindOfClass:RPSettings.class] ||
        [presenter.navigationController.viewControllers.firstObject isKindOfClass:RPSettings.class]) return;
    RPSettings *settings = [[RPSettings alloc] initWithStyle:UITableViewStyleInsetGrouped];
    settings.edgesForExtendedLayout=UIRectEdgeNone;
    settings.session=RPSession(self.chat);
    settings.diagnostics = [self report];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:settings];
    if(unlock) {
        [settings loadViewIfNeeded];
        settings.sourceChoice.selectedSegmentIndex=1;
        [settings.tableView reloadData];
    }
    UINavigationBarAppearance *appearance=[UINavigationBarAppearance new];
    [appearance configureWithOpaqueBackground];
    appearance.backgroundColor=UIColor.systemGroupedBackgroundColor;
    nav.navigationBar.standardAppearance=appearance;
    nav.navigationBar.scrollEdgeAppearance=appearance;
    nav.navigationBar.translucent=NO;
    nav.modalPresentationStyle=UIModalPresentationFullScreen;
    if(unlock) settings.title=@"解锁畅聊 · 自定义服务";
    self.replyPanelModal=nav;
    [presenter presentViewController:nav animated:YES completion:nil];
}
- (void)settings { [self presentSettingsForUnlock:NO]; }
- (void)unlockChat { [self presentSettingsForUnlock:YES]; }

- (NSString *)report {
    NSString *session = RPSession(self.chat);
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    NSMutableArray *loaded=[NSMutableArray array];
    for(uint32_t i=0;i<_dyld_image_count();i++) {
        const char *name=_dyld_get_image_name(i);
        NSString *file=name ? [[NSString stringWithUTF8String:name] lastPathComponent] : @"";
        NSString *normalized=file.lowercaseString;
        if ([normalized containsString:@"xqreplyprobe"] || [normalized containsString:@"wechatreplyprobe"]) [loaded addObject:file];
    }
    UITextView *composer=RPComposer(self.chat);
    NSString *sending=[NSString stringWithFormat:@"加载的插件文件：%@\n发送适配：returnKeyType=%ld；delegate=%@；支持换行事件=%@",
        [loaded componentsJoinedByString:@", "],(long)composer.returnKeyType,NSStringFromClass([composer.delegate class]),
        [composer.delegate respondsToSelector:@selector(textView:shouldChangeTextInRange:replacementText:)] ? @"是" : @"否"];

    NSMutableArray *classes = [NSMutableArray array];
    for (UITextView *view in RPEditors(self.chat.view)) [classes addObject:NSStringFromClass(view.class)];
    return [NSString stringWithFormat:@"建议栏：%@\n消息读取 %@\n页面路径 %@\n插件 %@：已加载\niOS %@\n微信 %@ (%@)\n聊天页 %@\n会话 %@\n可见编辑器 %@\n焦点编辑器 %@\n%@\n%@\n%@",
        self.replyBarDiagnostics ?: @"尚未检查",
        self.messageSummary ?: @"尚未测试", self.visiblePath ?: @"尚未识别", RPVersion, UIDevice.currentDevice.systemVersion, info[@"CFBundleShortVersionString"] ?: @"?",
        info[@"CFBundleVersion"] ?: @"?", NSStringFromClass(self.chat.class),
        session.length ? @"已识别（标识仅在此面板单独查看）" : @"未识别；手动草稿使用当前页面输入框",
        classes.count ? [classes componentsJoinedByString:@", "] : @"无",
        self.focused ? NSStringFromClass(self.focused.class) : @"无，请先点击微信输入框", self.lastResult, sending, self.generationTiming ?: @"生成耗时：尚无记录"];
}
- (void)open {
    UIViewController *top = RPTop(RPWindow().rootViewController);
    if ([top isKindOfClass:RPAssistant.class] || [top isKindOfClass:RPMessagePreview.class] || [top isKindOfClass:UIAlertController.class] || [top isKindOfClass:RPSettings.class] ||
        [top.navigationController.viewControllers.firstObject isKindOfClass:RPSettings.class]) return;
    UIViewController *chat = RPFindChat(RPWindow());
    if (!chat) { [self settings]; return; }
    self.chat = chat;
    [self assistant:chat];
}
- (void)assistant:(UIViewController *)chat {
    if (chat.presentedViewController) return;
    NSString *session = RPSession(chat);
    NSDictionary *snapshot = [self capture:chat]; self.messageSummary = snapshot[@"summary"];
    NSString *conversation=RPReplyContext(snapshot[@"messages"],session);
    RPAssistant *assistant = [[RPAssistant alloc] initWithStyle:UITableViewStyleInsetGrouped];
    assistant.conversation = conversation;
    assistant.session = session;
    assistant.status = conversation.length ? @"请核对上下文和发言人，必要时修改，再点生成建议。" : @"未读到聊天文字，可以手动输入对方消息后生成。";
    if (!session.length) assistant.status = [assistant.status stringByAppendingString:@" 会话标识未知，本次候选仅提供复制。"];
    if (![(self.routeSession ?: @"") isEqual:(session ?: @"")]) self.routeEpoch++;
    self.routeSession = session;
    NSUInteger epoch = self.routeEpoch;
    __weak RPProbe *weakSelf = self;
    __weak UIViewController *weakChat = chat;
    __weak UITextView *weakEditor = RPComposer(chat);
    assistant.onSelect = ^(NSString *reply) {
        RPProbe *probe = weakSelf; UIViewController *expected = weakChat; UITextView *editor = weakEditor;
        if (!probe) return;
        if (!RPBoundSessionMatches(session,RPSession(expected),epoch,probe.routeEpoch) || UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
            ![probe canFill:expected editor:editor session:session]) {
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"本次不自动回填" message:@"会话标识未知、页面已变化或输入框已变化。可复制候选后手动粘贴。" preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"复制候选" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { UIPasteboard.generalPasteboard.string = reply; }]];
            [alert addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
            UIViewController *presenter = RPTop(RPWindow().rootViewController);
            if (presenter && ![presenter isKindOfClass:UIAlertController.class]) [presenter presentViewController:alert animated:YES completion:nil];
            return;
        }
        [probe writeDraft:expected editor:editor session:session text:reply];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:assistant];
    nav.modalInPresentation = YES;
    [chat presentViewController:nav animated:YES completion:nil];
}
- (void)readMessages {
    if (self.replyPanelModal) return;
    UIViewController *top = RPTop(RPWindow().rootViewController);
    if ([top isKindOfClass:UIAlertController.class] || top.navigationController.presentingViewController) return;
    UIViewController *chat = RPFindChat(RPWindow());
    if (!chat || chat.presentedViewController) return;
    NSString *session = RPSession(chat);
    NSDictionary *snapshot = [self capture:chat];
    self.messageSummary = snapshot[@"summary"];
    NSString *outgoing=RPReplyContext(snapshot[@"messages"],session);
    NSMutableString *preview = [NSMutableString stringWithFormat:@"【本次将发送】\n按当前聊天内容预览；生成前消息若有变化，会重新筛选。\n\n%@\n\n【本机已读取的消息】\n会话标识：%@\n当前会话已加载并累积的支持消息，最多160条；不是完整历史。退出后台清空。\n%@\n\n", outgoing.length ? outgoing : @"暂无可用上下文",session ?: @"未识别",snapshot[@"summary"]];
    NSDateFormatter *format = [NSDateFormatter new]; format.dateFormat = @"MM-dd HH:mm:ss";
    for (NSDictionary *record in snapshot[@"messages"]) {
        if (!RPMessageHasContext(record)) continue;
        NSString *role = @"角色未知";
        BOOL group = [session hasSuffix:@"@chatroom"];
        if (session.length) role = [record[@"from"] isEqual:session] ? @"对方" : @"我";
        if (group && [record[@"from"] isEqual:session]) role = [NSString stringWithFormat:@"群成员 %@", [record[@"sender"] length] ? record[@"sender"] : @"未知"];
        NSString *stamp = [record[@"time"] unsignedLongLongValue] ? [format stringFromDate:[NSDate dateWithTimeIntervalSince1970:[record[@"time"] doubleValue]]] : @"时间未知";
        [preview appendFormat:@"[%@] %@\n%@\n\n",stamp,role,record[@"text"]];
    }
    if (![snapshot[@"messages"] count]) [preview appendString:@"尚未读取到文字消息。请关闭预览，在聊天中上下滚动加载消息后重试；如仍为空，请从设置导出诊断。"];
    RPMessagePreview *vc = [RPMessagePreview new]; vc.previewText = preview;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    self.replyPanelModal=nav;
    [chat presentViewController:nav animated:YES completion:nil];
}
- (void)notice:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"验证结果" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self.chat presentViewController:alert animated:YES completion:nil];
}
- (BOOL)canFill:(UIViewController *)expected editor:(UITextView *)editor session:(NSString *)session {
    if (!expected || !editor || self.chat != expected || !RPVisible(expected) ||
        RPFindChat(expected.view.window) != expected ||
        RPComposer(expected) != editor || !RPEditor(editor, expected.view) ||
        expected.presentedViewController || expected.navigationController.presentedViewController) return NO;
    UIViewController *top = RPTop(expected.view.window.rootViewController);
    if ([top isKindOfClass:RPAssistant.class] || [top isKindOfClass:RPMessagePreview.class] || [top isKindOfClass:UIAlertController.class] || [top isKindOfClass:RPSettings.class] ||
        [top.navigationController.viewControllers.firstObject isKindOfClass:RPSettings.class]) return NO;
    NSString *current = RPSession(expected);
    return session.length ? [session isEqualToString:current] : !current.length;
}
- (void)writeDraft:(UIViewController *)expected editor:(UITextView *)editor session:(NSString *)session text:(NSString *)sample {
    if (![self canFill:expected editor:editor session:session]) {
        self.lastResult = @"草稿：已阻止，确认后页面或输入框发生变化";
        [self notice:self.lastResult]; return;
    }
    self.focused = editor;
    NSString *before = editor.text ?: @"";
    if (![editor becomeFirstResponder]) { self.lastResult = @"草稿：输入框无法获取焦点"; [self notice:self.lastResult]; return; }
    editor.selectedRange = NSMakeRange(before.length, 0);
    [editor insertText:sample];
    BOOL matches = [editor.text isEqualToString:[before stringByAppendingString:sample]];
    self.lastResult = matches ? @"草稿：文本回读一致；请检查是否可编辑、发送按钮及切换会话后的保留情况" : @"草稿：回读不一致，请检查输入框并导出诊断";
    os_log(OS_LOG_DEFAULT, "XQReplyProbe draft readback: %{public}s", matches ? "matched" : "mismatch");
    if (!matches) { [self notice:self.lastResult]; return; }
    UILabel *toast = [UILabel new];
    toast.text = @"已填入草稿";
    toast.textAlignment = NSTextAlignmentCenter;
    toast.textColor = UIColor.whiteColor;
    toast.backgroundColor = [UIColor colorWithWhite:0.15 alpha:0.9];
    toast.layer.cornerRadius = 10; toast.clipsToBounds = YES;
    UIWindow *window = expected.view.window;
    toast.frame = CGRectMake((window.bounds.size.width - 150) / 2, window.safeAreaInsets.top + 65, 150, 38);
    toast.userInteractionEnabled = NO;
    [window addSubview:toast];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [toast removeFromSuperview]; });
}

@end

__attribute__((constructor)) static void RPInitialize(void) {
    @autoreleasepool {
        dispatch_async(dispatch_get_main_queue(), ^{
            Class chatClass=NSClassFromString(@"BaseMsgContentViewController");
            if (![chatClass isSubclassOfClass:UIViewController.class] || !NSClassFromString(@"CMessageWrap")) {
                os_log_info(OS_LOG_DEFAULT, "XQReplyProbe %{public}@ skipped: WeChat runtime not recognized", RPVersion);
                return;
            }
            os_log(OS_LOG_DEFAULT, "XQReplyProbe %{public}@ constructor loaded", RPVersion);
            static RPProbe *probe;
            probe = [RPProbe new];
            [probe start];
        });
    }
}
