Pod::Spec.new do |s|
  s.name           = 'MeetingAudio'
  s.version        = '1.0.0'
  s.summary        = 'Archives a recording as m4a and cuts it into short WAV slices for the speech model'
  s.license        = 'MIT'
  s.author         = 'Tácito'
  s.homepage       = 'https://github.com/davidandreuroqueta/tacito'
  s.platforms      = { :ios => '16.4' }
  s.swift_version  = '5.9'
  s.source         = { git: '' }
  s.static_framework = true
  s.dependency 'ExpoModulesCore'
  s.source_files = '**/*.swift'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'SWIFT_COMPILATION_MODE' => 'wholemodule' }
end
