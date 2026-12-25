#import "RPFeatures.h"
#import <NaturalLanguage/NaturalLanguage.h>
#include <math.h>
NSString *const RPOCRTextPrefix=@"[图片文字识别，未理解非文字内容] ";
NSArray<NSDictionary *> *RPMergeHistory(NSArray *old, NSArray *fresh, NSUInteger limit) {
    NSMutableDictionary *map = [NSMutableDictionary dictionary];
    for (NSArray *batch in @[old ?: @[],fresh ?: @[]]) for (NSDictionary *r in batch) {
        NSString *key = r[@"id"];
        if (!key.length) key = [NSString stringWithFormat:@"%@|%@|%@|%@",r[@"from"],r[@"to"],r[@"time"],r[@"text"]];
        NSDictionary *previous=map[key];
        if ([r[@"kind"] isEqual:@34] && [previous[@"text"] hasPrefix:@"[语音转文字] "] && ![r[@"text"] hasPrefix:@"[语音转文字] "]) continue;
        map[key] = r;
    }
    NSArray *sorted = [map.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult result = [a[@"time"] compare:b[@"time"]];
        if (result != NSOrderedSame) return result;
        result = [a[@"order"] compare:b[@"order"]];
        return result != NSOrderedSame ? result : [(a[@"id"] ?: a[@"text"]) compare:(b[@"id"] ?: b[@"text"])];
    }];
    return sorted.count > limit ? [sorted subarrayWithRange:NSMakeRange(sorted.count-limit,limit)] : sorted;
}
BOOL RPMessageHasContext(NSDictionary *record) {
    NSString *text=record[@"text"];
    if (![text isKindOfClass:NSString.class] || ![text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) return NO;
    NSInteger kind=[record[@"kind"] integerValue];
    NSString *prefix=kind==3 ? RPOCRTextPrefix : (kind==34 ? @"[语音转文字] " : nil);
    if (!prefix) return YES;
    return [text hasPrefix:prefix] && [[text substringFromIndex:prefix.length] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length>0;
}
static NSString *RPContextMessageText(NSDictionary *record) {
    NSString *text=record[@"text"] ?: @"";
    if (text.length<=1800) return text;
    NSRange last=[text rangeOfComposedCharacterSequenceAtIndex:1799];
    return [text substringToIndex:NSMaxRange(last)>1800 ? last.location : 1800];
}
static NSString *RPContextRole(NSDictionary *record, NSString *session) {
    NSString *from=record[@"from"], *to=record[@"to"], *own=record[@"selfID"], *sender=record[@"sender"];
    if (!session.length) return @"角色未知";
    if ([session hasSuffix:@"@chatroom"]) {
        if (own.length && (([from isEqual:session] && [sender isEqual:own]) ||
            ([to isEqual:session] && [from isEqual:own] && (!sender.length || [sender isEqual:own])))) return @"我";
        return [from isEqual:session] ? @"对方/群成员" : @"角色未知";
    }
    if ([from isEqual:session]) return @"对方/群成员";
    if ([to isEqual:session] && from.length && (!own.length || [from isEqual:own])) return @"我";
    return @"角色未知";
}
BOOL RPIsIncomingMessage(NSDictionary *record, NSString *session) {
    return [RPContextRole(record,session) isEqualToString:@"对方/群成员"];
}
BOOL RPReplyInputMatches(NSDictionary *previousMessage, NSString *previousContext, NSDictionary *currentMessage, NSString *currentContext) {
    NSString *identity=previousMessage[@"id"];
    return identity.length && previousContext.length && [identity isEqual:currentMessage[@"id"]] &&
        [previousMessage[@"text"] isEqual:currentMessage[@"text"]] && [previousContext isEqual:currentContext];
}
static NSArray<NSString *> *RPContextLines(NSArray<NSDictionary *> *records, NSString *session) {
    NSMutableArray *lines = [NSMutableArray array]; NSUInteger size = 0;
    // Keep newest message plus a bounded, chronological window of accumulated history.
    for (NSDictionary *r in records.reverseObjectEnumerator) {
        if (!RPMessageHasContext(r)) continue;
        NSString *role = RPContextRole(r,session);
        NSString *text = RPContextMessageText(r);
        NSString *line = [NSString stringWithFormat:@"%@：%@",role,text];
        if (size + line.length > 10000 || lines.count >= 80) break;
        [lines insertObject:line atIndex:0]; size += line.length;
    }
    return lines;
}
NSString *RPContext(NSArray<NSDictionary *> *records, NSString *session) {
    return [RPContextLines(records,session) componentsJoinedByString:@"\n"];
}
NSString *RPReplyStateFingerprint(NSArray<NSDictionary *> *records, NSString *session) {
    NSString *context=RPContext(records,session);
    if (!context.length) return @"";
    NSString *identity=records.lastObject[@"id"] ?: @"";
    return [NSString stringWithFormat:@"%lu:%@:%@",(unsigned long)identity.length,identity,context];
}
static NSSet<NSString *> *RPContextWords(NLTokenizer *tokenizer, NSString *text, NSTimeInterval *duration) {
    static NSSet<NSString *> *stopWords;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        stopWords=[NSSet setWithArray:@[@"我们",@"你们",@"他们",@"这个",@"那个",@"什么",@"怎么",@"可以",@"一下",@"已经",@"还有",@"就是",@"好的",@"谢谢",@"收到",@"the",@"and",@"you",@"that",@"this",@"with",@"for",@"are",@"was",@"have",@"not",@"is",@"to",@"of",@"it",@"in"]];
    });
    NSMutableSet<NSString *> *words=[NSMutableSet set];
    if (!text.length) return words;
    NSTimeInterval started=duration ? NSProcessInfo.processInfo.systemUptime : 0;
    tokenizer.string=text;
    [tokenizer enumerateTokensInRange:NSMakeRange(0,text.length) usingBlock:^(NSRange range, NLTokenizerAttributes flags, __unused BOOL *stop) {
        if (range.length<2 || (flags & (NLTokenizerAttributeSymbolic | NLTokenizerAttributeEmoji))) return;
        NSString *word=[[text substringWithRange:range] lowercaseString];
        if (![stopWords containsObject:word]) [words addObject:word];
    }];
    if (duration) *duration+=NSProcessInfo.processInfo.systemUptime-started;
    return words;
}
NSString *RPReplyContext(NSArray<NSDictionary *> *records, NSString *session) {
    return RPTimedReplyContext(records,session,NULL);
}
static NSString *RPOutboundLine(NSString *line) {
    return [[line componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] componentsJoinedByString:@" "];
}
static NSString *RPContextDedupKey(NSString *line) {
    return [[line.lowercaseString componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
}
NSString *RPTimedReplyContext(NSArray<NSDictionary *> *records, NSString *session, NSTimeInterval *tokenizerDuration) {
    records=[records filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *record, __unused NSDictionary *bindings) {
        return RPMessageHasContext(record);
    }]];
    NSMutableArray<NSString *> *lines=[RPContextLines(records,session) mutableCopy];
    NSUInteger count=lines.count;
    if (tokenizerDuration) *tokenizerDuration=-1;
    NSUInteger offset=records.count-count;
    for (NSUInteger index=0; index<count; index++) {
        NSNumber *kind=records[offset+index][@"kind"];
        if (kind && kind.integerValue!=1 && [lines[index] hasPrefix:@"我："]) {
            lines[index]=[@"我（非原始文字）：" stringByAppendingString:[lines[index] substringFromIndex:2]];
        }
        lines[index]=RPOutboundLine(lines[index]);
    }
    if (!count) return @"";
    const NSUInteger budget=3600;
    NSUInteger cost=0, tailStart=count;
    while (tailStart>0 && count-tailStart<8 && cost+lines[tailStart-1].length+1<=budget) {
        cost+=lines[--tailStart].length+1;
    }
    if (!tailStart || cost>=budget-1) return [[lines subarrayWithRange:NSMakeRange(tailStart,count-tailStart)] componentsJoinedByString:@"\n"];
    NSTimeInterval started=tokenizerDuration ? NSProcessInfo.processInfo.systemUptime : 0;
    NLTokenizer *tokenizer=[[NLTokenizer alloc] initWithUnit:NLTokenUnitWord];
    if (tokenizerDuration) *tokenizerDuration=NSProcessInfo.processInfo.systemUptime-started;
    NSUInteger queryIndex=count-1;
    for (NSUInteger index=count; index>tailStart; index--) {
        if ([lines[index-1] hasPrefix:@"对方/群成员："]) { queryIndex=index-1; break; }
    }
    NSString *latest=RPContextMessageText(records[offset+queryIndex]);
    NSSet<NSString *> *latestWords=RPContextWords(tokenizer,latest,tokenizerDuration);
    NSArray<NSString *> *references=@[@"上次",@"之前",@"前面",@"刚才",@"刚刚",@"那个",@"那件",@"那笔",@"as discussed",@"last time",@"earlier"];
    NSMutableCharacterSet *edges=[NSCharacterSet.punctuationCharacterSet mutableCopy];
    [edges formUnionWithCharacterSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *shortTurn=[latest stringByTrimmingCharactersInSet:edges].lowercaseString;
    BOOL ambiguous=!latestWords.count || [@[@"行吧",@"可以啊",@"好吧",@"对啊",@"是的",@"没问题",@"然后呢",@"ok",@"yes",@"no"] containsObject:shortTurn];
    for (NSString *reference in references) {
        if ([latest rangeOfString:reference options:NSCaseInsensitiveSearch].location!=NSNotFound) { ambiguous=YES; break; }
    }
    if (ambiguous) {
        while (tailStart>0 && count-tailStart<14 && cost+lines[tailStart-1].length+1<=budget) {
            cost+=lines[--tailStart].length+1;
        }
        return [[lines subarrayWithRange:NSMakeRange(tailStart,count-tailStart)] componentsJoinedByString:@"\n"];
    }
    NSMutableSet<NSString *> *recentWords=[NSMutableSet set];
    NSMutableArray<NSSet<NSString *> *> *terms=[NSMutableArray arrayWithCapacity:count];
    NSMutableDictionary<NSString *,NSNumber *> *frequency=[NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *,NSSet<NSString *> *> *wordsByText=[NSMutableDictionary dictionaryWithObject:latestWords forKey:latest];
    NSMutableSet<NSString *> *seen=[NSMutableSet set];
    for (NSUInteger index=0; index<count; index++) {
        NSString *text=RPContextMessageText(records[offset+index]);
        NSSet<NSString *> *words=wordsByText[text];
        if (!words) {
            words=RPContextWords(tokenizer,text,tokenizerDuration);
            wordsByText[text]=words;
        }
        [terms addObject:words];
        for (NSString *word in words) frequency[word]=@(frequency[word].unsignedIntegerValue+1);
        if (index>=tailStart) [seen addObject:RPContextDedupKey(lines[index])];
        if (index<queryIndex && queryIndex-index<=2) [recentWords unionSet:words];
    }
    NSMutableArray<NSArray<NSNumber *> *> *matches=[NSMutableArray array];
    for (NSUInteger index=0; index<tailStart; index++) {
        double score=0;
        BOOL matchesLatest=NO;
        for (NSString *word in [terms[index].allObjects sortedArrayUsingSelector:@selector(compare:)]) {
            BOOL direct=[latestWords containsObject:word];
            if (!direct && ![recentWords containsObject:word]) continue;
            if (direct) matchesLatest=YES;
            score+=(direct ? 3.0 : 1.0)*log1p((double)count/frequency[word].unsignedIntegerValue);
        }
        if (matchesLatest) [matches addObject:@[@(score),@(index)]];
    }
    [matches sortUsingComparator:^NSComparisonResult(NSArray<NSNumber *> *first, NSArray<NSNumber *> *second) {
        NSComparisonResult score=[second[0] compare:first[0]];
        return score==NSOrderedSame ? [second[1] compare:first[1]] : score;
    }];
    NSMutableIndexSet *keep=[NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(tailStart,count-tailStart)];
    NSUInteger added=0;
    for (NSArray<NSNumber *> *match in matches) {
        NSUInteger index=match[1].unsignedIntegerValue;
        NSString *key=RPContextDedupKey(lines[index]);
        if ([seen containsObject:key] || cost+lines[index].length+1>budget) continue;
        [keep addIndex:index];
        [seen addObject:key];
        cost+=lines[index].length+1;
        if (++added==3) break;
    }
    return [[lines objectsAtIndexes:keep] componentsJoinedByString:@"\n"];
}
@interface RPLinkParser : NSObject <NSXMLParserDelegate>
@property(nonatomic,strong) NSMutableDictionary *values;
@property(nonatomic,copy) NSString *field;
@property(nonatomic,strong) NSMutableString *buffer;
@property(nonatomic) NSUInteger appDepth;
@property(nonatomic) NSUInteger depth;
@end
@implementation RPLinkParser
- (void)parser:(__unused NSXMLParser *)parser didStartElement:(NSString *)name namespaceURI:(__unused NSString *)uri qualifiedName:(__unused NSString *)q attributes:(__unused NSDictionary *)attrs {
    self.depth++;
    if ([name isEqual:@"appmsg"]) self.appDepth = self.depth;
    if (self.appDepth && [@[@"title",@"des",@"url",@"type"] containsObject:name]) { self.field=name; self.buffer=[NSMutableString string]; }
}
- (void)parser:(__unused NSXMLParser *)parser foundCharacters:(NSString *)text { if (self.field && self.buffer.length < 4000) [self.buffer appendString:text]; }
- (void)parser:(NSXMLParser *)parser foundCDATA:(NSData *)data { [self parser:parser foundCharacters:[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @""]; }
- (void)parser:(__unused NSXMLParser *)parser didEndElement:(NSString *)name namespaceURI:(__unused NSString *)uri qualifiedName:(__unused NSString *)q {
    if ([name isEqual:self.field]) { self.values[name]=self.buffer ?: @""; self.field=nil; }
    if ([name isEqual:@"appmsg"]) self.appDepth=0;
    if (self.depth) self.depth--;
}
@end
NSString *RPLinkText(NSString *xml) {
    if (!xml.length || xml.length > 100000) return nil;
    NSRange start=[xml rangeOfString:@"<msg"];
    if (start.location != NSNotFound) xml=[xml substringFromIndex:start.location];
    RPLinkParser *delegate=[RPLinkParser new]; delegate.values=[NSMutableDictionary dictionary];
    NSXMLParser *parser=[[NSXMLParser alloc] initWithData:[xml dataUsingEncoding:NSUTF8StringEncoding]];
    parser.shouldResolveExternalEntities=NO; parser.delegate=delegate;
    if (![parser parse]) return nil;
    if (![delegate.values[@"type"] isEqualToString:@"5"]) return nil;
    NSString *url=delegate.values[@"url"];
    NSURLComponents *parts=[NSURLComponents componentsWithString:url ?: @""];
    if (![@[@"https",@"http"] containsObject:parts.scheme.lowercaseString] || !parts.host.length || parts.user.length || parts.password.length) return nil;
    return [NSString stringWithFormat:@"[链接卡片，未抓取网页] %@\n%@\n%@",delegate.values[@"title"] ?: @"",delegate.values[@"des"] ?: @"",url];
}
const NSUInteger RPUsageLimit=50;
static NSString *RPUsageDay(void) {
    NSDateFormatter *f=[NSDateFormatter new]; f.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    f.timeZone=[NSTimeZone timeZoneWithName:@"Asia/Shanghai"]; f.dateFormat=@"yyyy-MM-dd";
    return [f stringFromDate:NSDate.date];
}
static NSMutableDictionary *RPReservations(void) { static NSMutableDictionary *r; static dispatch_once_t once; dispatch_once(&once, ^{ r=[NSMutableDictionary dictionary]; }); return r; }
NSUInteger RPUsageCount(void) { return [NSUserDefaults.standardUserDefaults integerForKey:[@"rp.usage." stringByAppendingString:RPUsageDay()]]; }
BOOL RPReserveUsage(BOOL builtin, NSString **token) {
    if (!builtin) return YES;
    NSString *day=RPUsageDay(); NSUInteger pending=0;
    for (NSString *d in RPReservations().allValues) if ([d isEqual:day]) pending++;
    if (RPUsageCount()+pending >= RPUsageLimit) return NO;
    NSString *value=NSUUID.UUID.UUIDString; RPReservations()[value]=day; if (token) *token=value; return YES;
}
void RPFinishUsage(NSString *token, BOOL success) {
    if (!token) return;
    NSString *day=RPReservations()[token]; if (!day) return;
    [RPReservations() removeObjectForKey:token];
    if (success) { NSString *key=[@"rp.usage." stringByAppendingString:day]; NSUserDefaults *d=NSUserDefaults.standardUserDefaults; [d setInteger:[d integerForKey:key]+1 forKey:key]; }
}
