#import <Foundation/Foundation.h>
@class UIView;
FOUNDATION_EXPORT NSString *RPVoiceText(id value);
FOUNDATION_EXPORT NSString *RPVoiceModelTranscript(id source);
FOUNDATION_EXPORT id RPVoiceBoundWrap(id source);
FOUNDATION_EXPORT NSString *RPVoiceIdentity(id wrap);
FOUNDATION_EXPORT NSInvocation *RPVoiceTranscriptionInvocation(id node);
FOUNDATION_EXPORT NSString *RPVoiceRequestTranscription(id source, id wrap, UIView *root);
