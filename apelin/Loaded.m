#import <os/log.h>

__attribute__((constructor)) static void VEApelinLoaded(void) {
    os_log(os_log_create(APELIN_PACKAGE_ID, "Ve"), "ApelinLoaded %{public}s", APELIN_BUILD_ID);
}
