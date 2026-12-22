#include <stdint.h>

extern int32_t shadowspeak_vault_status(const char *base_dir);

__attribute__((used))
int32_t shadowspeak_flutter_link_anchor(const char *base_dir) {
    return shadowspeak_vault_status(base_dir);
}
