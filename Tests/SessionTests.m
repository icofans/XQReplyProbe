#import <Foundation/Foundation.h>
#import <objc/runtime.h>
static id RPValue(id object, NSString *key) { @try { return [object valueForKey:key]; } @catch (__unused NSException *e) { return nil; } }
@interface UIViewController : NSObject
@property(nonatomic,strong) id contact;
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

static void check(BOOL pass, NSString *label) { if (!pass) { NSLog(@"FAIL %@", label); exit(1); } NSLog(@"PASS %@",label); }
int main(void) { @autoreleasepool {
 UIViewController *vc=[UIViewController new];
 vc.contact=@{@"m_nsUsrName":@"alice"};
 check([RPSession(vc) isEqual:@"alice"],@"GetContact resolves session");
 vc.m_contact=@{@"m_nsUsrName":@"stale"};
 check([RPSession(vc) isEqual:@"alice"],@"contact getter takes priority over stale ivar");
 check(RPObjectGetter(vc,@"scalar")==nil,@"scalar getter rejected");
 check(RPObjectGetter(vc,@"withArg:")==nil,@"argument method rejected");
 check(RPObjectGetter(vc,@"missing")==nil,@"missing getter safe");
 vc.contact=nil; vc.m_contact=nil; vc.m_nsUsrName=@"bob";
 check([RPSession(vc) isEqual:@"bob"],@"legacy field fallback works");
 vc.m_contact=@{@"m_nsUsrName":@"alice"};
 check(RPSession(vc)==nil,@"conflicting fallback fields fail closed");
 check(RPSession(nil)==nil,@"missing chat safe");
} return 0; }
