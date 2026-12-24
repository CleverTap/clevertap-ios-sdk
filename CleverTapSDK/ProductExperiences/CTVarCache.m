#import "CTVarCache.h"
#import "CTUtils.h"
#import "CTConstants.h"
#import "CTPreferences.h"
#import "CTEncryptionManager.h"
#if __has_include(<CleverTapSDK/CleverTapSDK-Swift.h>)
#import <CleverTapSDK/CleverTapSDK-Swift.h>
#else
#import "CleverTapSDK-Swift.h"
#endif

@interface CTVarCache()
// Guarded by diffsLock: define writes them and getters read them on any thread.
@property (strong, nonatomic) NSMutableDictionary<NSString *, id> *valuesFromClient;
@property (strong, nonatomic) id merged;
@property (strong, nonatomic) NSDictionary<NSString *, id> *diffs;
@property (strong, nonatomic) NSObject *diffsLock;   // dedicated monitor for all diffs access
// Guarded by varsLock only.
@property (strong, nonatomic) NSMutableDictionary<NSString *, CTVar *> *vars;
@property (strong, nonatomic) NSObject *varsLock;
// Serializes define with applyVariableDiffs:, so a new var never misses an update.
@property (strong, nonatomic) NSObject *updateLock;

@property (strong, nonatomic) CacheUpdateBlock updateBlock;
@property (nonatomic, strong) CleverTapInstanceConfig *config;
@property (nonatomic, strong) CTDeviceInfo *deviceInfo;
@property (nonatomic, strong) CTFileDownloader *fileDownloader;
@property (strong, nonatomic) NSMutableDictionary<NSString *, id> *fileVarsInDownload;
@property (nonatomic, assign) CleverTapEncryptionLevel encryptionLevel;
@property (nonatomic, assign) CleverTapEncryptionLevel previousEncryptionLevel;
@end

@implementation CTVarCache

+ (id)ownedCopyOfValue:(id)value {
    if ([value isKindOfClass:[NSDictionary class]]) {
        NSDictionary *source = value;
        NSMutableDictionary *copy = [NSMutableDictionary dictionaryWithCapacity:source.count];
        [source enumerateKeysAndObjectsUsingBlock:^(id key, id obj, BOOL *stop) {
            copy[key] = [self ownedCopyOfValue:obj];
        }];
        return copy;
    }
    if ([value isKindOfClass:[NSString class]]) {
        return [value copy];
    }
    return value;
}

- (instancetype)initWithConfig:(CleverTapInstanceConfig *)config 
                    deviceInfo:(CTDeviceInfo*)deviceInfo
                fileDownloader:(CTFileDownloader *)fileDownloader {
    if ((self = [super init])) {
        self.config = config;
        self.deviceInfo = deviceInfo;
        self.fileDownloader = fileDownloader;
        self.encryptionLevel = config.encryptionLevel;
        self.previousEncryptionLevel = config.cryptManager.previousEncryptionLevel;
        [self initialize];
    }
    return self;
}

- (void)initialize {
    self.diffsLock = [NSObject new];
    self.varsLock = [NSObject new];
    self.updateLock = [NSObject new];
    self.vars = [NSMutableDictionary dictionary];
    self.diffs = @{};
    self.valuesFromClient = [NSMutableDictionary dictionary];
    self.hasVarsRequestCompleted = NO;
    self.hasPendingDownloads = NO;
    self.fileVarsInDownload = [NSMutableDictionary dictionary];
}

- (NSArray *)getNameComponents:(NSString *)name {
    NSArray *nameComponents = [name componentsSeparatedByString:@"."];
    return nameComponents;
}

- (id)traverse:(id)collection withKey:(id)key autoInsert:(BOOL)autoInsert {
    id result = nil;
    if ([collection respondsToSelector:@selector(objectForKey:)]) {
        result = [collection objectForKey:key];
        if (autoInsert && !result && [key isKindOfClass:NSString.class]) {
            result = [NSMutableDictionary dictionary];
            [collection setObject:result forKey:key];
        }
    }
    
    if ([result isKindOfClass:[NSNull class]]) {
        return nil;
    }
    
    return result;
}

// Updates a JSON structure of variable values
- (void)updateValues:(NSString *)name
      nameComponents:(NSArray *)nameComponents
               value:(id)value
              values:(NSMutableDictionary *)values
{
    if (value) {
        id valuesPtr = values;
        for (int i = 0; i < nameComponents.count - 1; i++) {
            valuesPtr = [self traverse:valuesPtr withKey:nameComponents[i] autoInsert:YES];
        }
        
        // Make the value mutable. That way, if we add a dictionary variable,
        // we can still add subvariables.
        if ([value isKindOfClass:NSDictionary.class] &&
            [value class] != [NSMutableDictionary class]) {
            value = [NSMutableDictionary dictionaryWithDictionary:value];
        }
        
        // Do not override variable dictionary values. If value is dictionary and
        // already registered variable value is a dictionary, merge them.
        // If values are not dictionaries, check if value from another variable will be overridden and log it.
        id currentValue = valuesPtr[nameComponents.lastObject];
        if (currentValue && [currentValue isKindOfClass:NSDictionary.class] && [value isKindOfClass:NSMutableDictionary.class]) {
            // Merge all entries from both dictionaries. NSMutableDictionary addEntriesFromDictionary: will not work for nested dictionaries.
            value = [ContentMerger mergeWithVars:value diff:currentValue];
        } else if (currentValue && ![currentValue isEqual:value]) {
            CleverTapLogInfo(self.config.logLevel, @"%@: Variable with name: %@ will override value: %@, with new value: %@.", self, name, currentValue, value);
        }
        
        [valuesPtr setObject:value forKey:nameComponents.lastObject];
    }
}

// Merge default variable value with VarCache.merged value
// This is neccessary if variable was registered after VarCache.applyVariableDiffs
// Call with diffsLock held.
- (void)mergeVariable:(CTVar * _Nonnull)var {
    if (!self.merged || ![self.merged isKindOfClass:[NSMutableDictionary class]]) {
        return;
    }
    
    NSString *firstComponent = var.nameComponents.firstObject;
    id defaultValue = [self.valuesFromClient objectForKey:firstComponent];
    id mergedValue = [self.merged objectForKey:firstComponent];
    
    BOOL shouldMerge = (!defaultValue && mergedValue) ||
    (defaultValue && ![defaultValue isEqual:mergedValue]);
    if (shouldMerge) {
        id newValue = [ContentMerger mergeWithVars:defaultValue diff:mergedValue];
        if (newValue == nil) {
            return;
        }
        [self.merged setObject:newValue forKey:firstComponent];
    }
}

- (void)registerVariable:(CTVar *)var {
    @synchronized (self.varsLock) {
        [self.vars setObject:var forKey:var.name];
    }

    // Copy the snapshot, not the host's object. A copy again, because define changes
    // valuesFromClient in place and varsPayload reads the snapshot without a lock.
    id defaultValue = var.defaultValueSnapshot;
    @try {
        defaultValue = [CTVarCache ownedCopyOfValue:defaultValue];
    } @catch (NSException *e) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Could not copy the default value of variable: %@", self, var.name);
    }

    @synchronized (self.diffsLock) {
        [self updateValues:var.name
            nameComponents:var.nameComponents
                     value:defaultValue
                    values:self.valuesFromClient];

        [self mergeVariable:var];
    }

    // Getters return copies, so refresh parent vars to show the new sub-variable.
    // Done outside diffsLock, because update can run host callbacks.
    NSMutableString *name = [[NSMutableString alloc] initWithString:var.nameComponents.firstObject];
    for (int i = 1; i < var.nameComponents.count; i++) {
        [[self getVariable:name] update];
        [name appendFormat:@".%@", var.nameComponents[i]];
    }
}

- (CTVar *)variableNamed:(NSString *)name orAdd:(CTVar * _Nullable (^)(void))create {
    @synchronized (self.updateLock) {
        CTVar *existing = [self getVariable:name];
        if (existing) {
            return existing;
        }
        return create();
    }
}

- (CTVar *)getVariable:(NSString *)name {
    @synchronized (self.varsLock) {
        return [self.vars objectForKey:name];
    }
}

// defineVar: can add to vars from another thread, so enumerate a snapshot.
- (NSDictionary<NSString *, CTVar *> *)varsCopy {
    @synchronized (self.varsLock) {
        return [self.vars copy];
    }
}

- (id)getMergedValue:(NSString *)name {
    NSArray *components = [self getNameComponents:name];
    id value = [self getMergedValueFromComponentArray:components];
    if ([value conformsToProtocol:@protocol(NSCopying)] && [value respondsToSelector:@selector(copyWithZone:)]) {
        if ([value respondsToSelector:@selector(mutableCopyWithZone:)]) {
            return [value mutableCopy];
        }
        return [value copy];
    }
    
    return value;
}

- (id)getValueFromComponentArray:(NSArray *) components fromDict:(NSDictionary *)values {
    id mergedPtr = values;
    for (id component in components) {
        mergedPtr = [self traverse:mergedPtr withKey:component autoInsert:NO];
    }
    return mergedPtr;
}

// Returns a copy. define can change these dictionaries in place on another thread.
- (id)getMergedValueFromComponentArray:(NSArray *)components {
    @synchronized (self.diffsLock) {
        id value = [self getValueFromComponentArray:components fromDict:self.merged ? self.merged : self.valuesFromClient];
        return [CTVarCache ownedCopyOfValue:value];
    }
}

- (void)loadDiffs {
    @try {
        NSString *fileName = [self dataArchiveFileName];
        NSString *filePath = [CTPreferences filePathfromFileName:fileName];
        NSData *diffsData = [NSData dataWithContentsOfFile:filePath];
        if (!diffsData) {
            [self applyVariableDiffs:@{}];
            return;
        }
        NSKeyedUnarchiver *unarchiver;
        if (@available(iOS 12.0, tvOS 11.0, *)) {
            NSError *error = nil;
            unarchiver = [[NSKeyedUnarchiver alloc] initForReadingFromData:diffsData error:&error];
            if (error != nil) {
                CleverTapLogDebug(self.config.logLevel, @"%@: Error while loading variables: %@", self, error.localizedDescription);
                return;
            }
            unarchiver.requiresSecureCoding = NO;
        } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            unarchiver = [[NSKeyedUnarchiver alloc] initForReadingWithData:diffsData];
#pragma clang diagnostic pop
        }
        NSDictionary *loadedDiffs = (NSDictionary *) [unarchiver decodeObjectForKey:CLEVERTAP_DEFAULTS_VARIABLES_KEY];
        
        // Decrypt diffs if they were encrypted
        NSDictionary *diffs = [self decryptDiffsIfNeeded:loadedDiffs];
        
        [self applyVariableDiffs:diffs];
    } @catch (NSException *exception) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Error while loading variables: %@", self, exception.debugDescription);
    }
}

- (void)saveDiffs {
    // Handle encryption level migration if needed
    if (self.encryptionLevel != self.previousEncryptionLevel) {
        [self migrateVariablesEncryption];
        self.previousEncryptionLevel = self.encryptionLevel; // Update to prevent repeated migration
    }
    
    // Stores the variables on the device in case we don't have a connection.
    // Restores next time when the app is opened.
    // Take a private snapshot under the lock so the archiver never encodes the
    // live diffs container while another thread reassigns/releases it. The values
    // are plist types built once by unflatten and never mutated in place, so a
    // one-level copyItems snapshot is sufficient to make encoding race-free.
    NSDictionary *diffsCopy;
    @synchronized (self.diffsLock) {
        diffsCopy = [[NSDictionary alloc] initWithDictionary:(self.diffs ?: @{}) copyItems:YES];
    }

    // Encrypt diffs if needed before saving
    NSDictionary *diffsToSave = [self encryptDiffsIfNeeded:diffsCopy];

    NSMutableData *diffsData = [[NSMutableData alloc] init];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    NSKeyedArchiver *archiver = [[NSKeyedArchiver alloc] initForWritingWithMutableData:diffsData];
#pragma clang diagnostic pop
    [archiver encodeObject:diffsToSave forKey:CLEVERTAP_DEFAULTS_VARIABLES_KEY];
    [archiver finishEncoding];

    NSError *writeError = nil;
    NSString *fileName = [self dataArchiveFileName];
    NSString *filePath = [CTPreferences filePathfromFileName:fileName];
    NSDataWritingOptions fileProtectionOption = _config.enableFileProtection ?
    NSDataWritingFileProtectionComplete : NSDataWritingAtomic;
    [diffsData writeToFile:filePath options:fileProtectionOption error:&writeError];
    if (writeError) {
        CleverTapLogStaticInternal(@"%@ failed to write data at %@: %@", self, filePath, writeError);
    }
}

- (void)loadVariants {
    @try {
        NSString *fileName = [self dataArchiveVariantsFileName];
        NSString *filePath = [CTPreferences filePathfromFileName:fileName];
        NSData *variantsData = [NSData dataWithContentsOfFile:filePath];
        
        if (!variantsData) {
            @synchronized (self) {
                self.variants = @[];
            }
            CleverTapLogDebug(self.config.logLevel, @"%@: No cached variants found", self);
            return;
        }
        
        NSKeyedUnarchiver *unarchiver;
        if (@available(iOS 12.0, tvOS 11.0, *)) {
            NSError *error = nil;
            unarchiver = [[NSKeyedUnarchiver alloc] initForReadingFromData:variantsData error:&error];
            if (error != nil) {
                CleverTapLogDebug(self.config.logLevel, @"%@: Error loading variants: %@", self, error.localizedDescription);
                @synchronized (self) {
                    self.variants = @[];
                }
                return;
            }
            unarchiver.requiresSecureCoding = NO;
        } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            unarchiver = [[NSKeyedUnarchiver alloc] initForReadingWithData:variantsData];
#pragma clang diagnostic pop
        }
        
        NSArray *loadedVariants = (NSArray *)[unarchiver decodeObjectForKey:CLEVERTAP_DEFAULTS_VARIANTS_KEY];
        
        @synchronized (self) {
            self.variants = loadedVariants ?: @[];
        }
        
        CleverTapLogDebug(self.config.logLevel, @"%@: Loaded %lu variants from cache", self, (unsigned long)[self.variants count]);
        
    } @catch (NSException *exception) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Exception loading variants: %@", self, exception.debugDescription);
        @synchronized (self) {
            self.variants = @[];
        }
    }
}

- (NSString*)dataArchiveFileName {
    return [NSString stringWithFormat:@"clevertap-%@-%@-pe-vars.plist", _config.accountId, _deviceInfo.deviceId];
}

- (NSString*)dataArchiveVariantsFileName {
    return [NSString stringWithFormat:@"clevertap-%@-%@-pe-variants.plist", _config.accountId, _deviceInfo.deviceId];
}

- (void)applyVariableDiffs:(NSDictionary *)diffs_ {
    CleverTapLogDebug(self.config.logLevel, @"%@: Applying Variables: %@", self, diffs_);
    @synchronized (self.updateLock) {
        // Prevent overriding variables if API returns null
        // If no variables are defined, API returns {}
        if (diffs_ != nil && ![diffs_ isEqual:[NSNull null]]) {
            // We need to lock it in case multiple threads will be accessing this.
            // Store an immutable copy so the ivar never aliases a caller-held mutable dictionary.
            @synchronized (self.diffsLock) {
                self.diffs = [diffs_ copy];
                self.merged = [ContentMerger mergeWithVars:self.valuesFromClient diff:self.diffs];
            }
            
            // Update variables with new values.
            // Iterate a snapshot. A value changed callback can call defineVar: and add to vars.
            NSMutableArray *updatedFileVariables = [NSMutableArray array];
            NSDictionary<NSString *, CTVar *> *vars = [self varsCopy];
            for (NSString *name in vars) {
                CTVar *var = vars[name];
                // Always update the variable
                BOOL hasChanged = [var update];
                if (hasChanged && [var.kind isEqualToString:CT_KIND_FILE]) {
                    [updatedFileVariables addObject:var];
                }
            }
            
            NSMutableArray *fileURLs = [self fileURLs:updatedFileVariables];
            if ([fileURLs count] > 0) {
                [self setHasPendingDownloads:YES];
                [self startFileDownload:fileURLs];
            } else {
                [self.delegate triggerNoDownloadsPending];
            }
        } else {
            CleverTapLogDebug(self.config.logLevel, @"%@: No variables received from the server", self);
        }
        
        // Do NOT save diffs when loading from cache
        // Load diffs is called before vars request has been sent
        if (self.hasVarsRequestCompleted) {
            [self saveDiffs];
        }
    }
}

- (void)handleVariantsData:(NSArray<NSDictionary<NSString *, id> *> *)variantsData {
    @synchronized (self) {
        self.variants = variantsData;
    }
    
    NSMutableData *diffsData = [[NSMutableData alloc] init];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    NSKeyedArchiver *archiver = [[NSKeyedArchiver alloc] initForWritingWithMutableData:diffsData];
#pragma clang diagnostic pop
    [archiver encodeObject:variantsData forKey:CLEVERTAP_DEFAULTS_VARIANTS_KEY];
    [archiver finishEncoding];
    
    NSError *writeError = nil;
    NSString *variantsFileName = [self dataArchiveVariantsFileName];
    NSString *filePath = [CTPreferences filePathfromFileName:variantsFileName];
    NSDataWritingOptions fileProtectionOption = _config.enableFileProtection ?
    NSDataWritingFileProtectionComplete : NSDataWritingAtomic;
    [diffsData writeToFile:filePath options:fileProtectionOption error:&writeError];
    if (writeError) {
        CleverTapLogStaticInternal(@"%@ failed to write data at %@: %@", self, filePath, writeError);
    }
}

// Returns an immutable copy of the variants under the same lock the writers use,
// so a caller on another thread can never copy the array while it is being replaced.
- (NSArray<NSDictionary<NSString *, id> *> *)variantsCopy {
    @synchronized (self) {
        return [self.variants copy];
    }
}

- (void)clearUserContent {
    // Disable callbacks and wait until fetch is finished
    [self setHasVarsRequestCompleted:NO];
    
    // Clear variants for the old user
    @synchronized (self) {
        self.variants = @[];
    }
    
    // Clear Var state to allow callback invocation when server values are downloaded
    [[self varsCopy] enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull key, CTVar * _Nonnull var, BOOL * _Nonnull stop) {
        [var clearState];
    }];
}

#pragma mark - File Handling

- (void)startFileDownload:(NSMutableArray *)fileURLs {
    [self.fileDownloader downloadFiles:fileURLs withCompletionBlock:^(NSDictionary<NSString *,id> * _Nullable status) {
        NSMutableArray<NSString *> *retryURLs = [NSMutableArray new];
        // Call fileIsReady for variables whose files are downloaded.
        for (NSString *key in status.allKeys) {
            if ([status[key] boolValue]) {
                @synchronized (self) {
                    [self.fileVarsInDownload[key] triggerFileIsReady];
                    [self.fileVarsInDownload removeObjectForKey:key];
                }
            } else {
                [retryURLs addObject:key];
            }
        }
        // Retry once if a URL failed to download
        if (retryURLs.count == 0) {
            [self setHasPendingDownloads:NO];
            [self.delegate triggerNoDownloadsPending];
        } else {
            [self retryFileDownload:retryURLs];
        }
    }];
}

- (nullable NSString *)fileDownloadPath:(NSString *)fileURL {
    return [self.fileDownloader fileDownloadPath:fileURL];
}

- (BOOL)isFileAlreadyPresent:(NSString *)fileURL {
    return [self.fileDownloader isFileAlreadyPresent:fileURL andUpdateExpiryTime:YES];
}

- (NSMutableArray<NSString *> *)fileURLs:(NSArray *)fileVars {
    NSMutableArray<NSString *> *downloadURLs = [NSMutableArray new];
    for (CTVar *var in fileVars) {
        if (var.fileURL) {
            // If file is already present, call fileIsReady
            // else download the file and call fileIsReady when downloaded
            if ([self isFileAlreadyPresent:var.fileURL]) {
                [var triggerFileIsReady];
            } else {
                [downloadURLs addObject:var.fileURL];
                @synchronized (self) {
                    [self.fileVarsInDownload setObject:var forKey:var.fileURL];
                }
            }
        } else {
            // Trigger FileIsReady since the value changed to null (no override)
            [var triggerFileIsReady];
        }
    }
    
    return downloadURLs;
}

- (void)retryFileDownload:(NSMutableArray *)urls {
    [self.fileDownloader downloadFiles:urls withCompletionBlock:^(NSDictionary<NSString *,id> * _Nullable status) {
        [self setHasPendingDownloads:NO];
        for (NSString *key in status.allKeys) {
            @synchronized (self) {
                if ([status[key] boolValue]) {
                    [self.fileVarsInDownload[key] triggerFileIsReady];
                }
                [self.fileVarsInDownload removeObjectForKey:key];
            }
        }
        [self.delegate triggerNoDownloadsPending];
    }];
}

- (void)fileVarUpdated:(CTVar *)fileVar {
    NSString *url = fileVar.fileURL;
    if (!url) {
        // FileIsReady is not triggered if there is no override, fileURL is nil
        return;
    }
    
    if ([self isFileAlreadyPresent:url]) {
        [fileVar triggerFileIsReady];
    } else {
        [self.fileDownloader downloadFiles:@[url] withCompletionBlock:^(NSDictionary<NSString *,NSNumber *> * _Nonnull status) {
            if ([status[url] boolValue]) {
                [fileVar triggerFileIsReady];
            }
        }];
    }
}

- (NSDictionary *)encryptDiffsIfNeeded:(NSDictionary *)diffs {
    if (self.config.encryptionLevel != CleverTapEncryptionHigh || !self.config.cryptManager) {
        return diffs;
    }
    
    if (!diffs || [diffs count] == 0) {
        return diffs;
    }
    
    // Encrypt the entire diffs dictionary
    NSString *encryptedDiffs = [self.config.cryptManager encryptObject:diffs];
    if (encryptedDiffs) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Encrypted variable diffs for storage", self);
        return @{@"_ct_encrypted_vars": encryptedDiffs};
    }
    
    return diffs;
}

- (NSDictionary *)decryptDiffsIfNeeded:(NSDictionary *)diffs {
    if (!diffs || [diffs count] == 0) {
        return diffs;
    }
    
    // Check if this is encrypted data
    if (diffs[@"_ct_encrypted_vars"]) {
        NSString *encryptedString = diffs[@"_ct_encrypted_vars"];
        if ([self.config.cryptManager isTextAESGCMEncrypted:encryptedString]) {
            id decryptedDiffs = [self.config.cryptManager decryptObject:encryptedString];
            if (decryptedDiffs && [decryptedDiffs isKindOfClass:[NSDictionary class]]) {
                CleverTapLogDebug(self.config.logLevel, @"%@: Decrypted variable diffs from storage", self);
                return decryptedDiffs;
            }
        }
    }
    
    return diffs;
}

- (void)migrateVariablesEncryption {
    @synchronized (self.diffsLock) {
        if (!self.diffs || [self.diffs count] == 0) {
            return;
        }

        CleverTapLogStaticInternal(@"Migrating variables encryption from level %d to %d",
                                  (int)self.previousEncryptionLevel, (int)self.encryptionLevel);

        // Create mutable copy for migration
        NSMutableDictionary *migratedDiffs = [self.diffs mutableCopy];

        // Scenario 1: None/Medium → High (encrypt)
        if ((self.previousEncryptionLevel == CleverTapEncryptionNone ||
             self.previousEncryptionLevel == CleverTapEncryptionMedium) &&
            self.encryptionLevel == CleverTapEncryptionHigh) {

            // If diffs are not encrypted, they will be encrypted in saveDiffs
            CleverTapLogStaticInternal(@"Variables will be encrypted on next save");
        }

        // Scenario 2: High → None/Medium (decrypt)
        else if (self.previousEncryptionLevel == CleverTapEncryptionHigh &&
                 (self.encryptionLevel == CleverTapEncryptionNone ||
                  self.encryptionLevel == CleverTapEncryptionMedium)) {

            // If diffs are encrypted, decrypt them
            if (migratedDiffs[@"_ct_encrypted_vars"]) {
                NSDictionary *decryptedDiffs = [self decryptDiffsIfNeeded:migratedDiffs];
                if (decryptedDiffs && decryptedDiffs != migratedDiffs) {
                    self.diffs = [decryptedDiffs copy];
                    CleverTapLogStaticInternal(@"Decrypted variables for level change");
                }
            }
        }
    }
}



@end
