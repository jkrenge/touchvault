class Touchvault < Formula
  desc "Use Touch ID to grant time-limited CLI access to Keychain credentials"
  homepage "https://github.com/jkrenge/touchvault"
  # The tap is also the private source repository. Reuse its authenticated clone.
  url "file://#{File.expand_path("..", __dir__)}", using: :git,
      tag: "v1.0.0", revision: "136b10c25d06d337b5f857c4573dd448f68bb7c3"
  version "1.0.0"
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
