class Touchvault < Formula
  desc "Use Touch ID to grant time-limited CLI access to Keychain credentials"
  homepage "https://github.com/jkrenge/touchvault"
  url "https://github.com/jkrenge/touchvault.git",
      tag: "v1.0.1", revision: "c9bb6f5c6e5597cc943c8978503638a0b778bd1c"
  version "1.0.1"
  license "MIT"

  depends_on xcode: :build
  depends_on macos: :ventura

  def install
    system "make"
    bin.install ".build/touchvault"
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/touchvault --version")
  end
end
