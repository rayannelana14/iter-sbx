# Homebrew formula for iter-sbx.
# Copy this file to the Formula/ folder of your tap repository (<github-user>/homebrew-tap).
class IterSbx < Formula
  desc "Sandboxed Lima VMs for AI coding agents"
  homepage "https://github.com/<github-user>/iter-sbx"
  url "https://github.com/<github-user>/iter-sbx/archive/refs/tags/v0.1.0.tar.gz"
  sha256 "REPLACE_WITH_SHA256_OF_THE_TARBALL"
  license "Apache-2.0"

  depends_on "lima"
  depends_on :macos

  def install
    libexec.install "libexec/iter-sbx"
    bin.install "bin/iter-sbx"
    doc.install "README.md", "docs"
  end

  def caveats
    <<~EOS
      Create a sandbox for a project:
        iter-sbx create --name myproject --mount ~/projects/myproject
      Then, inside the project folder:
        iter-sbx start claude
    EOS
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/iter-sbx version")
  end
end
