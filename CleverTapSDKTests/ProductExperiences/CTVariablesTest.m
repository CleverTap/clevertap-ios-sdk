//
//  CTVariablesTest.m
//  CleverTapSDKTests
//
//  Created by Nikola Zagorchev on 26.03.23.
//  Copyright © 2023 CleverTap. All rights reserved.
//

#import <Foundation/Foundation.h>
#import <XCTest/XCTest.h>
#import "CTVariables+Tests.h"
#import "CTVarCacheMock.h"
#import "CTVariables.h"
#import "CTPreferences.h"
#import "CTConstants.h"
#import "CTFileDownloaderMock.h"
#import "CTFileDownloader+Tests.h"
#import "CTFileDownloadTestHelper.h"

// A dictionary that throws when enumerated, like one being changed on another thread.
@interface CTThrowingDictionary : NSDictionary
@end

@implementation CTThrowingDictionary
- (NSUInteger)count { return 0; }
- (id)objectForKey:(id)key { return nil; }
- (NSEnumerator *)keyEnumerator { return [@[] objectEnumerator]; }
- (void)enumerateKeysAndObjectsUsingBlock:(void (NS_NOESCAPE ^)(id key, id obj, BOOL *stop))block {
    @throw [NSException exceptionWithName:NSGenericException reason:@"mutated while enumerated" userInfo:nil];
}
@end

@interface CTVariablesTest : XCTestCase

@property(strong, nonatomic) CTVariables *variables;
@property (nonatomic, strong) CTFileDownloaderMock *fileDownloader;
@property (nonatomic, strong) CTFileDownloadTestHelper *fileDownloadHelper;

@end

@implementation CTVariablesTest

- (void)setUp {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"id" accountToken:@"token" accountRegion:@"eu"];
    CTDeviceInfo *deviceInfo = [[CTDeviceInfo alloc] initWithConfig:config andCleverTapID:@"test"];
    self.fileDownloader = [[CTFileDownloaderMock alloc] initWithConfig:config];
    CTVarCacheMock *varCache = [[CTVarCacheMock alloc] initWithConfig:config deviceInfo:deviceInfo fileDownloader:self.fileDownloader];
    self.variables = [[CTVariables alloc] initWithConfig:config deviceInfo:deviceInfo varCache:varCache];
    
    self.fileDownloadHelper = [CTFileDownloadTestHelper new];
    [self.fileDownloadHelper addHTTPStub];
}

- (void)tearDown {
    self.variables = nil;
    [self.fileDownloadHelper removeStub];
    [self.fileDownloadHelper cleanUpFiles:self.fileDownloader forTest:self];
}

- (void)testVarCacheNotNil {
    XCTAssertNotNil(self.variables.varCache);
}

#pragma mark Sync Variables
- (void)testSyncVars {
    NSString *varName = @"var1";
    NSString *varValue = @"value1";
    
    CTVar *definedVar = [self.variables define:varName with:varValue kind:CT_KIND_STRING];
    
    NSDictionary *payload = [self.variables varsPayload];
    
    XCTAssertEqualObjects(payload[@"type"], CT_PE_VARS_PAYLOAD_TYPE);
    NSDictionary *vars = [payload objectForKey:CT_PE_VARS_PAYLOAD_KEY];
    NSDictionary *titleMap = [vars objectForKey:varName];
    XCTAssertEqualObjects(titleMap[CT_PE_DEFAULT_VALUE], varValue);
    XCTAssertEqualObjects(titleMap[CT_PE_VAR_TYPE], definedVar.kind);
}

- (void)testSyncVarsComplex {
    [self.variables define:@"var1" with:@"value1" kind:CT_KIND_STRING];
    [self.variables define:@"var2.var22" with:@"value2" kind:CT_KIND_STRING];
    [self.variables define:@"var3" with:@YES kind:CT_KIND_BOOLEAN];
    [self.variables define:@"var4" with:@1234 kind:CT_KIND_INT];
    [self.variables define:@"var5" with:@12.34 kind:CT_KIND_FLOAT];
    [self.variables define:@"var6" with:@{
        @"var7": @"value7",
        @"var8": @"value8"
    } kind:CT_KIND_DICTIONARY];
    
    NSDictionary *expected = @{
        @"type": @"varsPayload",
        @"vars": @{
            @"var1": @{
                @"defaultValue": @"value1",
                @"type": @"string"
            },
            @"var2.var22": @{
                @"defaultValue": @"value2",
                @"type": @"string"
            },
            @"var3": @{
                @"defaultValue": @1,
                @"type": @"boolean"
            },
            @"var4": @{
                @"defaultValue": @1234,
                @"type": @"number"
            },
            @"var5": @{
                @"defaultValue": @12.34,
                @"type": @"number"
            },
            @"var6.var7": @{
                @"defaultValue": @"value7",
            },
            @"var6.var8": @{
                @"defaultValue": @"value8",
            },
        }
    };
    
    NSDictionary *actual = [self.variables varsPayload];
    XCTAssertEqualObjects(actual, expected);
}

- (void)testSyncVarsWithDots {
    [self.variables define:@"var1.var2" with:@"value2" kind:CT_KIND_STRING];
    [self.variables define:@"var1.var3" with:@"value3" kind:CT_KIND_STRING];
    [self.variables define:@"var1.var4.var5" with:@YES kind:CT_KIND_BOOLEAN];
    [self.variables define:@"var1.var4.var6" with:@1234 kind:CT_KIND_INT];
    [self.variables define:@"var7.var8" with:@12.34 kind:CT_KIND_FLOAT];
    
    NSDictionary *expected = @{
        @"type": @"varsPayload",
        @"vars": @{
            @"var1.var2": @{
                @"defaultValue": @"value2",
                @"type": @"string"
            },
            @"var1.var3": @{
                @"defaultValue": @"value3",
                @"type": @"string"
            },
            @"var1.var4.var5": @{
                @"defaultValue": @1,
                @"type": @"boolean"
            },
            @"var1.var4.var6": @{
                @"defaultValue": @1234,
                @"type": @"number"
            },
            @"var7.var8": @{
                @"defaultValue": @12.34,
                @"type": @"number"
            }
        }
    };
    
    NSDictionary *actual = [self.variables varsPayload];
    XCTAssertEqualObjects(actual, expected);
}

- (void)testSyncVarsWithDotsAndDictionaries {
    [self.variables define:@"var1.var2" with:@"value2" kind:CT_KIND_STRING];
    [self.variables define:@"var1.var4" with:@{
        @"var5": @NO,
        @"var6": @1234
    } kind:CT_KIND_DICTIONARY];
    [self.variables define:@"var7.var8" with:@"value8" kind:CT_KIND_STRING];
    [self.variables define:@"var7" with:@{
        @"var9": @12.34
    } kind:CT_KIND_DICTIONARY];
    [self.variables define:@"var7.var10" with:@"value10" kind:CT_KIND_STRING];

    
    NSDictionary *expected = @{
        @"type": @"varsPayload",
        @"vars": @{
            @"var1.var2": @{
                @"defaultValue": @"value2",
                @"type": @"string"
            },
            @"var1.var4.var5": @{
                @"defaultValue": @0
            },
            @"var1.var4.var6": @{
                @"defaultValue": @1234
            },
            @"var7.var8": @{
                @"defaultValue": @"value8",
                @"type": @"string"
            },
            @"var7.var9": @{
                @"defaultValue": @12.34
            },
            @"var7.var10": @{
                @"defaultValue": @"value10",
                @"type": @"string"
            }
        }
    };
    
    NSDictionary *actual = [self.variables varsPayload];
    XCTAssertEqualObjects(actual, expected);
}

- (void)testSyncVarsWithInvalidArray {
    [self.variables define:@"var1" with:@"value1" kind:CT_KIND_STRING];
    [self.variables define:@"var2" with:@{
        @"var3": @[ @"arr" ],
        @"var4": @"value4"
    } kind:CT_KIND_DICTIONARY];
    
    // The array will be dropped
    NSDictionary *expected = @{
        @"type": @"varsPayload",
        @"vars": @{
            @"var1": @{
                @"defaultValue": @"value1",
                @"type": @"string"
            },
            @"var2.var4": @{
                @"defaultValue": @"value4"
            }
        }
    };
    
    NSDictionary *actual = [self.variables varsPayload];
    XCTAssertEqualObjects(actual, expected);
}

- (void)testSyncVarsWithEmpty {
    NSDictionary *expected = @{
        @"type": @"varsPayload",
        @"vars": @{}
    };
    
    NSDictionary *actual = [self.variables varsPayload];
    XCTAssertEqualObjects(actual, expected);
}

// The payload keeps the default as defined, even if the host changes its dictionary later.
- (void)testSyncVarsUsesDictionaryDefaultAsDefined {
    NSMutableDictionary *nested = [@{ @"inner": @"one" } mutableCopy];
    NSMutableDictionary *defaults = [@{ @"title": @"hello", @"nested": nested } mutableCopy];
    CTVar *var = [self.variables define:@"group" with:defaults kind:CT_KIND_DICTIONARY];
    
    defaults[@"title"] = @"changed";
    defaults[@"added"] = @"later";
    nested[@"inner"] = @"changed";
    
    NSDictionary *expected = @{
        @"group.title": @{ CT_PE_DEFAULT_VALUE: @"hello" },
        @"group.nested.inner": @{ CT_PE_DEFAULT_VALUE: @"one" }
    };
    NSDictionary *vars = [self.variables varsPayload][CT_PE_VARS_PAYLOAD_KEY];
    XCTAssertEqualObjects(vars, expected);
    XCTAssertEqual(var.defaultValue, defaults);
}

// The cached default is our own copy, so the host changing its nested dictionary later
// changes nothing the getters or applyVariableDiffs read.
- (void)testDefineStoresOwnCopyOfDictionaryDefault {
    NSMutableDictionary *nested = [@{ @"inner": @"one" } mutableCopy];
    NSMutableDictionary *defaults = [@{ @"title": @"hello", @"nested": nested } mutableCopy];
    CTVar *var = [self.variables define:@"group" with:defaults kind:CT_KIND_DICTIONARY];

    nested[@"inner"] = @"changed";
    nested[@"added"] = @"later";

    id inner = [var objectForKeyPath:@"nested", @"inner", nil];
    id added = [var objectForKeyPath:@"nested", @"added", nil];
    XCTAssertEqualObjects(inner, @"one");
    XCTAssertNil(added);
    XCTAssertEqualObjects([self.variables.varCache getMergedValue:@"group"],
                          (@{ @"title": @"hello", @"nested": @{ @"inner": @"one" } }));
}

// Getters return copies, so a sub-variable defined later must still show in its group.
- (void)testGroupValueIncludesSubVariableDefinedLater {
    CTVar *group = [self.variables define:@"group" with:@{ @"title": @"hello" } kind:CT_KIND_DICTIONARY];
    [self.variables define:@"group.count" with:@3 kind:CT_KIND_INT];

    XCTAssertEqualObjects(group.value, (@{ @"title": @"hello", @"count": @3 }));
    XCTAssertEqualObjects([group objectForKey:@"count"], @3);
}

// Defining a.b.c after the fetch refreshes every parent, not just a, so a.b listeners are notified too.
- (void)testDefineNestedVariableAfterFetchNotifiesEveryParent {
    CTVar *a = [self.variables define:@"a" with:@{ @"b": @{ @"x": @1 } } kind:CT_KIND_DICTIONARY];
    CTVar *ab = [self.variables define:@"a.b" with:@{ @"x": @1 } kind:CT_KIND_DICTIONARY];
    [self.variables handleVariablesResponse:@{}];
    __block int aCalls = 0;
    __block int abCalls = 0;
    [a onValueChanged:^{ aCalls++; }];
    [ab onValueChanged:^{ abCalls++; }];
    // onValueChanged fires once on add after the fetch, so count from here.
    aCalls = 0;
    abCalls = 0;

    [self.variables define:@"a.b.c" with:@3 kind:CT_KIND_INT];

    XCTAssertEqual(aCalls, 1);
    XCTAssertEqual(abCalls, 1);
    XCTAssertEqualObjects(ab.value, (@{ @"x": @1, @"c": @3 }));
    XCTAssertEqualObjects(a.value, (@{ @"b": @{ @"x": @1, @"c": @3 } }));
}

// A caller changing a returned value must not change the cache.
- (void)testChangingReturnedValueDoesNotChangeCache {
    CTVar *group = [self.variables define:@"group" with:@{ @"title": @"hello" } kind:CT_KIND_DICTIONARY];

    NSMutableDictionary *returned = [self.variables.varCache getMergedValueFromComponentArray:@[@"group"]];
    returned[@"title"] = @"changed";

    XCTAssertEqualObjects([group objectForKey:@"title"], @"hello");
}

// A default that cannot be copied must not stop the variable from being registered.
- (void)testDefineRegistersVariableWhenDefaultCopyThrows {
    CTVar *var = [self.variables define:@"group" with:[CTThrowingDictionary new] kind:CT_KIND_DICTIONARY];
    
    XCTAssertEqualObjects(var.kind, CT_KIND_DICTIONARY);
    XCTAssertEqual([self.variables.varCache getVariable:@"group"], var);
}

#pragma mark Unflatten Variables
- (void)testUnflattenVariables {
    NSDictionary *flat = @{
        @"a.b.c.d": @"d value",
        @"a.b.c.dd": @"dd value",
        @"a.e": @"e value",
        @"a.b.bb": @"bb value",
    };
    NSDictionary *expected = @{
        @"a": @{
            @"b": @{
                @"c": @{
                    @"d": @"d value",
                    @"dd": @"dd value"
                },
                @"bb": @"bb value"
            },
            @"e": @"e value"
        }
    };
    NSDictionary *result = [self.variables unflatten:flat];
    XCTAssertEqualObjects(result, expected);
}

- (void)testUnflattenWithFlatInput {
    NSDictionary *inputDict = @{
        @"a": @"value1",
        @"b": @123
    };
    
    NSDictionary *expectedOutput = @{
        @"a": @"value1",
        @"b": @123
    };
    
    NSDictionary *actualOutput = [self.variables unflatten:inputDict];
    XCTAssertEqualObjects(actualOutput, expectedOutput);
}

- (void)testUnflattenWithDictionaryInput {
    NSDictionary *inputDict = @{
        @"testVarName.a.b": @{
            @"defaultValue": @"value1"
        },
        @"testVarName.a.c.d": @{
            @"defaultValue": @"value2"
        },
        @"testVarName.e": @{
            @"defaultValue": @"value3"
        },
        @"testVarName.f": @{
            @"defaultValue": @"value4"
        }
    };
    
    NSDictionary *expectedOutput = @{
        @"testVarName": @{
            @"a": @{
                @"b": @{
                    @"defaultValue": @"value1"
                },
                @"c": @{
                    @"d": @{
                        @"defaultValue": @"value2"
                    }
                }
            },
            @"e": @{
                @"defaultValue": @"value3"
            },
            @"f": @{
                @"defaultValue": @"value4"
            }
        }
    };
    
    NSDictionary *actualOutput = [self.variables unflatten:inputDict];
    XCTAssertEqualObjects(actualOutput, expectedOutput);
}

- (void)testUnflattenWithEmptyInput {
    NSDictionary *inputDict = @{};
    
    NSDictionary *expectedOutput = @{};
    
    NSDictionary *actualOutput = [self.variables unflatten:inputDict];
    XCTAssertEqualObjects(actualOutput, expectedOutput);
}

- (void)testUnflattenWithInvalidDictionary {
    NSDictionary *inputDict = @{
        @"a.b.c.d": @"d value",
        @"a.b.c": @"c value",
        @"a.e": @"e value",
        @"a.b": @"b value",
    };
    
    NSDictionary *expectedOutput = @{
        @"a": @{
            @"b": @"b value",
            @"e": @"e value"
        }
    };
    
    NSDictionary *actualOutput = [self.variables unflatten:inputDict];
    XCTAssertEqualObjects(actualOutput, expectedOutput);
}

- (void)testUnflattenWithInvalidDictionaryDifferentOrder {
    NSDictionary *inputDict = @{
        @"a.b.c": @"c value",
        @"a.b.c.d": @"d value",
        @"a.e": @"e value",
        @"a.b": @"b value",
    };
    
    NSDictionary *expectedOutput = @{
        @"a": @{
            @"b": @"b value",
            @"e": @"e value"
        }
    };
    
    NSDictionary *actualOutput = [self.variables unflatten:inputDict];
    XCTAssertEqualObjects(actualOutput, expectedOutput);
}

- (void)testUnflattenWithInvalidInputArray {
    NSDictionary *inputDict = @{
        @"a": @[ @"value2" ]
    };
    
    NSDictionary *expectedOutput = @{
        @"a": @[ @"value2" ]
    };
    
    NSDictionary *actualOutput = [self.variables unflatten:inputDict];
    XCTAssertEqualObjects(actualOutput, expectedOutput);
}

#pragma mark Flatten Variables

- (void)testFlatten {
    NSDictionary *inputDict = @{
        @"Team": @{
            @"TeamName": @"Testing",
            @"Designation": @"Tester"
        },
        @"Name": @"CleverTap",
        @"EmployeeID": @123
    };
    
    NSString *varName = @"Employee";
    NSDictionary *expected = @{
        @"Employee.Team.TeamName": @{
            @"defaultValue": @"Testing"
        },
        @"Employee.Team.Designation": @{
            @"defaultValue": @"Tester"
        },
        @"Employee.Name": @{
            @"defaultValue": @"CleverTap"
        },
        @"Employee.EmployeeID": @{
            @"defaultValue": @123
        }
    };
    
    NSDictionary *result = [self.variables flatten:inputDict varName:varName];
    XCTAssertEqualObjects(result, expected);
}

- (void)testFlattenWithMultipleDictionaries {
    NSDictionary *inputDict = @{
        @"a": @{
            @"b": @"value1",
            @"c": @{
                @"d": @"value2",
                @"e": @{
                    @"f": @"value3",
                    @"g": @"value4"
                },
                @"h": @"value5"
            },
            @"i": @"value6"
        },
        @"j": @"value7",
        @"k": @{
            @"l": @"value8",
            @"m": @{
                @"n": @"value9"
            }
        }
    };
    
    NSString *varName = @"testVarName";
    NSDictionary *expected = @{
        @"testVarName.a.b": @{
            @"defaultValue": @"value1"
        },
        @"testVarName.a.c.d": @{
            @"defaultValue": @"value2"
        },
        @"testVarName.a.c.e.f": @{
            @"defaultValue": @"value3"
        },
        @"testVarName.a.c.e.g": @{
            @"defaultValue": @"value4"
        },
        @"testVarName.a.c.h": @{
            @"defaultValue": @"value5"
        },
        @"testVarName.a.i": @{
            @"defaultValue": @"value6"
        },
        @"testVarName.j": @{
            @"defaultValue": @"value7"
        },
        @"testVarName.k.l": @{
            @"defaultValue": @"value8"
        },
        @"testVarName.k.m.n": @{
            @"defaultValue": @"value9"
        },
    };
    
    NSDictionary *actual = [self.variables flatten:inputDict varName:varName];
    XCTAssertEqualObjects(actual, expected);
}

- (void)testFlattenWithEmptyInput {
    NSDictionary *inputDict = @{};
    
    NSString *varName = @"testVarName";
    NSDictionary *expectedOutput = @{};
    
    NSDictionary *actualOutput = [self.variables flatten:inputDict varName:varName];
    XCTAssertEqualObjects(actualOutput, expectedOutput);
}

- (void)testFlattenWithInvalidInputArray {
    NSDictionary *inputDict = @{
        @"a": @"value1",
        @"b": @123,
        @"c": @[ @"value2" ]
    };
    
    NSString *varName = @"testVarName";
    // The array will be dropped
    NSDictionary *expectedOutput = @{
        @"testVarName.a": @{
            @"defaultValue": @"value1"
        },
        @"testVarName.b": @{
            @"defaultValue": @123
        }
    };
    
    NSDictionary *actualOutput = [self.variables flatten:inputDict varName:varName];
    XCTAssertEqualObjects(actualOutput, expectedOutput);
}

#pragma mark Handle Response
- (void)testHandleVariablesResponse {
    XCTAssertFalse([self.variables.varCache hasVarsRequestCompleted]);
    [self.variables handleVariablesResponse:@{}];
    XCTAssertTrue([self.variables.varCache hasVarsRequestCompleted]);
    XCTAssertTrue([(CTVarCacheMock *)self.variables.varCache loadCount] == 0);
    XCTAssertTrue([(CTVarCacheMock *)self.variables.varCache applyCount] == 1);
    XCTAssertTrue([(CTVarCacheMock *)self.variables.varCache saveCount] == 1);
    
    [self.variables handleVariablesResponse:@{}];
    XCTAssertTrue([(CTVarCacheMock *)self.variables.varCache loadCount] == 0);
    XCTAssertTrue([(CTVarCacheMock *)self.variables.varCache applyCount] == 2);
    XCTAssertTrue([(CTVarCacheMock *)self.variables.varCache saveCount] == 2);
}

- (void)testHandleVariablesError {
    XCTAssertFalse([self.variables.varCache hasVarsRequestCompleted]);
    [self.variables handleVariablesError];
    XCTAssertTrue([self.variables.varCache hasVarsRequestCompleted]);
    XCTAssertTrue([(CTVarCacheMock *)self.variables.varCache loadCount] == 1);
    XCTAssertTrue([(CTVarCacheMock *)self.variables.varCache applyCount] == 1);
}

- (void)testClearContent {
    CTVar *var = [self.variables define:@"var1" with:@"value" kind:CT_KIND_STRING];
    XCTAssertFalse([self.variables.varCache hasVarsRequestCompleted]);
    [self.variables handleVariablesResponse:@{ @"var1": @"new value"}];
    XCTAssertTrue([self.variables.varCache hasVarsRequestCompleted]);
    XCTAssertTrue([var hadStarted]);
    XCTAssertTrue([var hasChanged]);

    [self.variables clearUserContent];
    
    XCTAssertFalse([var hadStarted]);
    XCTAssertFalse([var hasChanged]);
}

#pragma mark Callbacks
- (void)testOnVariablesChanged {
    XCTestExpectation *expect = [self expectationWithDescription:@"delegate"];
    XCTestExpectation *expect2 = [self expectationWithDescription:@"delegate2"];

    [self.variables onVariablesChanged:^{
        [expect fulfill];
    }];
    [self.variables onVariablesChanged:^{
        [expect2 fulfill];
    }];
    [self.variables handleVariablesResponse:@{}];
    
    [self waitForExpectations:@[expect, expect2] timeout:DISPATCH_TIME_NOW + 5.0];
}

- (void)testOnceVariablesChanged {
    XCTestExpectation *expect = [self expectationWithDescription:@"delegate"];
    [self.variables onceVariablesChanged:^{
        // Should be called once
        [expect fulfill];
    }];
    // Call twice to trigger callbacks two times
    [self.variables handleVariablesResponse:@{}];
    [self.variables handleVariablesResponse:@{}];
    
    [self waitForExpectations:@[expect] timeout:DISPATCH_TIME_NOW + 5.0];
}

- (void)testOnVariablesChangedOnError {
    XCTestExpectation *expect = [self expectationWithDescription:@"delegate"];
    [self.variables onVariablesChanged:^{
        [expect fulfill];
    }];
    [self.variables handleVariablesError];
    
    [self waitForExpectations:@[expect] timeout:DISPATCH_TIME_NOW + 5.0];
}

- (void)testFetchVariables {
    XCTestExpectation *expect = [self expectationWithDescription:@"delegate"];
    [self.variables setFetchVariablesBlock:^(BOOL success) {
        XCTAssertTrue(success);
        [expect fulfill];
    }];
    [self.variables handleVariablesResponse:@{}];
    
    [self waitForExpectations:@[expect] timeout:DISPATCH_TIME_NOW + 5.0];
}

- (void)testFetchVariablesOnError {
    XCTestExpectation *expect = [self expectationWithDescription:@"delegate"];
    [self.variables setFetchVariablesBlock:^(BOOL success) {
        XCTAssertFalse(success);
        [expect fulfill];
    }];
    [self.variables handleVariablesError];
    
    [self waitForExpectations:@[expect] timeout:DISPATCH_TIME_NOW + 5.0];
}

#pragma mark - File type vars tests

- (void)testOnceVariablesChangedAndNoDownloadsPending {
    __block int count = 0;
    [self.variables onceVariablesChangedAndNoDownloadsPending:^{
        // Should be called once
        count++;
    }];
    
    [self.variables triggerNoDownloadsPending];
    [self.variables triggerNoDownloadsPending];
    XCTAssertEqual(count, 1);
}

- (void)testOnVariablesChangedAndNoDownloadsPending {
    XCTestExpectation *expect = [self expectationWithDescription:@"delegate"];
    XCTestExpectation *expect2 = [self expectationWithDescription:@"delegate2"];

    [self.variables onVariablesChangedAndNoDownloadsPending:^{
        [expect fulfill];
    }];
    [self.variables onVariablesChangedAndNoDownloadsPending:^{
        [expect2 fulfill];
    }];
    CTVar *var1 = [self.variables define:@"var1" with:nil kind:CT_KIND_FILE];
    NSString *url = [self.fileDownloadHelper generateFileURLString];
    NSDictionary *diffs = @{
        @"var1": url
    };
    XCTAssertEqualObjects(nil, var1.value);
    [self.variables handleVariablesResponse:diffs];
    
    [self waitForExpectations:@[expect, expect2] timeout:DISPATCH_TIME_NOW + 5.0];
}

- (void)testNoDownloadsPendingCallbackWhenNoFileNeedsDownload {
    XCTestExpectation *expect = [self expectationWithDescription:@"delegate"];

    [self.variables onVariablesChangedAndNoDownloadsPending:^{
        [expect fulfill];
    }];
    CTVar *var1 = [self.variables define:@"var1" with:@1 kind:CT_KIND_INT];
    NSDictionary *diffs = @{
        @"var1": @1,
    };
    [self.variables handleVariablesResponse:diffs];
    
    [self waitForExpectations:@[expect] timeout:DISPATCH_TIME_NOW + 5.0];
    XCTAssertEqualObjects(@1, var1.value);
}

#pragma mark Thread safety

// One thread defines variables while others read them. Crashes without the reader lock.
// Readers must not write shared state. clearUserContent writes hasVarsRequestCompleted
// and CTVar state that define reads, so it would race under Thread Sanitizer.
- (void)testReadingVarsWhileDefiningIsSafe {
    int count = 3000;
    [self runReaders:@[
        ^{ [self.variables varsPayload]; },
        ^{ [self.variables.varCache getVariable:@"race0"]; }
    ] whileDefining:^(int index) {
        NSString *name = [NSString stringWithFormat:@"race%d", index];
        [self.variables define:name with:@(index) kind:CT_KIND_INT];
    } count:count];

    NSDictionary *vars = [self.variables varsPayload][CT_PE_VARS_PAYLOAD_KEY];
    XCTAssertEqual(vars.count, count);
    XCTAssertNotNil([self.variables.varCache getVariable:@"race2999"]);
}

// Defining sub-variables writes the cached values that the getters read.
// Crashes, or fails under Thread Sanitizer, without the lock on merged and valuesFromClient.
- (void)testReadingValuesWhileDefiningIsSafe {
    // Each define copies the growing group, so keep this small for CI.
    int count = 500;
    CTVar *group = [self.variables define:@"group" with:@{ @"title": @"hello" } kind:CT_KIND_DICTIONARY];
    [self runReaders:@[
        ^{ [group objectForKey:@"title"]; },
        ^{ [self.variables.varCache getMergedValue:@"group"]; }
    ] whileDefining:^(int index) {
        NSString *name = [NSString stringWithFormat:@"group.key%d", index];
        [self.variables define:name with:@(index) kind:CT_KIND_INT];
    } count:count];

    XCTAssertEqualObjects([group objectForKey:@"title"], @"hello");
    XCTAssertEqualObjects([group objectForKey:@"key499"], @499);
}

// Runs each reader in a loop while define runs count times on another thread.
// Defines run in 10 rounds. After each round the definer waits for two more passes of every
// reader, so the second pass began after the round and read with defines still to come.
- (void)runReaders:(NSArray<dispatch_block_t> *)readers
     whileDefining:(void (^)(int index))define
             count:(int)count {
    int rounds = 10;
    int perRound = count / rounds;
    NSUInteger readerCount = readers.count;
    _Atomic(int) *reads = calloc(readerCount, sizeof(_Atomic(int)));
    __block _Atomic(BOOL) done = NO;
    __block _Atomic(int) checkpoints = 0;
    dispatch_group_t group = dispatch_group_create();
    dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0);
    
    for (NSUInteger r = 0; r < readerCount; r++) {
        dispatch_group_async(group, queue, ^{
            while (!done) {
                readers[r]();
                reads[r]++;
            }
        });
    }
    dispatch_group_async(group, queue, ^{
        int *seen = calloc(readerCount, sizeof(int));
        for (int round = 0; round < rounds; round++) {
            for (int i = 0; i < perRound; i++) {
                define(round * perRound + i);
            }
            if (round == rounds - 1) {
                break;
            }
            for (NSUInteger r = 0; r < readerCount; r++) {
                seen[r] = reads[r];
            }
            for (NSUInteger r = 0; r < readerCount; r++) {
                while (reads[r] < seen[r] + 2 && !done) {
                    usleep(200);
                }
            }
            if (!done) {
                checkpoints++;
            }
        }
        free(seen);
        done = YES;
    });
    
    long timedOut = dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC));
    // Stop the loops even on a timeout.
    done = YES;
    XCTAssertEqual(timedOut, 0);
    XCTAssertEqual(checkpoints, rounds - 1, @"readers did not run between every round of defines");
    if (timedOut == 0) {
        free(reads);
    }
}

@end

