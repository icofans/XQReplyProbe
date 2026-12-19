#import <UIKit/UIKit.h>
@interface RPReplyBar : UIView
@property(nonatomic,strong) UISwitch *toggle;
@property(nonatomic,copy) void (^onToggle)(BOOL enabled);
@property(nonatomic,copy) void (^onSelect)(NSString *reply);
@property(nonatomic,copy) void (^onSend)(NSString *reply);
@property(nonatomic,copy) void (^onRefresh)(void);
@property(nonatomic,copy) void (^onSettings)(void);
@property(nonatomic,copy) void (^onUnlock)(void);
@property(nonatomic,copy) void (^onContext)(void);
@property(nonatomic,copy) void (^onStyle)(void);
- (void)setStyleName:(NSString *)name;
- (void)setUsageText:(NSString *)text;
- (void)setHasTextComposer:(BOOL)available;
- (void)showReplies:(NSArray<NSString *> *)replies status:(NSString *)status busy:(BOOL)busy;
- (void)showRefreshFailureKeepingReplies:(NSArray<NSString *> *)replies;
- (void)showGenerationFailure:(NSString *)status;
- (CGFloat)preferredHeightForWidth:(CGFloat)width;
@end
