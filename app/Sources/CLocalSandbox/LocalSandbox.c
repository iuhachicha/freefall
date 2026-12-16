#include "CLocalSandbox.h"
#include <sandbox.h>
#include <stdio.h>

int freefall_restrict_to_loopback(void) {
    // macOS's "localhost" filter is the kernel's loopback interface check.
    // Ollama's runner chooses its own loopback port, so ephemeral ports must work.
    const char *profile =
        "(version 1)"
        "(allow default)"
        "(deny network*)"
        "(allow network-outbound (remote ip \"localhost:*\"))"
        "(allow network-bind network-inbound (local ip \"localhost:*\"))";
    char *error = NULL;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    const int result = sandbox_init(profile, 0, &error);
    if (error != NULL) {
        fprintf(stderr, "Freefall Local could not apply its network restriction: %s\n", error);
        sandbox_free_error(error);
    }
#pragma clang diagnostic pop
    return result;
}
