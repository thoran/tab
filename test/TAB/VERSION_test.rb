# test/TAB/VERSION_test.rb

require_relative '../helper'

describe TAB do
  describe "VERSION" do
    it "is three numbers separated by dots" do
      _(TAB::VERSION).must_match(/\A\d+\.\d+\.\d+\z/)
    end

    it "matches the newest entry in the CHANGELOG" do
      changelog = File.read(File.expand_path('../../CHANGELOG', __dir__))
      _(changelog[/^(\d+\.\d+\.\d+):/, 1]).must_equal(TAB::VERSION)
    end
  end
end
