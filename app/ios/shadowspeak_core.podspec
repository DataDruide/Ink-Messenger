
Pod::Spec.new do |s|
  s.name         = 'shadowspeak_core'
  s.version      = '0.1.0'
  s.summary      = 'ShadowSpeak native core'
  s.homepage     = 'https://example.com'
  s.license      = { :type => 'MIT' }
  s.author       = { 'ShadowSpeak' => 'dev@example.com' }
  s.source       = { :path => '.' }

  s.ios.deployment_target = '15.0'

  # Rust Static Library als XCFramework
  s.vendored_frameworks = 'Frameworks/shadowspeak_core.xcframework'
  s.preserve_paths = 'Frameworks/shadowspeak_core.xcframework'

  s.source_files = 'Classes/**/*'

  s.pod_target_xcconfig = {
    'OTHER_LDFLAGS' => '$(inherited) -Wl,-export_dynamic',
    'STRIP_STYLE' => 'non-global',
    'DEAD_CODE_STRIPPING' => 'NO',
    'STRIP_INSTALLED_PRODUCT' => 'NO'
  }

  s.user_target_xcconfig = {
    'OTHER_LDFLAGS' => '$(inherited) -Wl,-export_dynamic',
    'STRIP_STYLE' => 'non-global',
    'DEAD_CODE_STRIPPING' => 'NO',
    'STRIP_INSTALLED_PRODUCT' => 'NO'
  }
end
