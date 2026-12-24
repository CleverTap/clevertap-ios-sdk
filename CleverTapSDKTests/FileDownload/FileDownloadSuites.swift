//
//  FileDownloadSuites.swift
//  CleverTapSDKTests
//
//  Shared serialized PARENT for the two file-download suites. Both touch the same on-disk
//  CleverTap_Files directory and the same HTTP stubs, and each wipes that directory in init/deinit.
//  `.serialized` only serializes a suite *within itself*, so two separate top-level suites still run
//  in parallel — one could clear the shared directory mid-download in the other. Nesting both under
//  this `.serialized` parent serializes them relative to each other, eliminating that race.
//

import Testing

@Suite(.serialized)
enum FileDownloadSuites {}
