// Collapses the duplicate notifications a re-signed build shows: the service
// extension posts a message's real text as a local notification and hands the
// push back emptied, trusting the filtering entitlement to hide it. Re-signed,
// that entitlement is gone and iOS shows the push's own text as a stub. Shared
// by the tweak (main app) and MSGPNotifyBridge (the extension).

#import <UserNotifications/UserNotifications.h>

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

/// An empty body, or Messenger's generic fallback body.
BOOL MSGPNotificationIsStub(UNNotificationContent *content);

/// After `identifier` was posted: a real body evicts the delivered stubs of its
/// thread or sender; a stub evicts itself when a real sibling is already shown.
void MSGPNotificationCollapse(UNUserNotificationCenter *center, UNNotificationContent *content,
                              NSString *identifier, void (^_Nullable completion)(NSUInteger dropped));

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
