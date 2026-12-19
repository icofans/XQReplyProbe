// Exercises the production traversal functions against a mock controller graph.
// UIKit visibility and session extraction are mocked; this is not a WeChat runtime test.
#import <Foundation/Foundation.h>
@interface UIViewController : NSObject
@property(nonatomic,strong) NSArray *childViewControllers;
@property(nonatomic,strong) UIViewController *presentedViewController;
@property(nonatomic,weak) UIViewController *parentViewController;
@property(nonatomic) BOOL isBeingDismissed;
@property(nonatomic) BOOL visible;
@property(nonatomic) BOOL chat;
@property(nonatomic) BOOL empty;
@property(nonatomic,copy) NSString *session;
@property(nonatomic,strong) id view;
@end
@implementation UIViewController
- (instancetype)init { if ((self=[super init])) { _childViewControllers=@[]; _visible=YES; } return self; }
@end
@interface UINavigationController : UIViewController
@property(nonatomic,strong) UIViewController *visibleViewController;
@end
@implementation UINavigationController
@end
@interface UITabBarController : UIViewController
@property(nonatomic,strong) UIViewController *selectedViewController;
@end
@implementation UITabBarController
@end
@interface UIWindow : NSObject
@property(nonatomic,strong) UIViewController *rootViewController;
@end
@implementation UIWindow
@end
static BOOL RPVisible(UIViewController *v) { return v.visible; }
static BOOL RPEmpty(UIViewController *v) { return v.empty; }
static BOOL RPChat(UIViewController *v) { return v.chat; }
static NSString *RPSession(UIViewController *v) { return v.session; }
static NSArray *RPEditors(id view) { return view ? @[view] : @[]; }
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
static UIViewController *RPFindChat(UIWindow *window) {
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
    return candidates.count == 1 ? candidates.firstObject : nil;
}

static void Check(BOOL condition, NSString *name) {
    if (!condition) { NSLog(@"FAIL: %@", name); exit(1); }
    NSLog(@"PASS: %@", name);
}
int main(void) { @autoreleasepool {
    UIWindow *window=[UIWindow new];
    UIViewController *split=[UIViewController new]; window.rootViewController=split;
    UIViewController *chat=[UIViewController new]; chat.chat=YES;
    UIViewController *empty=[UIViewController new]; empty.empty=YES;
    UINavigationController *primary=[UINavigationController new]; primary.visibleViewController=chat;
    UINavigationController *secondary=[UINavigationController new]; secondary.visibleViewController=empty;
    split.childViewControllers=@[primary,secondary];
    Check(RPFindChat(window)==chat,@"split empty secondary does not hide primary chat");
    split.childViewControllers=@[secondary,primary];
    Check(RPFindChat(window)==chat,@"split child order does not change chat selection");
    chat.visible=NO;
    Check(RPFindChat(window)==nil,@"offscreen retained chat is rejected"); chat.visible=YES;
    UIViewController *other=[UIViewController new]; other.chat=YES;
    split.childViewControllers=@[chat,other];
    Check(RPFindChat(window)==nil,@"two visible chats fail closed");
    split.childViewControllers=@[chat]; chat.childViewControllers=@[other]; other.parentViewController=chat;
    Check(RPFindChat(window)==other,@"nested candidates resolve to deepest chat");
    chat.childViewControllers=@[]; other.parentViewController=nil;
    UIViewController *unknown=[UIViewController new]; unknown.session=@"one"; unknown.view=[NSObject new];
    split.childViewControllers=@[unknown];
    Check(RPFindChat(window)==unknown,@"unknown class requires session and editor");
    unknown.session=nil;
    Check(RPFindChat(window)==nil,@"editor without session is rejected");
    primary.childViewControllers=@[chat,other]; primary.visibleViewController=chat;
    split.childViewControllers=@[primary];
    Check(RPFindChat(window)==chat,@"inactive navigation stack chat is excluded");
    split.childViewControllers=@[split];
    Check(RPPath(split).count==1,@"cycle terminates"); split.childViewControllers=@[];
    Check(RPFindChat(nil)==nil,@"missing window is safe");
    NSLog(@"10 graph regression checks passed");
} return 0; }
