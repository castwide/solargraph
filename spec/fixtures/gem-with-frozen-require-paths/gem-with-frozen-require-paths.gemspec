# RubyGems writes installed gemspecs with frozen string literals
Gem::Specification.new do |s|
  s.name = 'gem-with-frozen-require-paths'.freeze
  s.version = '1.0.0'.freeze
  s.required_ruby_version = '>= 3.1'
  s.metadata['rubygems_mfa_required'] = 'true'
  s.require_paths = ['other'.freeze]
end
