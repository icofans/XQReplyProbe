#import <Foundation/Foundation.h>
#import "../Sources/RPVoice.h"
@interface RVTestWrap : NSObject
@property(nonatomic) NSInteger m_uiMessageType;
@property(nonatomic) unsigned long long m_n64MesSvrID;
@property(nonatomic) NSUInteger m_uiMesLocalID;
@property(nonatomic,copy) NSString *m_nsFromUsr;
@property(nonatomic,copy) NSString *m_nsToUsr;
@property(nonatomic,copy) NSString *m_nsVoiceTransText;
@end
@implementation RVTestWrap
@end
@interface RVTestOwner : NSObject
@property(nonatomic,strong) id m_messageWrap;
@property(nonatomic,strong) id m_viewModel;
@property(nonatomic,strong) id m_msgWrap;
@end
@implementation RVTestOwner
@end
@interface RVTestAction : NSObject
@property(nonatomic) BOOL called;
@property(nonatomic,strong) id argument;
@end
@implementation RVTestAction
- (void)onVoiceTrans:(id)sender { self.called=YES; self.argument=sender; }
@end
@interface RVTestWrongAction : NSObject
@end
@implementation RVTestWrongAction
- (void)onVoiceTrans:(NSInteger)sender { (void)sender; }
@end
static NSUInteger checks;
static void Check(BOOL pass, NSString *label) { if (!pass) { NSLog(@"FAIL %@",label); exit(1); } checks++; }
static RVTestWrap *Wrap(NSString *peer, NSUInteger identifier) {
    RVTestWrap *wrap=[RVTestWrap new]; wrap.m_uiMessageType=34;
    wrap.m_nsFromUsr=peer; wrap.m_nsToUsr=@"me"; wrap.m_uiMesLocalID=identifier;
    return wrap;
}
int main(void) { @autoreleasepool {
    Check([RPVoiceText(@" 明天见 \n") isEqual:@"[语音转文字] 明天见"],@"trim transcript");
    Check([RPVoiceText([[NSAttributedString alloc] initWithString:@"好的"]) isEqual:@"[语音转文字] 好的"],@"attributed transcript");
    Check(!RPVoiceText(@42) && !RPVoiceText(nil) && !RPVoiceText(@"\n"),@"reject invalid values");
    for (NSString *status in @[@"转文字",@"转文字中…",@"正在转换...",@"正在转文字…",@"转换失败",@"转文字失败",@"未识别到文字"])
        Check(!RPVoiceText(status),@"reject conversion status");
    Check([RPVoiceText(@"[语音转文字] 已有") isEqual:@"[语音转文字] 已有"],@"no duplicate prefix");
    RVTestWrap *original=Wrap(@"peer",12), *copy=Wrap(@"peer",12), *other=Wrap(@"other",12);
    original.m_nsVoiceTransText=@"马上到";
    Check([RPVoiceModelTranscript(original) isEqual:@"[语音转文字] 马上到"],@"direct model result");
    Check([RPVoiceModelTranscript(@{@"voiceTransInfo":@{@"transcript":@"晚上见"}}) isEqual:@"[语音转文字] 晚上见"],@"nested result");
    Check([RPVoiceModelTranscript(@{@"voiceTranslateInfo":@{@"status":@2,@"translatedText":@"晚上见"}}) isEqual:@"[语音转文字] 晚上见"],@"completed WeChat translation is read");
    Check(!RPVoiceModelTranscript(@{@"voiceTranslateInfo":@{@"status":@1,@"displayText":@"临时结果"}}),@"incomplete WeChat translation is not read");
    Check(!RPVoiceText(@"语音转文字失败"),@"failure label is not a transcript");
    RVTestAction *action=[RVTestAction new]; action.argument=@"old";
    NSInvocation *invocation=RPVoiceTranscriptionInvocation(action);
    [invocation invoke];
    Check(action.called && !action.argument,@"compatible action gets nil sender");
    Check(!RPVoiceTranscriptionInvocation([RVTestWrongAction new]) && !RPVoiceTranscriptionInvocation([NSObject new]),@"unsupported action signatures rejected");
    Check(!RPVoiceModelTranscript(@{@"text":@"unrelated chat",@"m_nsContent":@"voice XML"}),@"no arbitrary content extraction");
    Check([RPVoiceIdentity(original) isEqual:RPVoiceIdentity(copy)],@"stable identity across wrap instances");
    Check(![RPVoiceIdentity(original) isEqual:RPVoiceIdentity(other)],@"session isolation");
    Check(!RPVoiceIdentity(Wrap(@"peer",0)),@"no timestamp-only identity");
    copy.m_n64MesSvrID=888; original.m_n64MesSvrID=888; copy.m_uiMesLocalID=99;
    Check([RPVoiceIdentity(original) isEqual:RPVoiceIdentity(copy)],@"server identity survives different local IDs");
    copy.m_n64MesSvrID=889;
    Check(![RPVoiceIdentity(original) isEqual:RPVoiceIdentity(copy)],@"different server messages isolated");
    copy.m_n64MesSvrID=888;
    RVTestWrap *incomplete=Wrap(@"peer",12); incomplete.m_nsToUsr=nil;
    Check(!RPVoiceIdentity(incomplete),@"missing participant rejected");
    RVTestOwner *owner=[RVTestOwner new], *model=[RVTestOwner new];
    owner.m_viewModel=model; model.m_messageWrap=original;
    Check(RPVoiceBoundWrap(owner)==original,@"nested view model binding");
    owner.m_msgWrap=copy;
    Check(RPVoiceBoundWrap(owner)!=nil,@"equivalent wraps accepted");
    owner.m_msgWrap=other;
    Check(!RPVoiceBoundWrap(owner),@"ambiguous sessions rejected");
    owner.m_msgWrap=Wrap(@"peer",13);
    Check(!RPVoiceBoundWrap(owner),@"adjacent message rejected");
    owner.m_msgWrap=Wrap(@"peer",12); [owner.m_msgWrap setM_uiMessageType:1];
    Check(!RPVoiceBoundWrap(owner),@"mixed message types rejected");
    owner.m_msgWrap=nil; model.m_messageWrap=nil; model.m_viewModel=owner;
    Check(!RPVoiceBoundWrap(owner),@"cycles terminate");
    model.m_viewModel=nil; owner.m_viewModel=@[original,other];
    Check(!RPVoiceBoundWrap(owner),@"never search message arrays for a binding");
    Check(!RPVoiceBoundWrap(nil),@"nil binding");
    RVTestOwner *deep=[RVTestOwner new], *cursor=deep;
    for (NSUInteger depth=0; depth<5; depth++) { RVTestOwner *next=[RVTestOwner new]; cursor.m_viewModel=next; cursor=next; }
    cursor.m_messageWrap=original;
    Check(!RPVoiceBoundWrap(deep),@"depth bounded");
    NSLog(@"%lu voice checks passed",(unsigned long)checks);
} return 0; }
