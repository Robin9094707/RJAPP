#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
/// Runs `work` and turns an Objective-C exception into an error. AVAudioEngine reports a changed
/// microphone or speaker that way, and Swift cannot catch it.
FOUNDATION_EXPORT NSError * _Nullable RJCatching(void (NS_NOESCAPE ^work)(void));
NS_ASSUME_NONNULL_END
