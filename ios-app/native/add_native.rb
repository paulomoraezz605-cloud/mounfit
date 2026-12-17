# Adiciona os arquivos nativos e o arquivo de entitlements ao projeto Xcode gerado pelo Capacitor.
require 'xcodeproj'
proj = Xcodeproj::Project.open('ios/App/App.xcodeproj')
target = proj.targets.find { |t| t.name == 'App' }
group = proj.main_group.find_subpath('App', true)
%w[ExternalPurchasePlugin.swift MainViewController.swift].each do |f|
  ref = group.files.find { |x| x.path == f } || group.new_reference(f)
  target.add_file_references([ref]) unless target.source_build_phase.files_references.include?(ref)
end
group.new_reference('App.entitlements') unless group.files.any? { |x| x.path == 'App.entitlements' }
target.build_configurations.each do |c|
  c.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'App/App.entitlements'
end
proj.save
puts 'nativo adicionado'
