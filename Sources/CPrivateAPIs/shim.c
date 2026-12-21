#include "include/CPrivateAPIs.h"

#include <ApplicationServices/ApplicationServices.h>

CFStringRef BrightSyncAXTrustedCheckOptionPrompt(void) {
    return kAXTrustedCheckOptionPrompt;
}
