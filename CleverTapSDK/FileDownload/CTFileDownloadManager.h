#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// The CTFileDownloadManager class is now implemented in Swift (CTFileDownloadManager.swift) and is
// visible to ObjC consumers through the generated CleverTapSDK-Swift.h. This header remains only to
// vend the completion-block typedefs that ObjC consumers (CTFileDownloader, CTFileDownloaderMock)
// still reference; it will go away once CTFileDownloader is migrated too.
typedef void(^CTFilesDownloadCompletedBlock)(NSDictionary<NSString *, NSNumber *> *status);
typedef void(^CTFilesDeleteCompletedBlock)(NSDictionary<NSString *, NSNumber *> *status);
typedef void(^CTFilesRemoveCompletedBlock)(NSDictionary<NSString *, NSNumber *> *status);
typedef void (^DownloadCompletionHandler)(NSURL *url, BOOL success);

NS_ASSUME_NONNULL_END
