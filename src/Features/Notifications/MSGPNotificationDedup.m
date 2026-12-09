#import "MSGPNotificationDedup.h"

// shortcut: English fallback only, add the device locale's string if a
// non-English phone still shows the stub.
BOOL MSGPNotificationIsStub(UNNotificationContent *content) {
    NSString *body = content.body;
    return body.length == 0 || [body isEqualToString:@"Sent a message."];
}

// The thread id is what every path shares; the emptied push can lose it, so
// the sender in the title is the fallback.
static BOOL MSGPSameSource(UNNotificationContent *a, UNNotificationContent *b) {
    if (a.threadIdentifier.length && [a.threadIdentifier isEqualToString:b.threadIdentifier]) {
        return YES;
    }
    return a.title.length && [a.title isEqualToString:b.title];
}

static void MSGPForEachSibling(UNUserNotificationCenter *center, UNNotificationContent *content,
                               NSString *identifier, void (^visit)(UNNotification *note, BOOL *stop)) {
    [center getDeliveredNotificationsWithCompletionHandler:^(NSArray<UNNotification *> *delivered) {
        BOOL stop = NO;
        for (UNNotification *note in delivered) {
            if ([note.request.identifier isEqualToString:identifier] ||
                !MSGPSameSource(content, note.request.content)) {
                continue;
            }
            visit(note, &stop);
            if (stop) {
                break;
            }
        }
        visit(nil, &stop);
    }];
}

void MSGPNotificationCollapse(UNUserNotificationCenter *center, UNNotificationContent *content,
                              NSString *identifier, void (^completion)(NSUInteger dropped)) {
    BOOL stub = MSGPNotificationIsStub(content);
    NSMutableArray<NSString *> *stale = [NSMutableArray array];
    MSGPForEachSibling(center, content, identifier, ^(UNNotification *note, BOOL *stop) {
        if (note) {
            BOOL otherStub = MSGPNotificationIsStub(note.request.content);
            if (!stub && otherStub) {
                [stale addObject:note.request.identifier];
            } else if (stub && !otherStub && ![stale containsObject:identifier]) {
                [stale addObject:identifier];
            }
            return;
        }
        if (stale.count) {
            [center removeDeliveredNotificationsWithIdentifiers:stale];
        }
        if (completion) {
            completion(stale.count);
        }
    });
}
