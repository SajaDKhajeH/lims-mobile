# Writes an Xcode project with only ui_test.swift. It drives an installed app by its bundle id, so the
# Runner project needs no test target for it.
#   ui_test.rb <folder>
require 'xcodeproj'

folder = File.expand_path(ARGV.fetch(0))
project = Xcodeproj::Project.new(File.join(folder, 'UiTest.xcodeproj'))
target = project.new_target(:ui_test_bundle, 'UiTest', :ios, '15.0', nil, :swift)
target.frameworks_build_phase.clear
target.add_file_references([project.new_file(File.join(__dir__, 'ui_test.swift'))])
target.build_configurations.each do |configuration|
  configuration.build_settings.merge!(
    'PRODUCT_BUNDLE_IDENTIFIER' => 'ir.nscom.studentshell.uitest',
    'GENERATE_INFOPLIST_FILE' => 'YES',
    'SWIFT_VERSION' => '5.0',
  )
end
project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(target)
scheme.add_test_target(target)
scheme.save_as(project.path, 'UiTest')
