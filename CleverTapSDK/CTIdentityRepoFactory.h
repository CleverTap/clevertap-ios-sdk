//
//  CTIdentityRepoFactory.h
//  CleverTapSDK
//
//  Created by Akash Malhotra on 05/12/21.
//  Copyright © 2021 CleverTap. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "CTIdentityRepo.h"
#import "CleverTapInstanceConfig.h"
#import "CTDeviceInfo.h"
@class CTValidationResultStack;

@interface CTIdentityRepoFactory : NSObject

+ (id<CTIdentityRepo>)getRepoForConfig:(CleverTapInstanceConfig*)config deviceInfo:(CTDeviceInfo*)deviceInfo validationResultStack:(CTValidationResultStack*)validationResultStack;

@end
