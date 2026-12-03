#import <Foundation/Foundation.h>

// Internal, non-secret namespace. All mutable state is main-queue confined;
// file IO runs on one utility serial queue. URLs are borrowed, never UI-owned.
@interface LBMemosDiskCache : NSObject
@property (nonatomic, readonly) NSNumber *userID;
@property (nonatomic, readonly) NSDictionary<NSString *, NSArray *> *snapshots;
@property (nonatomic, readonly) NSDictionary<NSString *, NSString *> *validators;
- (void)replaceState:(NSString *)state rows:(NSArray *)rows validator:(NSString *)etag done:(void (^)(NSError *error))done;
+ (NSString *)fingerprint:(NSDictionary *)resource;
// Read-only UID binding keyed by the active gateway, site, subject and Memos instance.
// Loading a binding never validates writes.
+ (void)loadOwnerBindingForScope:(NSString *)scope done:(void (^)(NSNumber *uid))done;
+ (void)saveOwnerBindingForScope:(NSString *)scope userID:(NSNumber *)uid done:(void (^)(NSError *error))done;
+ (void)revokeOwnerBindingForScope:(NSString *)scope;
+ (void)removeLegacyCredentialBindings;
- (BOOL)initialPullComplete;
- (void)markInitialPullComplete:(void (^)(NSError *error))done;
- (instancetype)initWithBase:(NSString *)canonicalBase userID:(NSNumber *)userID;
// Retire this instance immediately without deleting persistent data. Instances
// for the same namespace share one serial IO queue across reset/replacement.
- (void)invalidate;
- (void)load:(void (^)(NSError *error))done;
- (void)replaceState:(NSString *)state rows:(NSArray *)rows done:(void (^)(NSError *error))done;
// Atomic two-state commit; prune only if this commit succeeds.
- (void)reconcileNormal:(NSArray *)normal archived:(NSArray *)archived done:(void (^)(NSError *error))done;
- (void)patchMemo:(NSDictionary *)memo deletedID:(NSNumber *)identifier done:(void (^)(NSError *error))done;
- (NSURL *)resourceURL:(NSDictionary *)resource;
- (void)invalidateResource:(NSDictionary *)resource done:(void (^)(void))done;
- (void)checkCapacityForResource:(NSDictionary *)resource done:(void (^)(NSError *error))done;
// Takes ownership of the staging file even on failure; atomically installs it.
- (void)installFile:(NSURL *)file resource:(NSDictionary *)resource isCurrent:(BOOL (^)(void))isCurrent done:(void (^)(NSURL *url, NSError *error))done;
@end
