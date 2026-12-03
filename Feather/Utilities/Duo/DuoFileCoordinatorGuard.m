//
//  DuoFileCoordinatorGuard.m
//  Feather Duo
//
//  Workaround for an iOS 27.2.1 (24B91034) Foundation bug where NSItemProvider's
//  _NSIPCoordinatedRead / ___coordinatedFileAccess_block_invoke passes an
//  NSFileAccessIntent whose .URL is nil into
//  -[NSFileCoordinator coordinateAccessWithIntents:queue:byAccessor:],
//  triggering an uncaught NSInvalidArgumentException inside
//  -[NSFileMultipleAccessClaim initWithPurposeID:intents:claimer:]:
//  "*** -[__NSArrayM insertObject:atIndex:]: object cannot be nil".
//
//  If any intent has a nil URL, we return a clean NSError to the accessor instead
//  of letting Foundation crash the app. All valid intents execute completely untouched.
//

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

@implementation NSFileCoordinator (DuoNilIntentGuard)

+ (void)load {
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		SEL originalSelector = @selector(coordinateAccessWithIntents:queue:byAccessor:);
		SEL swizzledSelector = @selector(duo_coordinateAccessWithIntents:queue:byAccessor:);
		
		Method originalMethod = class_getInstanceMethod(self, originalSelector);
		Method swizzledMethod = class_getInstanceMethod(self, swizzledSelector);
		if (originalMethod && swizzledMethod) {
			method_exchangeImplementations(originalMethod, swizzledMethod);
		}
	});
}

- (void)duo_coordinateAccessWithIntents:(NSArray<NSFileAccessIntent *> *)intents
								  queue:(NSOperationQueue *)queue
							 byAccessor:(void (^)(NSError * _Nullable error))accessor {
	BOOL hasInvalidIntent = NO;
	if (intents.count > 0) {
		for (NSFileAccessIntent *intent in intents) {
			if (![intent isKindOfClass:[NSFileAccessIntent class]] || intent.URL == nil) {
				hasInvalidIntent = YES;
				break;
			}
		}
	}
	
	if (hasInvalidIntent) {
		NSError *error = [NSError errorWithDomain:NSCocoaErrorDomain
											 code:NSFileReadNoSuchFileError
										 userInfo:@{
			NSLocalizedDescriptionKey: @"Dropped file URL unavailable — try re-dragging or force-restarting Files"
		}];
		if (accessor) {
			if (queue) {
				[queue addOperationWithBlock:^{
					accessor(error);
				}];
			} else {
				accessor(error);
			}
		}
		return;
	}
	
	[self duo_coordinateAccessWithIntents:intents queue:queue byAccessor:accessor];
}

@end
