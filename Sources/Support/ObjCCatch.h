#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// O AVFoundation avisa alguns erros com exceções de Objective-C, que o Swift não
// consegue pegar e que fechariam o app. Isto transforma a exceção em texto.
@interface ObjCCatch : NSObject
+ (nullable NSString *)run:(void (NS_NOESCAPE ^)(void))block;
@end

NS_ASSUME_NONNULL_END
