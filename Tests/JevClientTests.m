#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
#import "../Sources/RPJevClient.h"
static int checks=0;
static void Check(BOOL pass, NSString *label) { if (!pass) { NSLog(@"FAIL %@",label); exit(1); } checks++; NSLog(@"PASS %@",label); }
static NSMutableArray *requests;
static NSMutableArray *requestBodies;
static NSString *scenario;
static NSData *RequestBody(NSURLRequest *request) {
    if (request.HTTPBody.length) return request.HTTPBody;
    NSInputStream *stream=request.HTTPBodyStream;
    if (!stream) return nil;
    [stream open]; NSMutableData *data=[NSMutableData data]; uint8_t buffer[2048]; NSInteger count=0;
    while ((count=[stream read:buffer maxLength:sizeof(buffer)])>0) [data appendBytes:buffer length:(NSUInteger)count];
    [stream close]; return data.length ? data : nil;
}
static NSDictionary *RequestJSON(NSUInteger index) {
    id body = requestBodies[index];
    return body == NSNull.null ? nil : [NSJSONSerialization JSONObjectWithData:body options:0 error:nil];
}
@interface MockProtocol : NSURLProtocol
@end
@implementation MockProtocol
+ (BOOL)canInitWithRequest:(__unused NSURLRequest *)request { return YES; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    [requests addObject:self.request];
    [requestBodies addObject:RequestBody(self.request) ?: NSNull.null];
    NSString *path = self.request.URL.path;
    NSInteger status=200; id json=nil;
    if ([path hasSuffix:@"chat/completions"] || [path hasSuffix:@"responses"]) {
        if ([scenario isEqual:@"auth"]) status=401;
        if ([scenario isEqual:@"forbidden"]) status=403;
        if ([scenario isEqual:@"timeout"]) { [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]]; return; }
        json=@{@"choices":@[@{@"message":@{@"content":@"1. 好的，我看一下\n2. 收到，稍后回复\n3. 我先确认一下"}}]};
        if ([scenario isEqual:@"disabled"]) json=@{@"choices":@[@{@"message":@{@"content":@"还没弄完\n我这边还在弄"}}]};
        if ([scenario isEqual:@"responses"]) json=@{@"output":@[@{@"type":@"reasoning",@"summary":@[]},@{@"type":@"message",@"role":@"assistant",@"content":@[@{@"type":@"output_text",@"text":@"好的，我看一下\n收到，稍后回复"}]}]};
        if ([scenario isEqual:@"restricted"]) { status=403; json=@{@"error":@{@"code":@"client_not_allowed",@"message":@"sensitive server details"}}; }
        if ([scenario isEqual:@"billing"]) { status=402; json=@{@"error":@{@"code":@"insufficient_funds",@"message":@"sensitive server details"}}; }
        if ([scenario isEqual:@"malformed"]) json=@{@"choices":@"bad"};
    } else if ([path hasSuffix:@"systemone"]) {
        NSUInteger count = 0; for (NSURLRequest *request in requests) if ([request.URL.path hasSuffix:@"systemone"]) count++;
        if ([scenario isEqual:@"judge-fail"]) status=503;
        if (count==1) json=@{@"answers":@{@"intent":@{@"choice":@"问进度"},@"risk":@{@"score":@2}}};
        else json=@{@"answers":@{@"best":@{@"probabilities":@{@"好的，我看一下":@0.1,@"收到，稍后回复":@0.7,@"我先确认一下":@0.2}}}};
        if ([scenario isEqual:@"judge-auth"]) status=401;
        if ([scenario isEqual:@"judge-malformed"]) json=@{@"answers":@{@"intent":@{@"choice":@"问进度"}}};
    }
    NSData *data=[NSJSONSerialization dataWithJSONObject:json ?: @{} options:0 error:nil];
    NSHTTPURLResponse *response=[[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type":@"application/json"}];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:data]; [self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {}
@end
static NSDictionary *Config(BOOL judge) { return @{@"genBase":@"https://gen.example/v1",@"genModel":@"chat",@"genKey":@"fake-generation-key",@"judgeEnabled":@(judge),@"judgeBase":@"https://jevmodel.org/v1/systemone",@"judgeModel":@"jev-latest",@"judgeKey":@"fake-judge-key",@"tone":@"平和地说清能做什么"}; }
static void Workflow(int step) {
    if (step==22) { NSLog(@"%d client checks passed (all networking mocked)",checks); exit(0); }
    requests=[NSMutableArray array]; requestBodies=[NSMutableArray array];
    scenario=step>=18 ? @"ok" : @[@"ok",@"judge-fail",@"auth",@"malformed",@"timeout",@"disabled",@"responses",@"responses",@"forbidden",@"malformed",@"restricted",@"ok",@"judge-auth",@"judge-malformed",@"ok",@"auth",@"malformed",@"billing"][step];
    NSURLSessionConfiguration *c=NSURLSessionConfiguration.ephemeralSessionConfiguration; c.protocolClasses=@[MockProtocol.class];
    NSMutableDictionary *config=[Config(step!=5 && step!=6) mutableCopy];
    if (step==5) config[@"matchOwnVoice"]=@YES;
    if(step==6 || step>=7) { config[@"responses"]=@YES; config[@"actorKey"]=@"fake-actor"; }
    if (step>=11) config[@"judgeEnabled"]=@NO;
    if (step==14) [config removeObjectForKey:@"judgeKey"];
    if (step>=18) {
        config[@"responses"]=@NO;
        if (step<=19) config[@"genBase"]=@"https://api.qnaigc.com/v1/chat/completions";
        if (step==20) config[@"genBase"]=@"https://maas-api.antdigital.com/v1";
        config[@"genModel"]=step==20 ? @"qwen3.6-plus" : @"qwen/qwen3.7-flash";
        config[@"builtin"]=@(step==18 || step==20);
    }
    RPJevClient *client=[[RPJevClient alloc] initWithConfig:config configuration:c];
    if (step>=18) {
        [client testConnection:^(BOOL success, __unused NSString *message) {
            NSDictionary *body=RequestJSON(0);
            NSString *diagnostics=client.generationDiagnostics;
            Check([diagnostics containsString:@"HTTP 200"] && [diagnostics containsString:@"请求体"] &&
                  ![diagnostics containsString:@"fake-generation-key"] && ![diagnostics containsString:@"连接测试：你好"] &&
                  ![diagnostics containsString:@"稍后回复"],@"Generation diagnostics show metadata without credentials or message contents");
            BOOL thinkingMatches=!body[@"thinking"] && (step<=20 ? [body[@"enable_thinking"] isEqual:@NO] : !body[@"enable_thinking"]);
            Check(success && thinkingMatches && [body[@"model"] isEqual:config[@"genModel"]] && [body[@"max_tokens"] isEqual:@1200],
                  @[@"Built-in Qiniu Qwen disables thinking",@"Known custom Qiniu Qwen disables thinking",@"Built-in Ant Digital Qwen requests no thinking",@"Unknown custom host gets no proprietary fields"][step-18]);
            if (step==20) {
                NSURLRequest *request=requests.firstObject;
                Check([request.URL.absoluteString isEqual:@"https://maas-api.antdigital.com/v1/chat/completions"] &&
                      [[request valueForHTTPHeaderField:@"Authorization"] isEqual:@"Bearer fake-generation-key"] && [body[@"messages"] count]==2,
                      @"Ant Digital uses Chat Completions with Bearer authentication");
                NSMutableDictionary *changed=[config mutableCopy]; changed[@"tone"]=@"另一种风格";
                Check([client canReuseWithConfig:[config copy]] && ![client canReuseWithConfig:changed] && request.timeoutInterval==35,
                      @"Ant Digital reuses only matching configurations and preserves the request timeout");
                Check([client updateReplyStyleForConfig:changed] && [client canReuseWithConfig:changed],@"style-only change preserves the current transport");
                NSMutableDictionary *credentialChange=[changed mutableCopy]; credentialChange[@"genKey"]=@"replacement-key";
                Check(![client updateReplyStyleForConfig:credentialChange] && [client canReuseWithConfig:changed],@"credential change must create a new transport");
                [client testConnection:^(BOOL repeated, __unused NSString *repeatMessage) {
                    Check(repeated && requests.count==2 && [[requests[1] valueForHTTPHeaderField:@"Authorization"] isEqual:@"Bearer fake-generation-key"],@"Ant Digital sends a second request after style changes without changing credentials");
                    [client cancel];
                    Check(![client canReuseWithConfig:changed] && ![client updateReplyStyleForConfig:changed],@"Cancelled client cannot be reused");
                    dispatch_async(dispatch_get_main_queue(), ^{ Workflow(step+1); });
                }];
                return;
            }
            [client cancel]; dispatch_async(dispatch_get_main_queue(), ^{ Workflow(step+1); });
        }];
        return;
    }
    if (step==17) {
        [client testConnection:^(BOOL success, NSString *message) {
            Check(!success && [message containsString:@"HTTP 402"] && [message containsString:@"余额或可用额度不足"] && ![message containsString:@"sensitive server details"],@"Connection test explains insufficient balance without exposing the server body");
            [client cancel]; dispatch_async(dispatch_get_main_queue(), ^{ Workflow(step+1); });
        }];
        return;
    }
    if (step>=15) {
        [client analyze:@"对方：进展如何？" completion:^(NSArray *replies, NSString *message) {
            NSString *reason=step==15 ? @"HTTP 401" : @"没有返回可用的回复文本";
            Check(!replies.count && [message containsString:reason] && ![message containsString:@"JEV"],@"Generation failure explains the real reason when JEV is disabled");
            Check(requests.count==1 && [((NSURLRequest *)requests.firstObject).URL.host isEqual:@"gen.example"],@"Failed draft with JEV off contacts only the generation endpoint");
            [client cancel]; dispatch_async(dispatch_get_main_queue(), ^{ Workflow(step+1); });
        }];
        return;
    }
    if (step>=11) {
        [client testJudgeConnection:^(BOOL success, NSString *message) {
            if (step==11) Check(success && [message containsString:@"问进度"] && [message containsString:@"2.0/9"],@"JEV test works while disabled and validates judgment");
            if (step==12) Check(!success && [message containsString:@"401"] && [message containsString:@"JEV Key"],@"JEV test reports authentication failure");
            if (step==13) Check(!success && [message containsString:@"有效的意图和风险"],@"JEV test rejects incomplete success response");
            if (step==14) Check(!success && requests.count==0,@"JEV test rejects a missing Key locally");
            else {
                Check(requests.count==1 && [((NSURLRequest *)requests.firstObject).URL.path isEqual:@"/v1/systemone"],@"JEV test sends only one System One request");
                NSURLRequest *request=requests.firstObject;
                Check([[request valueForHTTPHeaderField:@"Authorization"] isEqual:@"Bearer fake-judge-key"] && ![request valueForHTTPHeaderField:@"x-openai-actor-authorization"],@"JEV test sends only the JEV credential");
                NSDictionary *body=RequestJSON(0);
                Check([body[@"model"] isEqual:@"jev-latest"] && [body[@"state"] isEqual:@"连接测试：请问这个任务进展如何？"] && [body[@"questions"] count]==2,@"JEV test uses fixed text and the production question types");
            }
            [client cancel]; dispatch_async(dispatch_get_main_queue(), ^{ Workflow(step+1); });
        }];
        return;
    }
    if (step>=7) {
        [client testConnection:^(BOOL success, NSString *message) {
            if (step==7) Check(success && [message containsString:@"连接成功"],@"connection test validates model output");
            if (step==8) Check(!success && [message containsString:@"403"] && ![message containsString:@"连接成功"] && [message containsString:@"连接失败"],@"connection test reports forbidden");
            if (step==10) Check(!success && [message containsString:@"client_not_allowed"] && ![message containsString:@"sensitive server details"],@"client restriction explained without raw error dump");
            if (step==9) Check(!success,@"connection test rejects malformed output");
            Check(requests.count==1,@"connection test never calls judge even if enabled");
            NSString *input = RequestJSON(0)[@"input"][0][@"content"][0][@"text"];
            Check([input isEqual:@"连接测试：你好，请给出简短回复。"],@"connection test uses fixed input");
            [client cancel]; dispatch_async(dispatch_get_main_queue(), ^{ Workflow(step+1); });
        }];
        return;
    }
    NSString *conversation=step==5 ? @"我：还在弄\n对方：进展如何？" : @"对方：进展如何？";
    [client analyze:conversation completion:^(NSArray *replies, NSString *status) {
        if (step==0) {
            Check(replies.count==3 && [replies.firstObject isEqual:@"收到，稍后回复"],@"JEV judgment -> generation -> ranking");
            Check(requests.count==3,@"three stage request count");
            NSURLRequest *judgeRequest = requests[0];
            NSURLRequest *rankRequest = requests[2];
            Check([judgeRequest.URL.absoluteString isEqual:@"https://jevmodel.org/v1/systemone"] && [rankRequest.URL isEqual:judgeRequest.URL],@"JEV System One endpoint");
            Check([judgeRequest.HTTPMethod isEqual:@"POST"] && [[judgeRequest valueForHTTPHeaderField:@"Content-Type"] isEqual:@"application/json"],@"JEV System One POST and JSON headers");
            Check([requests[0] valueForHTTPHeaderField:@"Authorization"] && [[requests[0] valueForHTTPHeaderField:@"Authorization"] isEqual:@"Bearer fake-judge-key"],@"judge key isolated");
            Check([[requests[1] valueForHTTPHeaderField:@"Authorization"] isEqual:@"Bearer fake-generation-key"],@"generation key isolated");
            NSDictionary *judgeBody = RequestJSON(0);
            Check(!judgeBody[@"thinking"] && !judgeBody[@"enable_thinking"],@"JEV payload is unaffected by generation settings");
            Check([judgeBody[@"model"] isEqual:@"jev-latest"] && [judgeBody[@"state"] isEqual:@"对方：进展如何？"] && [judgeBody[@"questions"][@"intent"][@"type"] isEqual:@"choice"] && [judgeBody[@"questions"][@"risk"][@"type"] isEqual:@"score"],@"JEV System One request payload");
            Check([RequestJSON(2)[@"questions"][@"best"][@"criteria"] count] == 3 && [[rankRequest valueForHTTPHeaderField:@"Authorization"] isEqual:@"Bearer fake-judge-key"],@"JEV ranking carries candidates and judge credential");
            NSString *prompt = RequestJSON(1)[@"messages"][0][@"content"];
            Check([prompt containsString:@"平和地说清能做什么"] && [prompt containsString:@"三条候选保持同一风格"],@"generation prompt keeps selected style across candidates");
        } else if (step==1) {
            Check(replies.count==3 && [status containsString:@"仅生成"],@"judge failure falls back with notice");
            Check(requests.count==2,@"no rank request after judge failure");
        } else if (step==2) Check(replies.count==0 && [status containsString:@"401"],@"auth failure shown");
        else if (step==3) Check(replies.count==0,@"malformed generation response rejected");
        else if (step==4) Check(replies.count==0 && [status containsString:@"超时"],@"timeout shown");
        else if(step==6 || step>=7) {
            Check(replies.count==2,@"responses output parsed");
            Check([((NSURLRequest *)requests[0]).URL.path isEqual:@"/v1/responses"],@"responses endpoint");
            Check([[requests[0] valueForHTTPHeaderField:@"x-openai-actor-authorization"] isEqual:@"fake-actor"],@"actor header passed to generation");
        }
        else {
            Check([replies isEqual:@[@"还没弄完",@"我这边还在弄"]] && requests.count==1 && [status isEqualToString:@"已生成回复建议"],@"natural style offers two choices from one request");
            NSArray *messages=RequestJSON(0)[@"messages"];
            NSString *prompt=messages[0][@"content"];
            Check(messages.count==2 && [messages[1][@"content"] isEqual:conversation] && ![prompt containsString:@"还在弄"],@"Natural style uses the existing context without duplicating messages");
            Check([prompt containsString:@"「我：」的近期原始文字"] && [prompt containsString:@"没样本"] && [prompt containsString:@"不学群友或转写"],@"Natural style prefers verified original voice and has a grounded fallback");
            Check([prompt containsString:@"给2到3条可选回复"] && [prompt containsString:@"不编造立场或承诺"],@"natural style requests alternatives without inventing commitments");
        }
        [client cancel];
        dispatch_async(dispatch_get_main_queue(), ^{ Workflow(step+1); });
    }];
}
int main(void) { @autoreleasepool {
    Check([RPServiceURL(@"https://gen.example",NO).absoluteString isEqual:@"https://gen.example/v1/chat/completions"],@"root generation URL");
    Check([RPServiceURL(@"https://gen.example/api/v4/",NO).absoluteString isEqual:@"https://gen.example/api/v4/chat/completions"],@"custom generation prefix");
    Check([RPServiceURL(@"https://gen.example/v1/chat/completions",NO).absoluteString hasSuffix:@"/v1/chat/completions"],@"full generation URL");
    Check([RPServiceURL(@"https://judge.example/v1",YES).absoluteString hasSuffix:@"/v1/systemone"],@"judge version URL");
    Check([RPServiceURL(@"https://jevmodel.org/v1/systemone",YES).absoluteString isEqual:@"https://jevmodel.org/v1/systemone"],@"JEV default action URL");
    Check([RPServiceURL(@"https://judge.example/api/alpha/decisions",YES).absoluteString hasSuffix:@"/decisions"],@"judge gateway URL");
    Check(RPServiceURL(@"http://bad.example",NO)==nil && RPServiceURL(@"https://u:p@bad.example",NO)==nil && RPServiceURL(@"https://bad.example?key=x",NO)==nil,@"unsafe endpoint forms rejected");
    Check(RPReplyLines(@"1. “好的”\n2. 好的\n3. 收到\n4. 明白").count==3,@"number and quote cleaning with dedup");
    Check(RPJudgeResult(@{@"answers":@{@"intent":@{@"choice":@"闲聊"},@"risk":@{@"score":@99}}})==nil,@"out of range risk rejected");
    Check(RPJudgeResult(@{@"answers":@[]})==nil,@"invalid judge structure rejected");
    NSArray *original=@[@"A",@"B"];
    Check([RPRankReplies(original,@{@"answers":@{@"best":@{@"probabilities":@{@"A":@0.5}}}}) isEqual:original],@"incomplete ranking preserves all replies");
    Check(RPBoundSessionMatches(@"A",@"A",2,2),@"same session route allowed");
    Check(!RPBoundSessionMatches(@"A",@"B",2,2),@"changed session rejected");
    Check(!RPBoundSessionMatches(@"A",@"A",2,3),@"route or background epoch change rejected");
    Check(!RPBoundSessionMatches(nil,nil,2,2),@"unknown async session rejected");
    Check([RPGenerationURL(@"https://gen.example",YES).path isEqual:@"/v1/responses"],@"responses root URL");
    Check([RPGenerationURL(@"https://gen.example/responses",YES).path isEqual:@"/responses"],@"explicit responses path retained");
    Check(RPGenerationURL(@"https://gen.example/v1/chat/completions",YES)==nil,@"protocol path mismatch rejected");
    Check(RPResponseText(@{@"output":@[@{@"type":@"reasoning",@"content":@"secret"}]})==nil,@"reasoning never used as reply");
    Workflow(0);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,20*NSEC_PER_SEC),dispatch_get_main_queue(),^{ NSLog(@"FAIL test deadline"); exit(2); });
    dispatch_main();
} }
