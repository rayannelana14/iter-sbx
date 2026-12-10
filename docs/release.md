# Releasing and the Homebrew tap

Homebrew installs third-party formulas from a *tap*: a GitHub repository named `homebrew-<something>`. With a repository `<github-user>/homebrew-tap`, users install with `brew install <github-user>/tap/iter-sbx`.

## One-time setup

1. Push this repository to `https://github.com/<github-user>/iter-sbx`.
2. Create an empty repository `https://github.com/<github-user>/homebrew-tap` with a `Formula/` folder.
3. Replace `<github-user>` in `Formula/iter-sbx.rb` and `README.md`.

## Each release

```bash
# 1. bump ITER_SBX_VERSION in bin/iter-sbx and update CHANGELOG.md, then:
make test
git tag v0.1.0
git push origin main --tags

# 2. checksum of the release tarball GitHub generates for the tag
curl -fsSL https://github.com/<github-user>/iter-sbx/archive/refs/tags/v0.1.0.tar.gz | shasum -a 256

# 3. in the tap repository: copy Formula/iter-sbx.rb, update url + sha256, commit and push
```

Test the formula locally before pushing the tap:

```bash
brew install --build-from-source ./Formula/iter-sbx.rb
brew test iter-sbx
brew audit --strict --formula ./Formula/iter-sbx.rb
```
