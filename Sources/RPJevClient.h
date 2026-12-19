#import <Foundation/Foundation.h>

FOUNDATION_EXPORT BOOL RPBoundSessionMatches(NSString *expected, NSString *current, NSUInteger epoch, NSUInteger currentEpoch);
FOUNDATION_EXPORT NSURL *RPServiceURL(NSString *base, BOOL judge);
FOUNDATION_EXPORT NSURL *RPGenerationURL(NSString *base, BOOL responses);
FOUNDATION_EXPORT NSString *RPResponseText(NSDictionary *json);
FOUNDATION_EXPORT NSArray<NSString *> *RPReplyLines(NSString *raw);
FOUNDATION_EXPORT NSDictionary *RPJudgeResult(NSDictionary *json);
FOUNDATION_EXPORT NSArray<NSString *> *RPRankReplies(NSArray<NSString *> *replies, NSDictionary *json);

// A small client for the public protocol used by Jev; not the official Jev SDK.
@interface RPJevClient : NSObject
@property(nonatomic,readonly) NSNumber *apiDuration;
@property(nonatomic,readonly,copy) NSString *generationDiagnostics;
- (instancetype)initWithConfig:(NSDictionary<NSString *, id> *)config;
- (instancetype)initWithConfig:(NSDictionary<NSString *, id> *)config configuration:(NSURLSessionConfiguration *)configuration;
- (BOOL)canReuseWithConfig:(NSDictionary<NSString *, id> *)config;
- (BOOL)updateReplyStyleForConfig:(NSDictionary<NSString *, id> *)config;
- (void)analyze:(NSString *)conversation completion:(void (^)(NSArray<NSString *> *, NSString *))completion;
- (void)testConnection:(void (^)(BOOL success, NSString *message))completion;
- (void)testJudgeConnection:(void (^)(BOOL success, NSString *message))completion;
- (void)cancel;
@end
