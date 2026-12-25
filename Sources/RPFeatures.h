#import <Foundation/Foundation.h>
FOUNDATION_EXPORT NSArray<NSDictionary *> *RPMergeHistory(NSArray *old, NSArray *fresh, NSUInteger limit);
FOUNDATION_EXPORT NSString *RPContext(NSArray<NSDictionary *> *records, NSString *session);
FOUNDATION_EXPORT BOOL RPMessageHasContext(NSDictionary *record);
FOUNDATION_EXPORT NSString *const RPOCRTextPrefix;
FOUNDATION_EXPORT NSString *RPReplyStateFingerprint(NSArray<NSDictionary *> *records, NSString *session);
FOUNDATION_EXPORT BOOL RPIsIncomingMessage(NSDictionary *record, NSString *session);
FOUNDATION_EXPORT BOOL RPReplyInputMatches(NSDictionary *previousMessage, NSString *previousContext, NSDictionary *currentMessage, NSString *currentContext);
FOUNDATION_EXPORT NSString *RPReplyContext(NSArray<NSDictionary *> *records, NSString *session);
FOUNDATION_EXPORT NSString *RPTimedReplyContext(NSArray<NSDictionary *> *records, NSString *session, NSTimeInterval *tokenizerDuration);
FOUNDATION_EXPORT NSString *RPLinkText(NSString *xml);
FOUNDATION_EXPORT BOOL RPReserveUsage(BOOL builtin, NSString **token);
FOUNDATION_EXPORT void RPFinishUsage(NSString *token, BOOL success);
FOUNDATION_EXPORT NSUInteger RPUsageCount(void);
FOUNDATION_EXPORT const NSUInteger RPUsageLimit;
