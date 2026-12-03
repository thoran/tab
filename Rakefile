# Rakefile

require 'rake/testtask'

Rake::TestTask.new(:test) do |t|
  t.test_files = FileList['test/**/*_test.rb'].exclude('test/live/**/*')
end

namespace :test do
  Rake::TestTask.new(:live) do |t|
    t.test_files = FileList['test/live/**/*_test.rb']
  end
end

task default: :test
