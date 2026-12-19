#import <Foundation/Foundation.h>
#import <objc/runtime.h>
@interface UITextView : NSObject
@property(nonatomic) BOOL isFirstResponder;
@end
@implementation UITextView
@end
@interface MMTextView : UITextView
@end
@implementation MMTextView
@end
@interface UIViewController : NSObject
@property(nonatomic,strong) NSArray *view;
@end
@implementation UIViewController
@end
static NSArray *RPEditors(NSArray *view) { return view ?: @[]; }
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


static void check(BOOL value, NSString *name) { if (!value) { NSLog(@"FAIL %@",name); exit(1); } NSLog(@"PASS %@",name); }
int main(void) { @autoreleasepool {
 UIViewController *chat=[UIViewController new];
 MMTextView *composer=[MMTextView new];
 UITextView *other=[UITextView new];
 chat.view=@[composer]; check(RPComposer(chat)==composer,@"unfocused MMTextView is selected");
 chat.view=@[other,composer]; check(RPComposer(chat)==composer,@"unique WeChat editor preferred");
 MMTextView *second=[MMTextView new];
 chat.view=@[composer,second]; check(RPComposer(chat)==nil,@"ambiguous WeChat editors rejected");
 second.isFirstResponder=YES; check(RPComposer(chat)==second,@"focused editor selected");
 chat.view=@[]; check(RPComposer(chat)==nil,@"missing editor rejected");
 check(RPComposer(nil)==nil,@"missing controller rejected");
} return 0; }
