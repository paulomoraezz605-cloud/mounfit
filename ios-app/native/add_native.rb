# Adiciona o plugin de assinatura da Apple e configura a assinatura manual do projeto Xcode.
require 'xcodeproj'
proj = Xcodeproj::Project.open('ios/App/App.xcodeproj')
target = proj.targets.find { |t| t.name == 'App' }
group = proj.main_group.find_subpath('App', true)
%w[AppleIAPPlugin.swift MainViewController.swift].each do |f|
  ref = group.files.find { |x| x.path == f } || group.new_reference(f)
  target.add_file_references([ref]) unless target.source_build_phase.files_references.include?(ref)
end
if ENV['SIGN_PROFILE'] && !ENV['SIGN_PROFILE'].empty?
  # Assinatura manual para a App Store (so no alvo do app; pacotes SPM ficam como estao)
  target.build_configurations.each do |c|
    c.build_settings['CODE_SIGN_STYLE'] = 'Manual'
    c.build_settings['DEVELOPMENT_TEAM'] = ENV['TEAM_ID']
    c.build_settings['CODE_SIGN_IDENTITY'] = 'Apple Distribution'
    c.build_settings['CODE_SIGN_IDENTITY[sdk=iphoneos*]'] = 'Apple Distribution'
    c.build_settings['PROVISIONING_PROFILE_SPECIFIER'] = ENV['SIGN_PROFILE']
  end
  puts "assinatura manual: #{ENV['SIGN_PROFILE']}"
end
proj.save
puts 'nativo adicionado'
