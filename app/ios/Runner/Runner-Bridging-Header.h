#import <stdint.h>
#import "GeneratedPluginRegistrant.h"

int32_t shadowspeak_vault_init(const char* base_dir, const char* real_pin, const char* fake_pin);
int32_t shadowspeak_vault_unlock(const char* base_dir, const char* pin);
int32_t shadowspeak_vault_exists(const char* base_dir);
int32_t shadowspeak_vault_enforce_inactivity(const char* base_dir, uint64_t last_activity_unix_secs, uint64_t now_unix_secs);
int32_t shadowspeak_screensaver_password_hash(const char* password, uint8_t* output, uint32_t output_capacity, uint32_t* output_len);
int32_t shadowspeak_screensaver_password_verify(const char* password, const char* encoded_hash);
