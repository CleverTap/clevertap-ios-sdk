#import <Foundation/Foundation.h>
#import "CTVar-Internal.h"
#import "CleverTapInstanceConfig.h"
#import "CTDeviceInfo.h"
#import "CTFileDownloader.h"

@protocol CTFileVarDelegate <NSObject>
@required
- (void)triggerNoDownloadsPending;
@end

NS_ASSUME_NONNULL_BEGIN

typedef void (^CacheUpdateBlock)(void);

NS_SWIFT_NAME(VarCache)
@interface CTVarCache : NSObject

- (instancetype)init NS_UNAVAILABLE;

/// Deep copy that shares nothing with value: dictionaries become new mutable dictionaries, strings are copied.
+ (nullable id)ownedCopyOfValue:(nullable id)value;

- (instancetype)initWithConfig:(CleverTapInstanceConfig *)config 
                    deviceInfo:(CTDeviceInfo*)deviceInfo
                fileDownloader:(CTFileDownloader *)fileDownloader;

@property (nonatomic, strong, readonly) CleverTapInstanceConfig *config;
@property (assign, nonatomic) BOOL hasVarsRequestCompleted;
@property (assign, nonatomic) BOOL hasPendingDownloads;
@property (nonatomic, weak) id<CTFileVarDelegate> delegate;
@property (nonatomic, strong) NSArray<NSDictionary<NSString *, id> *> *variants;

- (nullable NSDictionary<NSString *, id> *)diffs;
- (void)loadDiffs;
- (void)loadVariants;
- (void)applyVariableDiffs:(nullable NSDictionary<NSString *, id> *)diffs_;
- (void)handleVariantsData:(NSArray<NSDictionary<NSString *, id> *> *)variantsData;
- (NSArray<NSDictionary<NSString *, id> *> *)variantsCopy;

/// Returns the var with this name, or the one create builds. CTVar init adds it via registerVariable:.
/// Runs under the same lock as applyVariableDiffs:, so a define never lands halfway through an update.
- (nullable CTVar *)variableNamed:(NSString *)name orAdd:(CTVar * _Nullable (^)(void))create;
/// Adds the var to vars and its default to the client values. Called by CTVar init.
- (void)registerVariable:(CTVar *)var;
- (nullable CTVar *)getVariable:(NSString *)name;
/// Snapshot of the defined vars, safe to enumerate on any thread.
- (NSDictionary<NSString *, CTVar *> *)varsCopy;
- (id)getMergedValue:(NSString *)name;

- (NSArray<NSString *> *)getNameComponents:(NSString *)name;
- (nullable id)getMergedValueFromComponentArray:(NSArray<NSString *> *) components;
- (void)clearUserContent;

- (nullable NSString *)fileDownloadPath:(NSString *)fileURL;
- (BOOL)isFileAlreadyPresent:(NSString *)fileURL;
- (void)fileVarUpdated:(CTVar *)fileVar;

@end

NS_ASSUME_NONNULL_END
