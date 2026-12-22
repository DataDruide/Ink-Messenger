Pod::Spec.new do |s|
  s.name         = 'shadowspeak_core'
  s.version      = '0.1.0'
  s.summary      = 'ShadowSpeak native core'
  s.homepage     = 'https://example.com'
  s.license      = { :type => 'MIT' }
  s.author       = { 'ShadowSpeak' => 'dev@example.com' }
  s.source       = { :path => '.' }
  s.ios.deployment_target = '15.0'
  s.vendored_libraries = 'libshadowspeak_core.a'
  s.source_files = 'Classes/**/*'
  s.preserve_paths = 'libshadowspeak_core.a'

  s.pod_target_xcconfig = {
    'OTHER_LDFLAGS' => '-force_load ${PODS_TARGET_SRCROOT}/libshadowspeak_core.a -Wl,-export_dynamic',
    'STRIP_STYLE' => 'non-global',
    'DEAD_CODE_STRIPPING' => 'NO',
    'STRIP_INSTALLED_PRODUCT' => 'NO'
  }

  s.user_target_xcconfig = {
    'OTHER_LDFLAGS' => '-force_load ${PODS_ROOT}/../libshadowspeak_core.a -Wl,-export_dynamic',
    'STRIP_STYLE' => 'non-global',
    'DEAD_CODE_STRIPPING' => 'NO',
    'STRIP_INSTALLED_PRODUCT' => 'NO'
  }
end