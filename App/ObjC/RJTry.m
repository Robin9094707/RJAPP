#import "RJTry.h"
NSError * _Nullable RJCatching(void (NS_NOESCAPE ^work)(void)) {
    @try { work(); return nil; }
    @catch (NSException *exception) {
        return [NSError errorWithDomain:@"RJLove.Audio" code:1 userInfo:@{NSLocalizedDescriptionKey: exception.reason ?: exception.name}];
    }
}
