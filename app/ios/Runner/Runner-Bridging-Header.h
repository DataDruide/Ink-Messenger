#import <stdint.h>
#import "GeneratedPluginRegistrant.h"

int32_t shadowspeak_vault_init(const char* base_dir, const char* real_pin, const char* fake_pin);
int32_t shadowspeak_vault_unlock(const char* base_dir, const char* pin);
int32_t shadowspeak_vault_exists(const char* base_dir);
int32_t shadowspeak_vault_enforce_inactivity(const char* base_dir, uint64_t last_activity_unix_secs, uint64_t now_unix_secs);
