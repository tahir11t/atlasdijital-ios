#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Runs Engine/atlas_engine.py inside the app.
@interface PythonEngine : NSObject
/// Called on a background thread while a job runs. Return NO to stop the job.
@property (class, nonatomic, copy, nullable) BOOL (^onProgress)(NSString *job, NSString *json);
/// Waits for the answer, so call it on a background thread with a large stack (JavaScriptCore needs it).
+ (NSString *)call:(NSString *)name json:(NSString *)json;
@end

NS_ASSUME_NONNULL_END
