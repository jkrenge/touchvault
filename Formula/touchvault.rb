class Touchvault < Formula
  desc "Use Touch ID to grant time-limited CLI access to Keychain credentials"
  homepage "https://github.com/jkrenge/touchvault"
  url "https://github.com/jkrenge/touchvault.git",
      tag: "v1.1.0", revision: "5a99b37d91d405f3d2c660fc9f32cb33fffe9583"
  version "1.1.0"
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
