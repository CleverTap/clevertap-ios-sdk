//
//  CTConstants.swift
//  CleverTapSDK
//
//  The Swift home for SDK constants — the counterpart to the ObjC CTConstants.h.
//
//  Why this file exists:
//  CTConstants.h vends its constants as C `#define` macros, which Swift cannot see (string/expression
//  macros are not imported). As classes migrate from ObjC to Swift, their constants were being inlined
//  into each Swift file, scattering them and drifting from the central list. Instead, Swift-side
//  constants live here, organized into the SAME sections as CTConstants.h (`// MARK:` mirrors each
//  `#pragma mark`). Over time, as each ObjC consumer of a constant becomes Swift, the constant moves
//  from CTConstants.h into this file and the `#define` is deleted — so the two shrink/grow together and
//  eventually this file replaces CTConstants.h.
//
//  Transition rule (IMPORTANT): a constant that STILL has an ObjC consumer must stay defined in
//  CTConstants.h too (Swift can't share a `#define`); keep the two copies byte-identical until the last
//  ObjC consumer is gone, then remove the `#define`. Each entry below notes its CTConstants.h macro and,
//  where relevant, the remaining ObjC consumer. New constants a Swift file needs go HERE, not in the .h.
//
//  Access: a caseless `enum` namespace, `internal` (module-only, no @objc) — zero footprint in the
//  generated ObjC header and the distributed .swiftinterface. ObjC keeps using the CTConstants.h macros.

import Foundation

enum CTConstants {

    // MARK: - Constants for General data

    /// CLTAP_REQUEST_TIME_OUT_INTERVAL (10). The shared request timeout. STILL in CTConstants.h — used by
    /// CTRequestSender.m (ObjC); keep both in sync until that consumer is Swift.
    static let requestTimeout: TimeInterval = 10

    // MARK: - Constants for File Assets

    static let fileUrlsExpiryDict = "file_urls_expiry_dict"                          // CLTAP_FILE_URLS_EXPIRY_DICT
    static let fileAssetsLastDeletedTs = "cs_file_assets_last_deleted_timestamp"     // CLTAP_FILE_ASSETS_LAST_DELETED_TS
    static let fileExpiryOffset = 60 * 60 * 24 * 7 * 2                               // CLTAP_FILE_EXPIRY_OFFSET (2 weeks)
    static let fileResourceTimeout: TimeInterval = 25                               // CLTAP_FILE_RESOURCE_TIME_OUT_INTERVAL
    static let fileMaxConcurrency = 10                                              // CLTAP_FILE_MAX_CONCURRENCY_COUNT
    static let filesDirectoryName = "CleverTap_Files"                               // CLTAP_FILES_DIRECTORY_NAME

    // MARK: - Constants for In-App Notifications

    // Legacy SDWebImage client-side in-app asset preference keys — read only by CTFileDownloader's
    // one-time removeLegacyAssets cleanup.
    static let csInAppActiveAssets = "cs_inapp_active_assets"                        // CLTAP_PREFS_CS_INAPP_ACTIVE_ASSETS
    static let csInAppInactiveAssets = "cs_inapp_inactive_assets"                    // CLTAP_PREFS_CS_INAPP_INACTIVE_ASSETS
    static let csInAppAssetsLastDeletedTs = "cs_inapp_assets_last_deleted_timestamp" // CLTAP_PREFS_CS_INAPP_ASSETS_LAST_DELETED_TS
}
