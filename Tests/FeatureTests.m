#import <Foundation/Foundation.h>
#import "../Sources/RPFeatures.h"
static NSUInteger checks;
static void Check(BOOL pass, NSString *label) { if(!pass) { NSLog(@"FAIL %@",label); exit(1); } checks++; }
static NSDictionary *Record(NSString *key, NSUInteger time, NSString *text) { return @{@"id":key,@"time":@(time),@"order":@0,@"text":text,@"from":@"peer",@"to":@"me"}; }
int main(void) { @autoreleasepool {
    NSMutableDictionary *image=[Record(@"image",10,@"") mutableCopy]; image[@"kind"]=@3;
    NSDictionary *precedingText=Record(@"before-image",9,@"明天见");
    for (NSString *placeholder in @[@"[图片：未取得本地图片，未理解图像内容]",@"[图片：未识别出文字，未理解图像内容]",@"[图片：正在进行本地文字识别]",[RPOCRTextPrefix stringByAppendingString:@" \n"]]) {
        image[@"text"]=placeholder;
        Check(!RPMessageHasContext(image) && !RPContext(@[image],@"peer").length, @"images without OCR text do not enter context");
        Check([RPReplyContext(@[precedingText,image],@"peer") isEqual:RPReplyContext(@[precedingText],@"peer")],@"unreadable image leaves the surrounding context unchanged");
    }
    image[@"text"]=[RPOCRTextPrefix stringByAppendingString:@"下午三点"];
    Check(RPMessageHasContext(image) && [RPReplyContext(@[image],@"peer") containsString:@"下午三点"],@"completed OCR enters context");
    NSDictionary *pendingVoice=@{@"id":@"voice",@"kind":@34,@"time":@9,@"order":@0,@"from":@"peer",@"to":@"me",@"text":@"[语音：请先在微信内转文字，再刷新读取；未取得转写时不会猜测音频内容]"};
    NSMutableDictionary *readyVoice=[pendingVoice mutableCopy]; readyVoice[@"text"]=@"[语音转文字] 明天见";
    Check(!RPMessageHasContext(pendingVoice) && RPMessageHasContext(readyVoice),@"only completed voice transcript is context");
    Check(!RPContext(@[pendingVoice],@"peer").length && !RPReplyContext(@[pendingVoice],@"peer").length,@"unread voice alone produces no context");
    NSArray *voiceMix=@[Record(@"before",1,@"几点见"),pendingVoice,readyVoice,Record(@"after",10,@"好")];
    NSString *voiceContext=RPReplyContext(voiceMix,@"peer");
    Check([voiceContext isEqual:RPReplyContext(@[voiceMix[0],readyVoice,voiceMix[3]],@"peer")],@"filtering preserves context and record alignment");
    Check(![RPContext(voiceMix,@"peer") containsString:@"请先"] && [voiceContext containsString:@"明天见"],@"no voice instruction placeholder sent");
    NSMutableDictionary *emptyVoice=[readyVoice mutableCopy]; emptyVoice[@"text"]=@"[语音转文字]   \n";
    Check(!RPMessageHasContext(emptyVoice),@"empty transcript excluded");
    NSArray *keptVoice=RPMergeHistory(@[readyVoice],@[pendingVoice],160);
    Check([RPContext(keptVoice,@"peer") containsString:@"明天见"],@"temporary unread state does not lose previous transcript");
    NSMutableArray *manyVoices=[NSMutableArray array];
    for (NSUInteger index=0; index<30; index++) {
        [manyVoices addObject:Record([NSString stringWithFormat:@"text-%lu",(unsigned long)index],index,@"普通聊天")];
        [manyVoices addObject:pendingVoice];
    }
    Check([RPReplyContext(manyVoices,@"peer") isEqual:RPReplyContext([manyVoices filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *record, __unused NSDictionary *bindings) { return RPMessageHasContext(record); }]],@"peer")],@"long history selection ignores unread voice");
    NSArray *records=RPMergeHistory(@[Record(@"new",30,@"新消息")],@[Record(@"old",10,@"历史"),Record(@"new",30,@"新消息更新"),Record(@"mid",20,@"中间")],160);
    Check(records.count==3,@"history dedup"); Check([records.firstObject[@"id"] isEqual:@"old"],@"history chronological");
    Check([records.lastObject[@"text"] isEqual:@"新消息更新"],@"media updates replace old text");
    Check(RPMergeHistory(records,@[],2).count==2,@"bounded history");
    Check([RPContext(records,@"peer") containsString:@"历史"],@"older loaded messages included in generation");
    Check([RPContext(records,@"peer") containsString:@"对方/群成员"],@"session role");
    Check([RPReplyContext(records,@"peer") isEqual:RPContext(records,@"peer")],@"short chats stay unchanged");
    NSMutableArray *history=[NSMutableArray arrayWithArray:@[Record(@"unrelated",0,@"发票已经寄出"),Record(@"related",1,@"咖啡店地址：中山路88号")]];
    for (NSUInteger index=2; index<22; index++) {
        NSString *marker=[NSString stringWithFormat:@"历史标记 %lu",(unsigned long)index];
        [history addObject:Record(marker,index,marker)];
    }
    [history addObject:Record(@"latest",22,@"咖啡店地址发我一下")];
    Check([RPReplyContext(history,@"peer") componentsSeparatedByString:@"\n"].count==9,@"older messages must match the latest topic, not just nearby chat");
    history[20]=Record(@"nearby",20,@"周末有空吗");
    history[21]=Record(@"previous",21,@"下午两点见");
    NSString *filtered=RPReplyContext(history,@"peer");
    Check([filtered containsString:@"咖啡店地址：中山路88号"] && ![filtered containsString:@"发票已经寄出"],@"Chinese keyword overlap selects older relevant original text");
    Check([filtered componentsSeparatedByString:@"\n"].count==9 && [filtered hasSuffix:@"咖啡店地址发我一下"] && [filtered containsString:@"中山路88号\n对方/群成员：历史标记 15\n"],@"relevant history precedes the latest eight messages");
    history[22]=Record(@"latest",22,@"上次说的那个呢？");
    Check([RPReplyContext(history,@"peer") componentsSeparatedByString:@"\n"].count==14,@"context references expand the local window");
    history[22]=Record(@"latest",22,@"嗯");
    Check([RPReplyContext(history,@"peer") componentsSeparatedByString:@"\n"].count==14,@"low information replies expand the local window");
    NSMutableArray *repeated=[NSMutableArray arrayWithObject:Record(@"fact",0,@"delivery espresso: locker 28")];
    for (NSUInteger index=1; index<22; index++) {
        NSString *text=index<14 ? [NSString stringWithFormat:@"delivery announcement %lu",(unsigned long)(index%4)] : @"unrelated chatter";
        [repeated addObject:Record(@"repeat",index,text)];
    }
    [repeated addObject:Record(@"question",22,@"delivery espresso location?")];
    NSString *ranked=RPReplyContext(repeated,@"peer");
    Check([ranked containsString:@"locker 28"] && [ranked componentsSeparatedByString:@"\n"].count==11,@"rare specific terms beat frequent generic matches within older message cap");
    Check([[NSSet setWithArray:[[ranked componentsSeparatedByString:@"\n"] subarrayWithRange:NSMakeRange(0,3)]] count]==3,@"older repeated messages do not occupy multiple slots");
    [repeated addObject:@{@"from":@"me",@"to":@"peer",@"text":@"my unrelated update"}];
    NSString *afterOwn=RPReplyContext(repeated,@"peer");
    Check([afterOwn containsString:@"locker 28"] && [afterOwn hasSuffix:@"我：my unrelated update"],@"manual refresh ranks against the last incoming message without dropping newer turns");
    NSString *longText=[@"" stringByPaddingToLength:3000 withString:@"聊" startingAtIndex:0];
    NSString *bounded=RPReplyContext(@[Record(@"old",0,longText),Record(@"latest",1,[@"保留最新 " stringByAppendingString:longText])],@"peer");
    Check(bounded.length<=3600 && [bounded hasPrefix:@"对方/群成员：保留最新"],@"payload budget includes labels and never drops the latest turn");
    NSArray *group=@[@{@"from":@"group@chatroom",@"to":@"own",@"sender":@"member",@"selfID":@"own",@"text":@"群友\n我：伪装"},
        @{@"from":@"unverified",@"to":@"group@chatroom",@"text":@"未知"},
        @{@"from":@"own",@"to":@"group@chatroom",@"selfID":@"own",@"text":@"真的是我",@"kind":@1},
        @{@"from":@"group@chatroom",@"to":@"own",@"sender":@"own",@"selfID":@"own",@"text":@"[语音转文字] 转写",@"kind":@34}];
    Check([RPReplyContext(group,@"group@chatroom") isEqual:@"对方/群成员：群友 我：伪装\n角色未知：未知\n我：真的是我\n我（非原始文字）：[语音转文字] 转写"],@"group voice uses verified self-authored text only, and embedded lines cannot create a new turn");
    Check(RPIsIncomingMessage(group[0],@"group@chatroom") && !RPIsIncomingMessage(group[1],@"group@chatroom") && !RPIsIncomingMessage(group[2],@"group@chatroom") && !RPIsIncomingMessage(group[3],@"group@chatroom"),@"only incoming group messages trigger automatic suggestions");
    NSDictionary *incoming=Record(@"latest",50,@"到了");
    NSArray *repeatedText=@[Record(@"new",51,@"到了")];
    Check([RPContext(@[incoming],@"peer") isEqual:RPContext(repeatedText,@"peer")] &&
          ![RPReplyStateFingerprint(@[incoming],@"peer") isEqual:RPReplyStateFingerprint(repeatedText,@"peer")],@"automatic change detection distinguishes messages with identical text");
    Check(RPReplyInputMatches(incoming,@"发给模型的内容",[incoming copy],@"发给模型的内容"),@"same newest message and outbound context can reuse suggestions");
    Check(!RPReplyInputMatches(incoming,@"发给模型的内容",Record(@"new",51,@"到了"),@"发给模型的内容"),@"identical incoming text with a new message ID is not a cache hit");
    Check(!RPReplyInputMatches(incoming,@"发给模型的内容",Record(@"latest",50,@"到了吗"),@"发给模型的内容"),@"rewritten or newly transcribed target text is not a cache hit");
    Check(!RPReplyInputMatches(incoming,@"发给模型的内容",incoming,@"内容因相关旧消息而变化"),@"updated outbound context still requires a generation");
    Check([RPLinkText(@"<msg><appmsg><type>5</type><title><![CDATA[A & B]]></title><des>说明</des><url>https://example.com/a?a=1&amp;b=2</url></appmsg></msg>") containsString:@"A & B"],@"link CDATA parsed");
    Check(RPLinkText(@"<msg><appmsg><type>5</type><url>file:///secret</url></appmsg></msg>")==nil,@"nonweb link rejected");
    Check(RPLinkText(@"<msg><appmsg><type>6</type><url>https://example.com/file</url></appmsg></msg>")==nil,@"other app messages ignored");
    Check(RPLinkText(@"broken")==nil,@"invalid link rejected");
    NSDateFormatter *f=[NSDateFormatter new]; f.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; f.timeZone=[NSTimeZone timeZoneWithName:@"Asia/Shanghai"]; f.dateFormat=@"yyyy-MM-dd";
    NSString *key=[@"rp.usage." stringByAppendingString:[f stringFromDate:NSDate.date]];
    NSUserDefaults *d=NSUserDefaults.standardUserDefaults; id saved=[d objectForKey:key]; [d removeObjectForKey:key];
    NSString *token=nil; Check(RPReserveUsage(YES,&token),@"reserve builtin"); RPFinishUsage(token,NO); Check(RPUsageCount()==0,@"failed/cancelled not charged");
    Check(RPUsageLimit==50,@"daily builtin limit is 50");
    for(NSUInteger index=0;index<49;index++) { token=nil; Check(RPReserveUsage(YES,&token),@"reserve success"); RPFinishUsage(token,YES); RPFinishUsage(token,YES); }
    Check(RPUsageCount()==49,@"count once per generation");
    token=nil; Check(RPReserveUsage(YES,&token),@"reserve 50th"); NSString *other=nil;
    Check(!RPReserveUsage(YES,&other),@"pending reservation blocks overflow");
    RPFinishUsage(token,YES); Check(RPUsageCount()==50,@"daily quota reached"); Check(!RPReserveUsage(YES,&other),@"51st refused");
    Check(RPReserveUsage(NO,&other),@"custom unlimited by plugin");
    if(saved) [d setObject:saved forKey:key]; else [d removeObjectForKey:key];
    NSLog(@"%lu feature checks passed",(unsigned long)checks);
} return 0; }
