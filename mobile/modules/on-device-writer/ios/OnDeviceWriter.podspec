Pod::Spec.new do |s|
  s.name           = 'OnDeviceWriter'
  s.version        = '1.0.0'
  s.summary        = 'Reads a transcript and writes its summary with the language model of the system'
  s.license        = 'MIT'
  s.author         = 'Tácito'
  s.homepage       = 'https://github.com/davidandreuroqueta/tacito'
  s.platforms      = { :ios => '16.4' }
  s.swift_version  = '6.0'
  s.source         = { git: '' }
  s.static_framework = true
  s.dependency 'ExpoModulesCore'
  s.weak_frameworks = 'FoundationModels'
  s.source_files = '**/*.swift'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'SWIFT_COMPILATION_MODE' => 'wholemodule' }
end
