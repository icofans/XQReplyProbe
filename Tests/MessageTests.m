#import <Foundation/Foundation.h>
#import <objc/runtime.h>
static id RPValue(id object, NSString *key) { @try { return [object valueForKey:key]; } @catch (__unused NSException *e) { return nil; } }
@interface UIViewController : NSObject
@property(nonatomic,strong) id contact;
@property(nonatomic,strong) id m_arrMsgList;
@property(nonatomic,strong) id view;
@property(nonatomic) BOOL isViewLoaded;
@property(nonatomic,strong) id m_contact;
@property(nonatomic,copy) NSString *m_nsUsrName;
- (id)GetContact;
- (int)scalar;
- (id)withArg:(id)value;
@end
@implementation UIViewController
- (id)GetContact { return self.contact; }
- (int)scalar { return 42; }
- (id)withArg:(id)value { return value; }
@end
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


@interface UIView : NSObject
@property(nonatomic,strong) NSArray *subviews;
@end
@implementation UIView
@end
@interface TestMessageWrap : NSObject
@property(nonatomic,strong) NSNumber *m_uiMessageType;
@property(nonatomic,copy) NSString *m_nsContent;
@property(nonatomic,copy) NSString *m_nsFromUsr;
@property(nonatomic,copy) NSString *m_nsToUsr;
@property(nonatomic,strong) NSNumber *m_uiCreateTime;
@property(nonatomic,strong) NSNumber *m_uiMesLocalID;
@end
@implementation TestMessageWrap
@end
static NSDictionary *RPSnapshot(UIViewController *chat) {
    if (!chat) return @{@"messages":@[], @"summary":@"未找到聊天页面"};
    NSMutableArray *queue = [NSMutableArray arrayWithObject:@{@"object":chat, @"depth":@0}];
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSMutableDictionary<NSString *, NSDictionary *> *records = [NSMutableDictionary dictionary];
    NSMutableSet *sources = [NSMutableSet set];
    NSUInteger visited = 0;
    while (queue.count && visited++ < 1800) {
        NSDictionary *entry = queue.firstObject; [queue removeObjectAtIndex:0];
        id object = entry[@"object"]; NSUInteger depth = [entry[@"depth"] unsignedIntegerValue];
        if ([seen containsObject:object]) continue;
        [seen addObject:object];
        if ([NSStringFromClass([object class]) containsString:@"MessageWrap"]) {
            id type = RPValue(object, @"m_uiMessageType");
            NSString *text = RPString(object, @"m_nsContent");
            NSString *from = RPString(object, @"m_nsFromUsr");
            NSString *to = RPString(object, @"m_nsToUsr");
            if ([type respondsToSelector:@selector(integerValue)] && [type integerValue] == 1 && text.length && from.length && to.length) {
                id time = RPValue(object, @"m_uiCreateTime");
                id local = RPValue(object, @"m_uiMesLocalID");
                id server = RPValue(object, @"m_n64MesSvrID");
                unsigned long long stamp = [time respondsToSelector:@selector(unsignedLongLongValue)] ? [time unsignedLongLongValue] : 0;
                NSString *key = [NSString stringWithFormat:@"%@|%@|%@|%@|%@|%@", from,to,time ?: @0,local ?: @0,server ?: @0,text];
                records[key] = @{@"text":text, @"from":from, @"to":to,
                    @"sender":RPString(object,@"m_nsRealChatUsr") ?: @"",
                    @"time":@(stamp), @"order":@(visited)};
            }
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
            for (NSString *key in @[@"m_arrMsgList", @"m_arrMessage", @"m_arrMessages", @"m_messageList", @"m_messages", @"m_arrMessageNodeData", @"m_arrMessageNodeViewModel", @"m_tableView", @"m_viewModel", @"viewModel", @"m_tableViewModel", @"m_chatViewModel", @"m_messageWrap", @"messageWrap", @"m_msgWrap", @"m_msg", @"m_message"]) {
                id value = RPValue(object,key);
                if (value && value != object && ![value isKindOfClass:NSString.class] && ![value isKindOfClass:NSNumber.class]) {
                    [children addObject:value]; [sources addObject:[NSString stringWithFormat:@"%@.%@",NSStringFromClass([object class]),key]];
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
    NSString *session = RPSession(chat);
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
    if (messages.count > 30) [messages removeObjectsInRange:NSMakeRange(0,messages.count-30)];
    return @{@"messages":messages, @"summary":[NSString stringWithFormat:@"检查对象 %lu；文字消息 %lu；排除其他会话 %lu；%@\n探测路径：%@",
        (unsigned long)visited,(unsigned long)messages.count,(unsigned long)excluded,
        session.length ? @"已按会话标识过滤" : @"会话未知，仅按当前页面归属读取，角色可能未知",
        [[sources.allObjects sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@", "]]};
}

static void check(BOOL pass, NSString *label) { if (!pass) { NSLog(@"FAIL %@", label); exit(1); } NSLog(@"PASS %@",label); }
static TestMessageWrap *message(NSString *from, NSString *text, int time, int type) {
 TestMessageWrap *w=[TestMessageWrap new]; w.m_nsFromUsr=from; w.m_nsToUsr=@"me";
 w.m_nsContent=text; w.m_uiMessageType=@(type); w.m_uiCreateTime=@(time); w.m_uiMesLocalID=@(time); return w;
}
int main(void) { @autoreleasepool {
 UIViewController *vc=[UIViewController new]; vc.contact=@{@"m_nsUsrName":@"alice"};
 TestMessageWrap *first=message(@"alice",@"first",1,1);
 vc.m_arrMsgList=@[message(@"alice",@"second",2,1),first,first,message(@"bob",@"other chat",3,1),message(@"alice",@"image",4,3)];
 NSDictionary *result=RPSnapshot(vc); NSArray *messages=result[@"messages"];
 check(messages.count==2,@"deduplicate and exclude other sessions and non-text");
 check([messages[0][@"text"] isEqual:@"first"],@"chronological ordering");
 NSMutableArray *many=[NSMutableArray array];
 for(int i=0;i<40;i++) [many addObject:message(@"alice",@"text",i+1,1)];
 vc.m_arrMsgList=many; messages=RPSnapshot(vc)[@"messages"];
 check(messages.count==30 && [messages[0][@"time"] intValue]==11,@"keep most recent 30");
 vc.m_arrMsgList=@[]; check([RPSnapshot(vc)[@"messages"] count]==0,@"empty list is safe");
 check([RPSnapshot(nil)[@"messages"] count]==0,@"missing chat is safe");
} return 0; }
