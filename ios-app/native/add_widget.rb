# Voegt de eigen Swift-bestanden en de widget-uitbreiding (Live Activity) toe aan het door Capacitor gemaakte Xcode-project.
require 'xcodeproj'
require 'fileutils'

native = File.expand_path(__dir__)
proj_path = File.expand_path('../ios/App/App.xcodeproj', native)
app_dir = File.expand_path('../ios/App/App', native)
ext_dir = File.expand_path('../ios/App/SluipWidgets', native)
proj = Xcodeproj::Project.open(proj_path)
app = proj.targets.find { |t| t.name == 'App' } or abort('App-target niet gevonden')
abort('Widget-target bestaat al') if proj.targets.any? { |t| t.name == 'SluipWidgets' }

# 1. eigen bestanden in de app
app_files = %w[SluipAttributes.swift SluipLivePlugin.swift SluipViewController.swift CarState.swift CarPlaySceneDelegate.swift DashboardSceneDelegate.swift PhoneSceneDelegate.swift]
app_files.each { |f| FileUtils.cp(File.join(native, f), app_dir) }
FileUtils.cp(File.join(native, 'App.entitlements'), app_dir)
app_group = proj.main_group.children.find { |g| g.respond_to?(:path) && g.path == 'App' } || proj.main_group
refs = app_files.map { |f| app_group.new_file(File.join(app_dir, f)) }
app.add_file_references(refs)
app_group.new_file(File.join(app_dir, 'App.entitlements'))
app.build_configurations.each { |c| c.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'App/App.entitlements' }

# 1b. MapLibre (dezelfde kaart als in de webapp) als Swift-pakket in de app
pkg = proj.new(Xcodeproj::Project::Object::XCRemoteSwiftPackageReference)
pkg.repositoryURL = 'https://github.com/maplibre/maplibre-gl-native-distribution'
pkg.requirement = { 'kind' => 'upToNextMajorVersion', 'minimumVersion' => '6.0.0' }
proj.root_object.package_references << pkg
dep = proj.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
dep.package = pkg
dep.product_name = 'MapLibre'
app.package_product_dependencies << dep
pbf = proj.new(Xcodeproj::Project::Object::PBXBuildFile)
pbf.product_ref = dep
app.frameworks_build_phase.files << pbf

# 2. de uitbreiding
FileUtils.mkdir_p(ext_dir)
FileUtils.cp(File.join(native, 'SluipWidgets.swift'), ext_dir)
FileUtils.cp(File.join(native, 'SluipAttributes.swift'), ext_dir)
FileUtils.cp(File.join(native, 'WidgetInfo.plist'), File.join(ext_dir, 'Info.plist'))
ext = proj.new_target(:app_extension, 'SluipWidgets', :ios, '18.0')
grp = proj.main_group.new_group('SluipWidgets', 'SluipWidgets')
ext.add_file_references(%w[SluipWidgets.swift SluipAttributes.swift].map { |f| grp.new_file(File.join(ext_dir, f)) })
grp.new_file(File.join(ext_dir, 'Info.plist'))
app_id = app.build_configurations.first.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] || 'nl.mertakay.sluip'
ext.build_configurations.each do |c|
  s = c.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = "#{app_id}.widgets"
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['INFOPLIST_FILE'] = 'SluipWidgets/Info.plist'
  s['GENERATE_INFOPLIST_FILE'] = 'NO'
  s['SWIFT_VERSION'] = '5.0'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '18.0'
  s['TARGETED_DEVICE_FAMILY'] = '1,2'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['SKIP_INSTALL'] = 'YES'
  s['APPLICATION_EXTENSION_API_ONLY'] = 'YES'
  s['LD_RUNPATH_SEARCH_PATHS'] = '$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks'
  s['MARKETING_VERSION'] = '1.0'
  s['CURRENT_PROJECT_VERSION'] = '1'
end

# 3. uitbreiding meeleveren in de app
embed = app.new_copy_files_build_phase('Embed Foundation Extensions')
embed.dst_subfolder_spec = '13'
bf = embed.add_file_reference(ext.product_reference)
bf.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
app.add_dependency(ext)
proj.save
puts "Toegevoegd: #{ext.name} (#{app_id}.widgets) en #{refs.length} bestanden in de app"
