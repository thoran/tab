# test/gemspec_test.rb

require_relative './helper'

describe 'tab.rb.gemspec' do
  let(:spec){Gem::Specification.load(File.expand_path('../tab.rb.gemspec', __dir__))}

  it "is a valid specification" do
    _(spec.validate).must_equal(true)
  end

  it "is named tab.rb" do
    _(spec.name).must_equal('tab.rb')
  end

  it "takes its version from TAB::VERSION" do
    _(spec.version.to_s).must_equal(TAB::VERSION)
  end

  it "declares its runtime dependencies" do
    _(spec.runtime_dependencies.map(&:name).sort).must_equal(%w{selenium-webdriver})
  end

  it "ships the gemspec, the Rakefile and the tests" do
    _(spec.files).must_include('tab.rb.gemspec')
    _(spec.files).must_include('Rakefile')
    _(spec.files).must_include('test/helper.rb')
  end

  it "ships every file under lib" do
    lib_files = Dir.chdir(File.expand_path('..', __dir__)){Dir['lib/**/*.rb']}
    _(spec.files & lib_files).must_equal(spec.files.grep(%r{\Alib/}))
    _(lib_files - spec.files).must_be_empty
  end

  it "has a description which differs from its summary" do
    _(spec.description).wont_equal(spec.summary)
  end
end
